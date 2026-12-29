/// 물리 A~Z 자리. 한글이나 다른 자판을 써도 키코드는 같다.
public enum Key: String, CaseIterable, Codable, Sendable {
    case A, B, C, D, E, F, G, H, I, J, K, L, M, N, O, P, Q, R, S, T, U, V, W, X, Y, Z

    public init?(keyCode: Int64) {
        guard let key = Self.byKeyCode[keyCode] else { return nil }
        self = key
    }

    /// Carbon `kVK_ANSI_*` 값.
    static let byKeyCode: [Int64: Key] = [
        0: .A, 1: .S, 2: .D, 3: .F, 4: .H, 5: .G, 6: .Z, 7: .X, 8: .C, 9: .V, 11: .B, 12: .Q, 13: .W,
        14: .E, 15: .R, 16: .Y, 17: .T, 31: .O, 32: .U, 34: .I, 35: .P, 37: .L, 38: .J, 40: .K, 45: .N, 46: .M,
    ]
}
