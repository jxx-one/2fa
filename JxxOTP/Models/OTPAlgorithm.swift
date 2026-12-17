import Foundation

/// 支持的 TOTP HMAC 算法。取值与 otpauth:// URI 中的 algorithm 参数一致。
enum OTPAlgorithm: String, Codable, CaseIterable, Identifiable, Sendable {
    case sha1 = "SHA1"
    case sha256 = "SHA256"
    case sha512 = "SHA512"

    var id: String { rawValue }

    var displayName: String { rawValue }
}
