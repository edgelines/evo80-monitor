import Foundation
import Testing
@testable import ChatterCore

private func sample() -> Statistics {
    var statistics = Statistics()
    statistics.presses = 1904
    statistics.add(.reentry, 141, .N)
    statistics.add(.reentry, 78, .F)
    for _ in 0..<14 { statistics.add(.systemRepeat, 32, .A) }
    statistics.add(.repeatSignal, 32, .A)
    statistics.add(.firstRepeat, 32, .A)
    statistics.add(.systemRepeat, 900, .A)
    return statistics
}

private func withStore(_ body: (StateStore) throws -> Void) throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    try body(StateStore(directory: folder))
}

@Test func csvMatchesWindowsFormat() {
    let data = sample().csv()
    #expect(data.prefix(3) == Data([0xEF, 0xBB, 0xBF]))
    #expect(String(decoding: data.dropFirst(3), as: UTF8.self) == [
        "항목,간격(ms),키,횟수", "전체 누름,,,1904", "실제 차단,,,0", "재입력,78,F,1", "재입력,141,N,1",
        "떼기 전 반복,32,A,15", "첫 반복(떼기 전 반복의 일부),32,A,1", "",
    ].joined(separator: "\r\n"))
}

@Test func restoresTotalsAndSettingsButStartsANewSession() throws {
    try withStore { store in
        #expect(try store.load().state == SavedState())
        var settings = Settings()
        settings.suspectLimit = 120
        settings.isBlocking = true
        try store.save(SavedState(statistics: sample(), settings: settings))
        let restored = try store.load().state
        #expect(restored == SavedState(statistics: sample(), settings: settings))
        var engine = ChatterEngine(statistics: restored.statistics)
        _ = engine.handle(.down, .Q, at: 1)
        #expect(engine.statistics.presses == 1905)
        #expect(engine.sessionPresses == 1)
    }
}

@Test func blockingIsOffAt85ByDefaultAndLimitsStayInRange() {
    var settings = Settings()
    #expect(!settings.isBlocking && settings.blockLimit == 85 && settings.suspectLimit == 85)
    settings.blockLimit = 200
    settings.suspectLimit = 0
    #expect(settings.blockLimit == 85 && settings.suspectLimit == 1)
}

@Test(arguments: ["{", #"{"settings":{"blockLimit":85,"isBlocking":false,"showsAll":false,"suspectLimit":85},"statistics":{"presses":9223372036854775807,"blocked":0,"intervals":[]}}"#,
    #"{"settings":{"blockLimit":85,"isBlocking":false,"showsAll":false,"suspectLimit":85},"statistics":{"presses":2,"blocked":0,"intervals":[{"kind":"reentry","ms":40,"key":"F","count":1},{"kind":"reentry","ms":40,"key":"F","count":1}]}}"#,
    // 겹친 줄, 간격보다 긴 뗀 뒤, 음수, 재입력보다 많은 횟수.
    damagedReleases(#"{"ms":40,"released":5,"key":"F","count":1},{"ms":40,"released":5,"key":"F","count":1}"#),
    damagedReleases(#"{"ms":40,"released":41,"key":"F","count":1}"#),
    damagedReleases(#"{"ms":40,"released":-1,"key":"F","count":1}"#),
    damagedReleases(#"{"ms":40,"released":5,"key":"F","count":2},{"ms":40,"released":6,"key":"F","count":1}"#)])
func damagedFileIsKeptAside(content: String) throws {
    try withStore { store in
        try store.save(SavedState(statistics: sample()))
        try Data(content.utf8).write(to: store.file)
        let (state, damaged) = try store.load()
        #expect(state == SavedState())
        #expect(try Data(contentsOf: #require(damaged)) == Data(content.utf8))
        #expect(!FileManager.default.fileExists(atPath: store.file.path))
    }
}

@Test func suspectRowsFollowTheLimit() {
    #expect(sample().rows(suspectsWithin: 85).map(\.id.milliseconds) == [78, 32])
    #expect(sample().rows(suspectsWithin: 77).map(\.id.milliseconds) == [32])
    #expect(sample().rows().map(\.count) == [1, 1, 1, 1, 14, 1])
}

private func damagedReleases(_ releases: String) -> String {
    #"{"settings":{"blockLimit":85,"isBlocking":false,"showsAll":false,"suspectLimit":85},"statistics":{"presses":3,"blocked":0,"intervals":[{"kind":"reentry","ms":40,"key":"F","count":2}],"releases":["#
        + releases + "]}}"
}

@Test func readsRecordsWithoutReleaseTime() throws {
    try withStore { store in
        let old = #"{"settings":{"blockLimit":85,"isBlocking":false,"showsAll":false,"suspectLimit":85},"statistics":{"presses":9,"blocked":1,"intervals":[{"kind":"reentry","ms":70,"key":"S","count":2}]}}"#
        try store.save(SavedState())
        try Data(old.utf8).write(to: store.file)
        var (state, damaged) = try store.load()
        #expect(damaged == nil && state.statistics.presses == 9 && state.statistics.blocked == 1)
        #expect(state.statistics.rows() == [.init(id: .init(kind: .reentry, milliseconds: 70), count: 2, keys: [(.S, 2)])])
        state.statistics.addReentry(70, released: 5, .S)
        try store.save(state)
        #expect(try store.load().state == state)
        // 옛 기록과 새 기록을 두 번 세지 않는다.
        #expect(state.statistics.rows(suspectsWithin: 85).map(\.id.released) == [5, nil])
        #expect(state.statistics.rows(suspectsWithin: 85).map(\.count) == [1, 2])
        #expect(state.statistics.suspects(.reentry, within: 85) == 3)
    }
}

@Test func rowsWithTheSameIntervalKeepOneOrder() {
    for start in 0..<12 {
        var statistics = Statistics()
        for step in 0..<12 { statistics.addReentry(70, released: (start + step) % 12, .S) }
        #expect(statistics.rows().map(\.id.released) == Array(0..<12))
    }
}

@Test func csvAddsReleaseTimeOnlyAtTheEnd() {
    var before = sample(), after = sample()
    for key in [Key.S, .A] { before.add(.reentry, 70, key) }
    before.add(.reentry, 60, .S)
    for key in [Key.S, .A] { after.addReentry(70, released: 5, key) }
    after.addReentry(60, released: 20, .S)
    #expect(after.csv() == before.csv() + Data([
        "뗀 뒤 다시 누름(재입력 60ms),20,S,1", "뗀 뒤 다시 누름(재입력 70ms),5,A,1", "뗀 뒤 다시 누름(재입력 70ms),5,S,1", "",
    ].joined(separator: "\r\n").utf8))
}
