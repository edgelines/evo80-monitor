import CoreGraphics
import Testing
@testable import ChatterCore

/// 메모리에만 만들고 시스템에 보내지 않는다.
private func event(_ code: CGKeyCode, down: Bool = true, autorepeat: Bool = false, pid: Int64 = 0) -> CGEvent {
    let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)!
    event.setIntegerValueField(.eventSourceUnixProcessID, value: pid)
    event.setIntegerValueField(.keyboardEventAutorepeat, value: autorepeat ? 1 : 0)
    event.timestamp = 5_000_000
    return event
}

private let clock = EventClock(nanosecondsNow: 5_100_000, ticksNow: 122_400, numerator: 125, denominator: 3)

@Test func mapsEveryPhysicalLetterOnce() {
    #expect(Set(Key.byKeyCode.values) == Set(Key.allCases))
    #expect(Key(keyCode: 3) == .F)
    #expect(Key(keyCode: 49) == nil)
}

@Test func readsSignalKeyAndTime() {
    #expect(KeyEvent(type: .keyDown, event: event(3), clock: clock).map { [$0.key] } == [.F])
    #expect(KeyEvent(type: .keyDown, event: event(3), clock: clock)?.signal == .down)
    #expect(KeyEvent(type: .keyDown, event: event(3, autorepeat: true), clock: clock)?.signal == .systemRepeat)
    #expect(KeyEvent(type: .keyUp, event: event(3, down: false), clock: clock)?.signal == .up)
    #expect(KeyEvent(type: .keyDown, event: event(3), clock: clock)?.time == 5_000_000)
}

@Test func ignoresOtherKeysAndInputMadeByPrograms() {
    #expect(KeyEvent(type: .keyDown, event: event(49), clock: clock) == nil)
    #expect(KeyEvent(type: .keyDown, event: event(3, pid: 42), clock: clock) == nil)
}

@Test func readsTimestampsInEitherUnit() {
    #expect(clock.nanoseconds(5_000_000) == 5_000_000)
    #expect(clock.nanoseconds(120_000) == 5_000_000)
}
