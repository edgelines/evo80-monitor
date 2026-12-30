/// 키 신호를 세고 막을지 정한다. 시각은 나노초이며 밖에서 받는다.
public struct ChatterEngine: Sendable {
    public enum Signal: Sendable { case down, systemRepeat, up }
    public enum Verdict: Sendable { case pass, block }

    private struct Press {
        /// 이번에 누르기 시작한 때. 누르는 도중부터 보기 시작했으면 모른다.
        var startedAt: UInt64?
        var lastSignalAt: UInt64
        /// 뗀 때. 뗀 신호가 거듭 오면 마지막 것을 쓴다.
        var releasedAt: UInt64?
        var isDown: Bool { releasedAt == nil }
        var hasRepeated = false
        /// 막은 누름이면 뗄 때까지 이어지는 신호도 함께 막는다.
        var isBlocked = false
        /// 멈추기 전에 막은 누름. 뗄 때까지 막기만 하고 간격은 재지 않는다.
        var isLeftover = false

        /// 막은 누름의 뗀 신호를 놓쳤으면 이어진 신호로 보지 않는다. 다음 정상 입력까지 막으면 안 된다.
        func lostRelease(_ signal: Signal, at time: UInt64) -> Bool {
            isBlocked && signal == .down && milliseconds(from: lastSignalAt, to: time) > Statistics.longestInterval
        }
    }

    public private(set) var statistics: Statistics
    public private(set) var sessionPresses = 0
    public private(set) var isPaused = false
    public var isBlocking = false
    public var blockLimit = 85
    private var presses: [Key: Press] = [:]

    public init(statistics: Statistics = Statistics()) {
        self.statistics = statistics
    }

    public mutating func handle(_ signal: Signal, _ key: Key, at time: UInt64) -> Verdict {
        if let verdict = finishLeftover(signal, key, at: time) { return verdict }
        if isPaused { return .pass }
        guard signal != .up else {
            presses[key]?.releasedAt = time
            return presses[key]?.isBlocked == true ? .block : .pass
        }
        if var press = presses[key], press.isDown, !press.lostRelease(signal, at: time) {
            let interval = milliseconds(from: press.lastSignalAt, to: time)
            if !press.hasRepeated { statistics.add(signal == .down ? .firstRepeat : .firstSystemRepeat, interval, key) }
            statistics.add(signal == .down ? .repeatSignal : .systemRepeat, interval, key)
            press.hasRepeated = true
            press.lastSignalAt = time
            presses[key] = press
            return press.isBlocked ? .block : .pass
        }
        guard signal == .down else {
            // 누른 순간을 못 본 키의 자동 반복. 첫 반복인지 알 수 없어 세지 않는다.
            presses[key] = Press(startedAt: nil, lastSignalAt: time, hasRepeated: true)
            return .pass
        }
        statistics.presses += 1
        sessionPresses += 1
        var press = Press(startedAt: time, lastSignalAt: time)
        if let previous = presses[key], let startedAt = previous.startedAt {
            let interval = milliseconds(from: startedAt, to: time)
            if interval <= Statistics.longestInterval {
                statistics.addReentry(interval, released: previous.releasedAt.map { milliseconds(from: $0, to: time) }, key)
            }
            if isBlocking, interval <= blockLimit {
                press.isBlocked = true
                statistics.blocked += 1
            }
        }
        presses[key] = press
        return press.isBlocked ? .block : .pass
    }

    public mutating func setPaused(_ paused: Bool) {
        guard paused != isPaused else { return }
        isPaused = paused
        // 멈춘 동안의 간격은 재지 않는다. 막던 누름은 뗄 때까지 마저 막는다.
        presses = presses.filter { $0.value.isDown && $0.value.isBlocked }.mapValues {
            var press = $0
            press.isLeftover = true
            return press
        }
    }

    /// 신호를 놓쳤을 수 있을 때 부른다. 눌린 상태를 잊어 잘못 세거나 계속 막지 않게 한다.
    public mutating func forgetPresses() {
        presses = [:]
    }

    public mutating func resetStatistics() {
        statistics = Statistics()
        sessionPresses = 0
    }

    private mutating func finishLeftover(_ signal: Signal, _ key: Key, at time: UInt64) -> Verdict? {
        guard let press = presses[key], press.isLeftover else { return nil }
        if press.lostRelease(signal, at: time) {
            presses[key] = nil
            return nil
        }
        if signal == .up { presses[key] = nil } else { presses[key]?.lastSignalAt = time }
        return .block
    }
}

private func milliseconds(from start: UInt64, to end: UInt64) -> Int {
    end > start ? Int((end - start) / 1_000_000) : 0
}
