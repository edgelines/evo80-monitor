import CoreGraphics
import Darwin

/// CGEvent 에서 필요한 것만 꺼낸다. 글자로 바꾸지 않는다.
public struct KeyEvent: Equatable, Sendable {
    public var signal: ChatterEngine.Signal
    public var key: Key
    public var time: UInt64

    /// A~Z 가 아니거나 다른 프로그램이 만들어 보낸 입력이면 nil.
    public init?(type: CGEventType, event: CGEvent, clock: EventClock = .now) {
        guard type == .keyDown || type == .keyUp,
              event.getIntegerValueField(.eventSourceUnixProcessID) == 0,
              let key = Key(keyCode: event.getIntegerValueField(.keyboardEventKeycode)) else { return nil }
        self.key = key
        signal = type == .keyUp ? .up : event.getIntegerValueField(.keyboardEventAutorepeat) != 0 ? .systemRepeat : .down
        time = clock.nanoseconds(event.timestamp)
    }
}

/// 이벤트 시각의 단위는 문서에는 나노초지만 Apple Silicon 에서는 mach 틱으로 올 수 있다. 지금 시각과 가까운 쪽으로 읽는다.
public struct EventClock: Sendable {
    var nanosecondsNow: UInt64
    var ticksNow: UInt64
    var numerator: UInt64
    var denominator: UInt64

    init(nanosecondsNow: UInt64, ticksNow: UInt64, numerator: UInt64, denominator: UInt64) {
        self.nanosecondsNow = nanosecondsNow
        self.ticksNow = ticksNow
        self.numerator = numerator
        self.denominator = denominator
    }

    private static let timebase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()

    public static var now: EventClock {
        EventClock(nanosecondsNow: clock_gettime_nsec_np(CLOCK_UPTIME_RAW), ticksNow: mach_absolute_time(),
                   numerator: UInt64(timebase.numer), denominator: UInt64(timebase.denom))
    }

    func nanoseconds(_ timestamp: UInt64) -> UInt64 {
        func distance(_ a: UInt64, _ b: UInt64) -> UInt64 { a > b ? a - b : b - a }
        if distance(timestamp, nanosecondsNow) <= distance(timestamp, ticksNow) { return timestamp }
        return timestamp * numerator / denominator
    }
}
