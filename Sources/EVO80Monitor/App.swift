import AppKit
import SwiftUI

@main
struct EVO80MonitorApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("EVO80 채터링 모니터", id: "main") {
            ContentView(model: delegate.model)
        }
        .defaultSize(width: 820, height: 700)
        MenuBarExtra {
            MenuContent(model: delegate.model)
        } label: {
            Image(systemName: delegate.model.menuSymbol).accessibilityLabel("EVO80 채터링 모니터")
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var signalSource: DispatchSourceSignal?

    func applicationDidFinishLaunching(_: Notification) {
        // build.sh 가 앱을 바꿀 때 보내는 TERM 에도 저장하고 끝낸다.
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { NSApp.terminate(nil) } }
        source.resume()
        signalSource = source
    }

    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        while let reason = model.saveBeforeQuit() {
            let alert = NSAlert()
            alert.messageText = "통계를 저장하지 못했습니다"
            alert.informativeText = "\(reason)\n지금 끝내면 마지막 저장 뒤의 기록이 사라집니다."
            for title in ["다시 저장", "취소", "저장하지 않고 종료"] { alert.addButton(withTitle: title) }
            NSApp.activate()
            switch alert.runModal() {
            case .alertFirstButtonReturn: continue
            case .alertSecondButtonReturn:
                model.cancelQuit()
                return .terminateCancel
            default: return .terminateNow
            }
        }
        return .terminateNow
    }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { false }
}

private struct MenuContent: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(model.status.title)
        Text(model.settings.isBlocking ? "차단 켜짐 · \(model.settings.blockLimit)ms 이하" : "차단 꺼짐")
        Divider()
        Button("창 열기") {
            openWindow(id: "main")
            NSApp.activate()
        }
        Button(model.isPaused ? "재개" : "일시 정지") { model.togglePause() }
        Button(model.settings.isBlocking ? "차단 끄기" : "차단 켜기") { model.settings.isBlocking.toggle() }
        Toggle("로그인할 때 열기", isOn: Binding { model.opensAtLogin } set: { model.setOpensAtLogin($0) })
        Divider()
        Button("종료") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}

extension AppModel {
    var menuSymbol: String {
        switch status {
        case .noPermission, .failed: "exclamationmark.triangle"
        case .paused, .quitting: "pause.circle"
        case .secureInput: "lock"
        case .measuring: settings.isBlocking ? "keyboard.fill" : "keyboard"
        }
    }
}

extension AppModel.Status {
    var title: String {
        switch self {
        case .noPermission: "측정 안 함 · 권한 필요"
        case .failed: "측정 안 함 · 감지를 켜지 못함"
        case .paused: "일시 정지됨"
        case .secureInput: "측정 안 함 · 보안 입력 중"
        case .measuring: "측정 중"
        case .quitting: "측정 안 함 · 종료 중"
        }
    }

    var color: Color {
        switch self {
        case .noPermission, .failed: .red
        case .paused, .secureInput, .quitting: .orange
        case .measuring: .green
        }
    }
}
