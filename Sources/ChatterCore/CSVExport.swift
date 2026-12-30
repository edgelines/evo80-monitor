import Foundation

extension Statistics {
    /// Windows 판과 같은 항목 이름과 네 칸을 쓴다. 그쪽에 없는 macOS 자동 반복은 합치고 300ms 초과는 뺀다.
    /// 뗀 뒤 시간도 그쪽에 없다. 앞의 줄이 달라지지 않게 맨 끝에만 붙인다.
    public func csv() -> Data {
        var lines = ["항목,간격(ms),키,횟수", "전체 누름,,,\(presses)", "실제 차단,,,\(blocked)"]
        let sections: [(name: String, kinds: Set<Kind>)] = [
            ("재입력", [.reentry]),
            ("떼기 전 반복", [.repeatSignal, .systemRepeat]),
            ("첫 반복(떼기 전 반복의 일부)", [.firstRepeat, .firstSystemRepeat]),
        ]
        for section in sections {
            var counts: [Int: [Key: Int]] = [:]
            for (bucket, count) in buckets where section.kinds.contains(bucket.kind) && bucket.milliseconds <= Self.longestInterval {
                counts[bucket.milliseconds, default: [:]][bucket.key, default: 0] += count
            }
            for (milliseconds, keys) in counts.sorted(by: { $0.key < $1.key }) {
                for (key, count) in keys.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
                    lines.append("\(section.name),\(milliseconds),\(key.rawValue),\(count)")
                }
            }
        }
        for (release, count) in sortedReleases {
            lines.append("뗀 뒤 다시 누름(재입력 \(release.milliseconds)ms),\(release.released),\(release.key.rawValue),\(count)")
        }
        return Data([0xEF, 0xBB, 0xBF]) + Data((lines.joined(separator: "\r\n") + "\r\n").utf8)
    }
}
