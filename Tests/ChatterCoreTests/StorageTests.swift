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
    #"{"settings":{"blockLimit":85,"isBlocking":false,"showsAll":false,"suspectLimit":85},"statistics":{"presses":2,"blocked":0,"intervals":[{"kind":"reentry","ms":40,"key":"F","count":1},{"kind":"reentry","ms":40,"key":"F","count":1}]}}"#])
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
