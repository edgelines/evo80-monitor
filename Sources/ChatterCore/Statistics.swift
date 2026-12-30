/// 저장하는 것은 (유형, 간격, 키)와 재입력의 (간격, 뗀 뒤, 키)별 횟수뿐이다. 입력 순서나 시각은 담지 않는다.
public struct Statistics: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Codable, Sendable {
        /// 뗐다가 다시 누름.
        case reentry
        /// 떼기 전에 온 첫 신호. `repeatSignal`·`systemRepeat` 에도 함께 센다.
        case firstRepeat, firstSystemRepeat
        /// 떼기 전에 온 모든 신호. macOS 가 자동 반복이라고 표시한 것은 `systemRepeat` 이다.
        case repeatSignal, systemRepeat
    }

    public struct Bucket: Hashable, Sendable {
        public var kind: Kind
        public var milliseconds: Int
        public var key: Key

        public init(_ kind: Kind, _ milliseconds: Int, _ key: Key) {
            self.kind = kind
            self.milliseconds = milliseconds
            self.key = key
        }
    }

    /// 재입력을 뗀 뒤 시간으로 다시 나눈 것. 같은 재입력이 `buckets` 에도 있으므로 더하면 안 된다.
    public struct Release: Hashable, Sendable {
        /// 재입력 간격.
        public var milliseconds: Int
        /// 앞 누름을 뗀 때부터 다시 누를 때까지.
        public var released: Int
        public var key: Key

        public init(_ milliseconds: Int, released: Int, _ key: Key) {
            self.milliseconds = milliseconds
            self.released = released
            self.key = key
        }
    }

    public static let longestInterval = 300
    /// 300ms 를 넘긴 반복은 모두 이 칸에 모은다.
    public static let overflow = longestInterval + 1

    public internal(set) var presses = 0
    public internal(set) var blocked = 0
    public internal(set) var buckets: [Bucket: Int] = [:]
    /// 뗀 뒤를 재기 전의 옛 기록은 여기에 없다.
    public internal(set) var releases: [Release: Int] = [:]

    public init() {}

    mutating func add(_ kind: Kind, _ milliseconds: Int, _ key: Key) {
        buckets[Bucket(kind, min(milliseconds, Self.overflow), key), default: 0] += 1
    }

    mutating func addReentry(_ milliseconds: Int, released: Int?, _ key: Key) {
        add(.reentry, milliseconds, key)
        guard let released else { return }
        releases[Release(milliseconds, released: min(released, milliseconds), key), default: 0] += 1
    }

    /// 재입력 가운데 뗀 뒤 시간을 아는 횟수.
    private var reentriesWithRelease: [Bucket: Int] {
        releases.reduce(into: [:]) { $0[Bucket(.reentry, $1.key.milliseconds, $1.key.key), default: 0] += $1.value }
    }

    public func suspects(_ kind: Kind, within limit: Int) -> Int {
        buckets.reduce(0) { $1.key.kind == kind && $1.key.milliseconds <= limit ? $0 + $1.value : $0 }
    }

    public struct Row: Identifiable, Equatable, Sendable {
        public struct ID: Hashable, Sendable {
            public var kind: Kind
            public var milliseconds: Int
            /// 뗀 뒤 시간. 재입력이 아니거나 옛 기록이면 없다.
            public var released: Int?
        }

        public var id: ID
        public var count: Int
        public var keys: [(key: Key, count: Int)]

        public static func == (a: Row, b: Row) -> Bool {
            a.id == b.id && a.count == b.count && a.keys.elementsEqual(b.keys, by: ==)
        }
    }

    /// `limit` 을 주면 그 간격 이하의 재입력과 첫 반복만 돌려준다.
    /// macOS 가 만든 자동 반복은 채터링이 아니므로 의심에 넣지 않는다.
    public func rows(suspectsWithin limit: Int? = nil) -> [Row] {
        var groups: [Row.ID: [(key: Key, count: Int)]] = [:]
        let known = reentriesWithRelease
        for (bucket, total) in buckets {
            if let limit {
                guard bucket.kind == .reentry || bucket.kind == .firstRepeat, bucket.milliseconds <= limit else { continue }
            }
            let count = total - known[bucket, default: 0]
            guard count > 0 else { continue }
            groups[.init(kind: bucket.kind, milliseconds: bucket.milliseconds), default: []].append((bucket.key, count))
        }
        for (release, count) in releases where release.milliseconds <= limit ?? Self.longestInterval {
            groups[.init(kind: .reentry, milliseconds: release.milliseconds, released: release.released), default: []]
                .append((release.key, count))
        }
        let order = Dictionary(uniqueKeysWithValues: Kind.allCases.enumerated().map { ($1, $0) })
        return groups.map { id, keys in
            Row(id: id, count: keys.reduce(0) { $0 + $1.count },
                keys: keys.sorted { ($1.count, $0.key.rawValue) < ($0.count, $1.key.rawValue) })
        }.sorted {
            (order[$0.id.kind]!, $0.id.milliseconds, $0.id.released ?? .max) < (order[$1.id.kind]!, $1.id.milliseconds, $1.id.released ?? .max)
        }
    }
}

extension Statistics: Codable {
    private struct Record: Codable {
        var kind: Kind
        var ms: Int
        var key: Key
        var count: Int
    }

    private struct ReleaseRecord: Codable {
        var ms: Int
        var released: Int
        var key: Key
        var count: Int
    }

    private enum CodingKeys: String, CodingKey { case presses, blocked, intervals, releases }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        presses = try box.decode(Int.self, forKey: .presses)
        blocked = try box.decode(Int.self, forKey: .blocked)
        let records = try box.decode([Record].self, forKey: .intervals)
        // 옛 기록에는 없다.
        let releaseRecords = try box.decodeIfPresent([ReleaseRecord].self, forKey: .releases) ?? []
        // 더하다 넘칠 수 있는 값이나 겹친 줄은 앱이 만들지 않는 깨진 기록이다.
        let sane = 0...1_000_000_000_000
        buckets = Dictionary(records.map { (Bucket($0.kind, $0.ms, $0.key), $0.count) }) { first, _ in first }
        releases = Dictionary(releaseRecords.map { (Release($0.ms, released: $0.released, $0.key), $0.count) }) { first, _ in first }
        guard sane.contains(presses), sane.contains(blocked), buckets.count == records.count,
              records.allSatisfy({ sane.contains($0.count) && (0...Self.overflow).contains($0.ms) }),
              releases.count == releaseRecords.count,
              releaseRecords.allSatisfy({
                  sane.contains($0.count) && (0...Self.longestInterval).contains($0.ms) && $0.released >= 0 && $0.released <= $0.ms
              }),
              reentriesWithRelease.allSatisfy({ $0.value <= buckets[$0.key, default: 0] }) else {
            throw DecodingError.dataCorrupted(.init(codingPath: box.codingPath, debugDescription: "횟수나 간격이 범위를 벗어났다"))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var box = encoder.container(keyedBy: CodingKeys.self)
        try box.encode(presses, forKey: .presses)
        try box.encode(blocked, forKey: .blocked)
        // 저장 차례가 입력 차례를 드러내지 않게 정렬한다.
        let records = buckets.map { Record(kind: $0.key.kind, ms: $0.key.milliseconds, key: $0.key.key, count: $0.value) }
        try box.encode(records.sorted { ($0.kind.rawValue, $0.ms, $0.key.rawValue) < ($1.kind.rawValue, $1.ms, $1.key.rawValue) },
                       forKey: .intervals)
        try box.encode(sortedReleases.map { ReleaseRecord(ms: $0.key.milliseconds, released: $0.key.released, key: $0.key.key, count: $0.value) },
                       forKey: .releases)
    }

    var sortedReleases: [(key: Release, value: Int)] {
        releases.sorted {
            ($0.key.milliseconds, $0.key.released, $0.key.key.rawValue) < ($1.key.milliseconds, $1.key.released, $1.key.key.rawValue)
        }
    }
}
