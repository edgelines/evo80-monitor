import Testing
@testable import ChatterCore

private typealias Bucket = Statistics.Bucket

/// 밀리초로 신호를 넣는다. 실제 이벤트는 보내지 않는다.
private struct Driver {
    var engine = ChatterEngine()
    init(blocking limit: Int? = nil) {
        engine.isBlocking = limit != nil
        engine.blockLimit = limit ?? 85
    }
    mutating func send(_ signal: ChatterEngine.Signal, _ key: Key, _ ms: Double) -> ChatterEngine.Verdict {
        engine.handle(signal, key, at: UInt64((10_000 + ms) * 1_000_000))
    }
    /// 눌렀다 떼고 `gap` 뒤에 다시 누른 결과.
    mutating func retype(_ key: Key, after gap: Double, then next: Key? = nil) -> ChatterEngine.Verdict {
        _ = send(.down, key, 0)
        _ = send(.up, key, gap / 2)
        return send(.down, next ?? key, gap)
    }
}

@Test(arguments: [(5.0, true), (78, true), (85, true), (85.9, true), (86, false), (150, false)])
func blocksReentryUpToLimit(gap: Double, blocked: Bool) {
    var driver = Driver(blocking: 85)
    #expect(driver.retype(.F, after: gap) == (blocked ? .block : .pass))
    #expect(driver.engine.statistics.blocked == (blocked ? 1 : 0))
    #expect(driver.engine.statistics.buckets == [Bucket(.reentry, Int(gap), .F): 1])
    #expect(driver.engine.statistics.presses == 2)
}

@Test func countsButPassesWhenBlockingIsOff() {
    var driver = Driver()
    #expect(driver.retype(.F, after: 78) == .pass)
    #expect(driver.engine.statistics.suspects(.reentry, within: 85) == 1)
    #expect(driver.engine.statistics.blocked == 0)
}

@Test func otherKeysDoNotAffectEachOther() {
    var driver = Driver(blocking: 85)
    #expect(driver.retype(.F, after: 5, then: .A) == .pass)
    #expect(driver.engine.statistics.buckets.isEmpty)
    // F 와 A 를 겹쳐 눌러도 F 의 재입력만 막는다.
    #expect(driver.send(.down, .F, 60) == .block)
    #expect(driver.send(.up, .A, 61) == .pass)
    #expect(driver.send(.up, .F, 62) == .block)
}

@Test func measuresReentryOnlyUpTo300() {
    var inside = Driver(), outside = Driver()
    _ = inside.retype(.N, after: 300)
    _ = outside.retype(.N, after: 301)
    #expect(inside.engine.statistics.buckets == [Bucket(.reentry, 300, .N): 1])
    #expect(outside.engine.statistics.buckets.isEmpty)
}

@Test func holdingPassesAndIsNotSuspect() {
    var driver = Driver(blocking: 85)
    #expect(driver.send(.down, .A, 0) == .pass)
    for ms in [225.0, 255, 285] { #expect(driver.send(.systemRepeat, .A, ms) == .pass) }
    #expect(driver.send(.up, .A, 290) == .pass)
    let statistics = driver.engine.statistics
    #expect(statistics.presses == 1)
    #expect(statistics.buckets == [
        Bucket(.firstSystemRepeat, 225, .A): 1, Bucket(.systemRepeat, 225, .A): 1, Bucket(.systemRepeat, 30, .A): 2,
    ])
    #expect(statistics.rows(suspectsWithin: 300).isEmpty)
}

@Test func firstRawRepeatIsSuspectAndLaterOnesAreNot() {
    var driver = Driver(blocking: 85)
    for ms in [0.0, 32, 64] { #expect(driver.send(.down, .A, ms) == .pass) }
    #expect(driver.engine.statistics.buckets == [Bucket(.firstRepeat, 32, .A): 1, Bucket(.repeatSignal, 32, .A): 2])
    #expect(driver.engine.statistics.presses == 1)
    #expect(driver.engine.statistics.suspects(.firstRepeat, within: 85) == 1)
}

@Test func repeatsOver300GoToOneBucket() {
    var driver = Driver()
    _ = driver.send(.down, .A, 0)
    _ = driver.send(.systemRepeat, .A, 300)
    _ = driver.send(.systemRepeat, .A, 601)
    _ = driver.send(.systemRepeat, .A, 1500)
    #expect(driver.engine.statistics.buckets == [
        Bucket(.firstSystemRepeat, 300, .A): 1, Bucket(.systemRepeat, 300, .A): 1,
        Bucket(.systemRepeat, Statistics.overflow, .A): 2,
    ])
}

@Test func reentryIsMeasuredFromPressNotFromLastRepeat() {
    var driver = Driver(blocking: 85)
    _ = driver.send(.down, .A, 0)
    _ = driver.send(.systemRepeat, .A, 500)
    _ = driver.send(.up, .A, 510)
    #expect(driver.send(.down, .A, 540) == .pass)
}

@Test func blockedPressSwallowsItsRepeatsAndRelease() {
    var driver = Driver(blocking: 85)
    #expect(driver.retype(.F, after: 40) == .block)
    #expect(driver.send(.systemRepeat, .F, 265) == .block)
    // 누르는 도중에 끄거나 멈춰도 그 누름은 끝까지 막는다.
    driver.engine.isBlocking = false
    #expect(driver.send(.systemRepeat, .F, 295) == .block)
    driver.engine.setPaused(true)
    #expect(driver.send(.systemRepeat, .F, 325) == .block)
    #expect(driver.send(.up, .F, 330) == .block)
    #expect(driver.send(.down, .F, 340) == .pass)
    #expect(driver.send(.up, .F, 350) == .pass)
}

@Test func burstIsBlockedUntilItSettles() {
    var driver = Driver(blocking: 85)
    #expect(driver.retype(.W, after: 40) == .block)
    _ = driver.send(.up, .W, 50)
    #expect(driver.send(.down, .W, 100) == .block)
    _ = driver.send(.up, .W, 110)
    #expect(driver.send(.down, .W, 300) == .pass)
    #expect(driver.send(.up, .W, 350) == .pass)
}

@Test func pauseStopsCountingAndBlockingAndDoesNotSpanIntervals() {
    var driver = Driver(blocking: 85)
    _ = driver.send(.down, .F, 0)
    _ = driver.send(.up, .F, 10)
    driver.engine.setPaused(true)
    #expect(driver.send(.down, .F, 20) == .pass)
    #expect(driver.send(.up, .F, 30) == .pass)
    driver.engine.setPaused(false)
    #expect(driver.send(.down, .F, 40) == .pass)
    #expect(driver.engine.statistics.presses == 2)
    #expect(driver.engine.statistics.buckets.isEmpty)
    _ = driver.send(.up, .F, 50)
    #expect(driver.send(.down, .F, 100) == .block)
}

@Test func keyHeldBeforeWatchingIsNotCounted() {
    var driver = Driver(blocking: 85)
    #expect(driver.send(.systemRepeat, .A, 0) == .pass)
    #expect(driver.send(.systemRepeat, .A, 30) == .pass)
    #expect(driver.send(.up, .A, 40) == .pass)
    #expect(driver.send(.down, .A, 60) == .pass)
    #expect(driver.engine.statistics.presses == 1)
    #expect(driver.engine.statistics.suspects(.firstRepeat, within: 300) == 0)
}

@Test func pausedBlockedPressSwallowsRawRepeats() {
    var driver = Driver(blocking: 85)
    #expect(driver.retype(.F, after: 40) == .block)
    driver.engine.setPaused(true)
    #expect(driver.send(.down, .F, 50) == .block)
    #expect(driver.send(.systemRepeat, .F, 250) == .block)
    #expect(driver.send(.up, .F, 260) == .block)
    #expect(driver.send(.down, .F, 270) == .pass)
}

@Test func resumingOnlyFinishesTheOldPress() {
    var driver = Driver(blocking: 85)
    #expect(driver.retype(.F, after: 40) == .block)
    let before = driver.engine.statistics
    driver.engine.setPaused(true)
    driver.engine.setPaused(false)
    #expect(driver.send(.systemRepeat, .F, 260) == .block)
    #expect(driver.send(.up, .F, 270) == .block)
    #expect(driver.engine.statistics == before)
    #expect(driver.send(.down, .F, 290) == .pass)
    #expect(driver.engine.statistics.buckets == before.buckets)
    #expect(driver.engine.statistics.presses == before.presses + 1)
}

@Test(arguments: [false, true]) func lostReleaseDoesNotBlockTheNextPress(paused: Bool) {
    var driver = Driver(blocking: 85)
    #expect(driver.retype(.F, after: 40) == .block)
    driver.engine.setPaused(paused)
    #expect(driver.send(.down, .F, 2000) == .pass)
    #expect(driver.send(.systemRepeat, .F, 2250) == .pass)
    #expect(driver.send(.up, .F, 2300) == .pass)
}

@Test func forgettingPressesNeverLeavesAKeyBlocked() {
    var driver = Driver(blocking: 85)
    #expect(driver.retype(.F, after: 40) == .block)
    driver.engine.forgetPresses()
    #expect(driver.send(.down, .F, 60) == .pass)
}

@Test func resetClearsTotalsAndSession() {
    var driver = Driver(blocking: 85)
    _ = driver.retype(.F, after: 40)
    #expect(driver.engine.sessionPresses == 2)
    driver.engine.resetStatistics()
    #expect(driver.engine.statistics == Statistics())
    #expect(driver.engine.sessionPresses == 0)
}

private typealias Release = Statistics.Release

@Test func measuresTimeSinceReleasePerKey() {
    var driver = Driver()
    _ = driver.send(.down, .S, 0)
    _ = driver.send(.down, .A, 10)
    _ = driver.send(.up, .S, 65)
    _ = driver.send(.down, .S, 70.9)
    _ = driver.send(.up, .A, 80)
    _ = driver.send(.down, .A, 120)
    #expect(driver.engine.statistics.releases == [Release(70, released: 5, .S): 1, Release(110, released: 40, .A): 1])
    #expect(driver.engine.statistics.buckets == [Bucket(.reentry, 70, .S): 1, Bucket(.reentry, 110, .A): 1])
}

@Test func blockedReentriesAlsoHaveReleaseTime() {
    var driver = Driver(blocking: 85)
    _ = driver.send(.down, .S, 0)
    _ = driver.send(.up, .S, 40)
    #expect(driver.send(.down, .S, 45) == .block)
    _ = driver.send(.up, .S, 60)
    #expect(driver.send(.down, .S, 66) == .block)
    #expect(driver.engine.statistics.releases == [Release(45, released: 5, .S): 1, Release(21, released: 6, .S): 1])
}

@Test func lastReleaseCountsAndNeverExceedsTheInterval() {
    var twice = Driver(), reversed = Driver()
    for (signal, ms) in [(ChatterEngine.Signal.down, 0.0), (.up, 20), (.up, 65), (.down, 70)] { _ = twice.send(signal, .S, ms) }
    #expect(twice.engine.statistics.releases == [Release(70, released: 5, .S): 1])
    // 뗀 시각이 누른 시각보다 앞서 와도 간격을 넘지 않는다.
    for (signal, ms) in [(ChatterEngine.Signal.down, 0.0), (.up, -30), (.down, 70)] { _ = reversed.send(signal, .S, ms) }
    #expect(reversed.engine.statistics.releases == [Release(70, released: 70, .S): 1])
}

@Test func releaseTimeIsNotMeasuredOutsideReentry() {
    var long = Driver(), held = Driver(), paused = Driver(), forgotten = Driver()
    for (signal, ms) in [(ChatterEngine.Signal.down, 0.0), (.systemRepeat, 250), (.up, 350), (.down, 355)] { _ = long.send(signal, .S, ms) }
    _ = held.send(.down, .S, 0)
    _ = held.send(.down, .S, 30)
    _ = paused.send(.down, .S, 0)
    _ = paused.send(.up, .S, 65)
    paused.engine.setPaused(true)
    paused.engine.setPaused(false)
    _ = paused.send(.down, .S, 70)
    _ = forgotten.send(.down, .S, 0)
    _ = forgotten.send(.up, .S, 65)
    forgotten.engine.forgetPresses()
    _ = forgotten.send(.down, .S, 70)
    for driver in [long, held, paused, forgotten] { #expect(driver.engine.statistics.releases.isEmpty) }
}
