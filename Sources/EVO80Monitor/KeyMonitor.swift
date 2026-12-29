import ApplicationServices
import Carbon
import ChatterCore
import Foundation

/// 시스템 전역 이벤트 탭. 화면이 바빠도 입력이 늦지 않게 전용 스레드에서 돈다.
final class KeyMonitor: @unchecked Sendable {
    private let lock = NSLock()
    private var engine: ChatterEngine
    private var changes = 0
    /// 메인 스레드에서만 만들고 없앤다. 탭 스레드는 다시 켤 때 읽기만 한다.
    private var tap: CFMachPort?

    init(statistics: Statistics) {
        engine = ChatterEngine(statistics: statistics)
    }

    struct Snapshot {
        var changes: Int
        var statistics: Statistics
        var sessionPresses: Int
    }

    func snapshot() -> Snapshot {
        lock.withLock { Snapshot(changes: changes, statistics: engine.statistics, sessionPresses: engine.sessionPresses) }
    }

    func update(_ body: (inout ChatterEngine) -> Void) {
        lock.withLock {
            body(&engine)
            changes += 1
        }
    }

    var isRunning: Bool { lock.withLock { tap }.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    func start() -> Bool {
        stop()
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue | 1 << CGEventType.keyUp.rawValue)
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: mask, callback: { _, type, event, context in
            let monitor = Unmanaged<KeyMonitor>.fromOpaque(context!).takeUnretainedValue()
            return monitor.receive(type, event) == .block ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        lock.withLock {
            tap = port
            engine.forgetPresses()
        }
        nonisolated(unsafe) let source = CFMachPortCreateRunLoopSource(nil, port, 0)
        let thread = Thread {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            // 탭을 없애면 남은 소스가 없어 스레드도 끝난다.
            CFRunLoopRun()
        }
        thread.name = "key-tap"
        thread.qualityOfService = .userInteractive
        thread.start()
        return true
    }

    func stop() {
        guard let port = lock.withLock({ () -> CFMachPort? in
            defer { tap = nil }
            engine.forgetPresses()
            return tap
        }) else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        CFMachPortInvalidate(port)
    }

    private func receive(_ type: CGEventType, _ event: CGEvent) -> ChatterEngine.Verdict {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // 꺼진 동안의 신호를 놓쳤으므로 눌린 상태를 잊고 다시 켠다.
            let port = lock.withLock {
                engine.forgetPresses()
                return tap
            }
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return .pass
        }
        guard let key = KeyEvent(type: type, event: event) else { return .pass }
        return lock.withLock {
            defer { if !engine.isPaused { changes += 1 } }
            return engine.handle(key.signal, key.key, at: key.time)
        }
    }

    static var isPermitted: Bool { AXIsProcessTrusted() }
    /// 비밀번호 칸 등에서 macOS 가 키 입력을 가린 상태. 우회하지 않는다.
    static var isSecureInput: Bool { IsSecureEventInputEnabled() }

    static func askPermission() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }
}
