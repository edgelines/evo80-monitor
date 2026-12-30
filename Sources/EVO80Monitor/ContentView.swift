import ChatterCore
import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel
    @State private var asksReset = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if model.status == .noPermission || model.status == .failed { permission }
            HStack(spacing: 10) {
                StatCard("누적 입력", model.statistics.presses)
                StatCard("이번 실행 입력", model.sessionPresses)
                StatCard("의심 재입력", model.suspectReentries, alert: .orange)
                StatCard("의심 첫 반복", model.suspectFirstRepeats, alert: .orange)
                StatCard("실제 차단", model.statistics.blocked, alert: .blue)
            }
            HStack(spacing: 20) {
                LimitControl(title: "의심 기준", value: $model.settings.suspectLimit, range: Settings.suspectRange)
                Spacer()
                Toggle("전체 기록 보기", isOn: $model.settings.showsAll)
            }
            records
            blocking
            footer
        }
        .padding(20)
        .frame(minWidth: 720, minHeight: 600)
        .alert("알림", isPresented: Binding { model.notice != nil } set: { if !$0 { model.notice = nil } }) {
            Button("확인") {}
        } message: { Text(model.notice ?? "") }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("EVO80 채터링 모니터").font(.title2.bold())
            Badge(text: model.status.title, color: model.status.color)
            Badge(text: model.settings.isBlocking ? "차단 켜짐" : "차단 꺼짐", color: model.settings.isBlocking ? .blue : .secondary)
            Spacer()
            Button(model.isPaused ? "재개" : "일시 정지", systemImage: model.isPaused ? "play.fill" : "pause.fill") { model.togglePause() }
        }
    }

    private var permission: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
            VStack(alignment: .leading, spacing: 4) {
                if model.status == .noPermission {
                    Text("아직 측정하지 않습니다. 「손쉬운 사용」 권한이 필요합니다.").bold()
                    Text("설정을 열어 EVO80 Monitor를 켜면 바로 시작합니다. 글자는 저장하지 않고 키별 간격과 횟수만 이 Mac에 남깁니다.")
                        .foregroundStyle(.secondary)
                } else {
                    Text("권한은 있지만 키 감지를 켜지 못했습니다.").bold()
                    Text("1초마다 다시 시도합니다. 계속되면 권한을 껐다 켜고 앱을 다시 여세요.").foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("설정 열기") { model.openPermissionSettings() }.buttonStyle(.borderedProminent)
        }
        .padding(12)
        .background(.red.opacity(0.08), in: .rect(cornerRadius: 10))
    }

    private var records: some View {
        Table(model.rows) {
            TableColumn("유형") { Text($0.id.kind.title) }.width(min: 130, ideal: 170)
            TableColumn("입력 간격(ms)") { row in
                Text(row.id.milliseconds > Statistics.longestInterval ? "300 초과" : "\(row.id.milliseconds)").monospacedDigit()
            }.width(min: 80, ideal: 100)
            TableColumn("뗀 뒤(ms)") { Text($0.id.released.map(String.init) ?? "–").monospacedDigit() }.width(min: 60, ideal: 80)
            TableColumn("발생 횟수") { Text("\($0.count)").monospacedDigit() }.width(min: 60, ideal: 80)
            TableColumn("키별 발생 횟수") { row in
                Text(row.keys.map { "\($0.key.rawValue) \($0.count)" }.joined(separator: " · ")).monospacedDigit()
            }
        }
        .overlay {
            if model.rows.isEmpty {
                Text(model.settings.showsAll ? "아직 기록이 없습니다" : "\(model.settings.suspectLimit)ms 이하의 의심 입력이 없습니다")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(minHeight: 180)
        .clipShape(.rect(cornerRadius: 8))
    }

    private var blocking: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 20) {
                LimitControl(title: "차단 기준", value: $model.settings.blockLimit, range: Settings.blockRange)
                Spacer()
                Toggle("차단", isOn: $model.settings.isBlocking).toggleStyle(.switch)
            }
            Text("85ms는 실험값입니다. 같은 글자를 아주 빠르게 두 번 치면 정상 입력도 막힐 수 있습니다.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .padding(12)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Button("CSV 내보내기", systemImage: "square.and.arrow.up") { model.exportCSV() }
            Button("통계 초기화", systemImage: "trash", role: .destructive) { asksReset = true }
                .alert("통계를 초기화할까요?", isPresented: $asksReset) {
                    Button("초기화", role: .destructive) { model.reset() }
                    Button("취소", role: .cancel) {}
                } message: {
                    Text("누적 입력 \(model.statistics.presses)회와 모든 간격 기록이 지워집니다. 되돌릴 수 없습니다.")
                }
            Toggle("로그인할 때 열기", isOn: Binding { model.opensAtLogin } set: { model.setOpensAtLogin($0) })
            Spacer()
            saveState.font(.callout)
        }
    }

    @ViewBuilder private var saveState: some View {
        switch model.saveState {
        case .saved(nil): Text("자동 저장 켜짐").foregroundStyle(.secondary)
        case .saved(let date?): Text("저장됨 \(date, format: .dateTime.hour().minute().second())").foregroundStyle(.secondary)
        case .pending: Text("곧 저장").foregroundStyle(.secondary)
        case .failed(let reason): Text("저장 실패: \(reason)").foregroundStyle(.red).lineLimit(2)
        }
    }
}

private struct StatCard: View {
    let title: String
    let value: Int
    let alert: Color

    init(_ title: String, _ value: Int, alert: Color = .primary) {
        self.title = title
        self.value = value
        self.alert = alert
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            Text(value, format: .number).font(.title.weight(.semibold)).monospacedDigit().foregroundStyle(value > 0 ? alert : .primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }
}

private struct Badge: View {
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.callout)
        }
        .padding(.horizontal, 10).padding(.vertical, 4)
        .background(color.opacity(0.12), in: .capsule)
    }
}

private struct LimitControl: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>

    var body: some View {
        HStack(spacing: 10) {
            Text(title).fixedSize()
            Slider(value: Binding { Double(value) } set: { value = Int($0.rounded()) },
                   in: Double(range.lowerBound)...Double(range.upperBound)) { Text(title) }
                .labelsHidden().frame(width: 220)
            Stepper(value: $value, in: range) { Text("\(value)ms 이하").monospacedDigit().fixedSize().frame(width: 84, alignment: .trailing) }
        }
    }
}

extension Statistics.Kind {
    var title: String {
        switch self {
        case .reentry: "재입력"
        case .firstRepeat: "첫 반복"
        case .firstSystemRepeat: "첫 반복 (macOS 자동)"
        case .repeatSignal: "떼기 전 반복"
        case .systemRepeat: "떼기 전 반복 (macOS 자동)"
        }
    }
}
