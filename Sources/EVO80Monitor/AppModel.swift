import AppKit
import ChatterCore
import Observation
import ServiceManagement

@MainActor @Observable
final class AppModel {
    enum Status { case noPermission, failed, paused, secureInput, measuring }
    enum SaveState { case saved(Date?), pending, failed(String) }

    private(set) var status = Status.noPermission
    private(set) var statistics: Statistics
    private(set) var sessionPresses = 0
    private(set) var saveState = SaveState.saved(nil)
    private(set) var opensAtLogin = SMAppService.mainApp.status == .enabled
    private(set) var isPaused = false
    var notice: String?
    var settings: Settings {
        didSet {
            guard settings != oldValue else { return }
            applySettings()
            saveState = .pending
        }
    }

    @ObservationIgnored private let store: StateStore
    @ObservationIgnored private let monitor: KeyMonitor
    @ObservationIgnored private var seenChanges = 0
    @ObservationIgnored private var isQuitting = false
    @ObservationIgnored private var timers: [Timer] = []
    /// 창이 가려져도 탭이 늦어지지 않게 App Nap 을 막는다.
    @ObservationIgnored private let activity = ProcessInfo.processInfo.beginActivity(
        options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "키 입력 간격 측정")

    init() {
        // 시험할 때 실제 기록을 건드리지 않게 폴더를 바꿀 수 있다.
        let folder = ProcessInfo.processInfo.environment["EVO80_STATE_DIR"].map { URL(filePath: $0) }
            ?? URL.applicationSupportDirectory.appending(path: "EVO80 Monitor")
        store = StateStore(directory: folder)
        var state = SavedState()
        do {
            let loaded = try store.load()
            state = loaded.state
            if let damaged = loaded.damaged {
                notice = "저장된 통계를 읽을 수 없어 새로 시작합니다. 옛 파일은 \(damaged.lastPathComponent)로 남겨 두었습니다."
            }
        } catch {
            // 읽지 못한 파일을 빈 통계로 덮어쓰면 안 된다.
            Self.stop("저장된 통계를 열 수 없습니다", error)
        }
        settings = state.settings
        statistics = state.statistics
        monitor = KeyMonitor(statistics: state.statistics)
        applySettings()
        seenChanges = monitor.snapshot().changes
        checkTap()
        every(0.25) { $0.refresh() }
        every(1) { $0.checkTap() }
        every(3) { $0.saveIfNeeded() }
    }

    var suspectReentries: Int { statistics.suspects(.reentry, within: settings.suspectLimit) }
    var suspectFirstRepeats: Int { statistics.suspects(.firstRepeat, within: settings.suspectLimit) }
    var rows: [Statistics.Row] { statistics.rows(suspectsWithin: settings.showsAll ? nil : settings.suspectLimit) }

    func togglePause() {
        isPaused.toggle()
        monitor.update { $0.setPaused(isPaused) }
        checkTap()
    }

    func reset() {
        monitor.update { $0.resetStatistics() }
        refresh()
        save()
    }

    func openPermissionSettings() {
        KeyMonitor.askPermission()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    func setOpensAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            notice = "로그인할 때 열기를 바꾸지 못했습니다: \(error.localizedDescription)"
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
        if on, SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    func exportCSV() {
        let panel = NSSavePanel()
        let stamp = Date().formatted(.verbatim("\(year: .defaultDigits)\(month: .twoDigits)\(day: .twoDigits)_\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)",
                                               timeZone: .current, calendar: .current))
        panel.nameFieldStringValue = "EVO80_Mac_\(stamp).csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try statistics.csv().write(to: url, options: .atomic) } catch {
            notice = "CSV를 저장하지 못했습니다: \(error.localizedDescription)"
        }
    }

    /// 더 세지 않게 멈춘 뒤 저장한다. 실패하면 까닭을 돌려준다.
    func saveBeforeQuit() -> String? {
        isQuitting = true
        monitor.stop()
        refresh()
        saveIfNeeded()
        if case .failed(let reason) = saveState { return reason }
        return nil
    }

    func cancelQuit() {
        isQuitting = false
        checkTap()
    }

    private func applySettings() {
        let settings = settings
        monitor.update {
            $0.isBlocking = settings.isBlocking
            $0.blockLimit = settings.blockLimit
        }
    }

    private func refresh() {
        let snapshot = monitor.snapshot()
        guard snapshot.changes != seenChanges else { return }
        seenChanges = snapshot.changes
        sessionPresses = snapshot.sessionPresses
        guard snapshot.statistics != statistics else { return }
        statistics = snapshot.statistics
        saveState = .pending
    }

    private func checkTap() {
        guard !isQuitting else { return }
        let next: Status
        if !KeyMonitor.isPermitted {
            monitor.stop()
            next = .noPermission
        } else if !monitor.isRunning, !monitor.start() {
            next = .failed
        } else if isPaused {
            next = .paused
        } else if KeyMonitor.isSecureInput {
            next = .secureInput
        } else {
            next = .measuring
        }
        guard next != status else { return }
        // 가려진 동안 뗀 신호를 놓쳤을 수 있다.
        if next == .secureInput || status == .secureInput { monitor.update { $0.forgetPresses() } }
        status = next
    }

    private func saveIfNeeded() {
        if case .saved = saveState { return }
        save()
    }

    private func save() {
        do {
            try store.save(SavedState(statistics: statistics, settings: settings))
            saveState = .saved(.now)
        } catch {
            saveState = .failed(error.localizedDescription)
        }
    }

    private func every(_ seconds: TimeInterval, _ body: @escaping @MainActor (AppModel) -> Void) {
        let timer = Timer(timeInterval: seconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if let self { body(self) } }
        }
        // 메뉴를 열거나 창을 끄는 동안에도 저장과 권한 확인을 멈추지 않는다.
        RunLoop.main.add(timer, forMode: .common)
        timers.append(timer)
    }

    private static func stop(_ title: String, _ error: Error) -> Never {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.runModal()
        exit(1)
    }
}
