import Foundation

public struct Settings: Codable, Equatable, Sendable {
    public static let suspectRange = 1...300
    public static let blockRange = 1...85

    public var suspectLimit = 85 { didSet { suspectLimit = Self.clamp(suspectLimit, Self.suspectRange) } }
    public var blockLimit = 85 { didSet { blockLimit = Self.clamp(blockLimit, Self.blockRange) } }
    public var isBlocking = false
    public var showsAll = false

    public init() {}

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        suspectLimit = Self.clamp(try box.decode(Int.self, forKey: .suspectLimit), Self.suspectRange)
        blockLimit = Self.clamp(try box.decode(Int.self, forKey: .blockLimit), Self.blockRange)
        isBlocking = try box.decode(Bool.self, forKey: .isBlocking)
        showsAll = try box.decode(Bool.self, forKey: .showsAll)
    }

    private static func clamp(_ value: Int, _ range: ClosedRange<Int>) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }
}

public struct SavedState: Codable, Equatable, Sendable {
    public var statistics: Statistics
    public var settings: Settings

    public init(statistics: Statistics = Statistics(), settings: Settings = Settings()) {
        self.statistics = statistics
        self.settings = settings
    }
}

public struct StateStore: Sendable {
    public let file: URL

    public init(directory: URL) {
        file = directory.appending(path: "state.json")
    }

    /// 파일이 깨졌으면 지우지 않고 옆으로 옮긴다. 옮긴 곳을 함께 돌려준다.
    public func load() throws -> (state: SavedState, damaged: URL?) {
        guard FileManager.default.fileExists(atPath: file.path) else { return (SavedState(), nil) }
        let data = try Data(contentsOf: file)
        do {
            return (try JSONDecoder().decode(SavedState.self, from: data), nil)
        } catch {
            let aside = file.deletingLastPathComponent().appending(path: "state-damaged-\(Int(Date().timeIntervalSince1970)).json")
            try FileManager.default.moveItem(at: file, to: aside)
            return (SavedState(), aside)
        }
    }

    public func save(_ state: SavedState) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(state).write(to: file, options: .atomic)
    }
}
