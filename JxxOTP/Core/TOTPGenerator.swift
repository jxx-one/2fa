import Foundation
import CryptoKit

/// 同一时间点计算出的当前码 / 下一个码 / 倒计时快照，保证卡片上三者一致。
struct TOTPSnapshot: Equatable, Sendable {
    let currentCode: String
    let nextCode: String
    let remainingSeconds: Int
    let period: Int
    /// 剩余时间比例，1 表示周期刚开始，接近 0 表示即将切换。
    let progress: Double
    let counter: UInt64
    let generatedAt: Date
}

enum TOTPError: LocalizedError, Equatable {
    case invalidSecret(String)
    case invalidDigits
    case invalidPeriod

    var errorDescription: String? {
        switch self {
        case .invalidSecret(let message):
            return "无法生成验证码：\(message)"
        case .invalidDigits:
            return "验证码位数只能是 6 或 8。"
        case .invalidPeriod:
            return "周期必须是大于 0 的整数（秒）。"
        }
    }
}

/// RFC 6238 / RFC 4226 TOTP 实现。纯本地计算，不联网、不记录密钥。
enum TOTPGenerator {

    // MARK: - Public

    /// 生成指定时间点的 TOTP。`counterOffset` 用于验证时前后移动时间步长。
    static func generate(
        secret: String,
        algorithm: OTPAlgorithm,
        digits: Int,
        period: Int,
        date: Date = Date(),
        counterOffset: Int = 0
    ) throws -> String {
        let key = try secretKey(from: secret)
        try validate(digits: digits, period: period)
        let base = counter(for: date, period: period)
        let target = adjustedCounter(base: base, offset: counterOffset)
        return hotp(key: key, counter: target, algorithm: algorithm, digits: digits)
    }

    /// 同时生成当前码、下一个码与倒计时信息。
    static func snapshot(
        secret: String,
        algorithm: OTPAlgorithm,
        digits: Int,
        period: Int,
        date: Date = Date()
    ) throws -> TOTPSnapshot {
        let key = try secretKey(from: secret)
        try validate(digits: digits, period: period)

        let base = counter(for: date, period: period)
        let next = base == UInt64.max ? UInt64.max : base + 1
        let currentCode = hotp(key: key, counter: base, algorithm: algorithm, digits: digits)
        let nextCode = hotp(key: key, counter: next, algorithm: algorithm, digits: digits)

        let periodDouble = Double(period)
        let seconds = max(0, date.timeIntervalSince1970)
        let elapsed = seconds - floor(seconds / periodDouble) * periodDouble
        let clampedElapsed = min(max(elapsed, 0), periodDouble)
        let remainingDouble = periodDouble - clampedElapsed
        let remaining = min(period, max(1, Int(ceil(remainingDouble))))
        let progress = min(1, max(0, remainingDouble / periodDouble))

        return TOTPSnapshot(
            currentCode: currentCode,
            nextCode: nextCode,
            remainingSeconds: remaining,
            period: period,
            progress: progress,
            counter: base,
            generatedAt: date
        )
    }

    /// 校验用户输入的验证码；默认允许前后各 1 个时间步长（±30 秒，RFC 6238 推荐）。
    static func verify(
        code: String,
        secret: String,
        algorithm: OTPAlgorithm,
        digits: Int,
        period: Int,
        date: Date = Date(),
        tolerance: Int = 1
    ) -> Bool {
        let normalized = code.filter { !$0.isWhitespace }
        guard digits == 6 || digits == 8,
              normalized.count == digits,
              normalized.allSatisfy({ $0.isNumber }) else {
            return false
        }

        let window = max(0, tolerance)
        for offset in -window...window {
            guard let candidate = try? generate(
                secret: secret,
                algorithm: algorithm,
                digits: digits,
                period: period,
                date: date,
                counterOffset: offset
            ) else {
                continue
            }
            if constantTimeEquals(candidate, normalized) {
                return true
            }
        }
        return false
    }

    // MARK: - Private

    private static func validate(digits: Int, period: Int) throws {
        guard digits == 6 || digits == 8 else { throw TOTPError.invalidDigits }
        guard period > 0 else { throw TOTPError.invalidPeriod }
    }

    private static func secretKey(from secret: String) throws -> SymmetricKey {
        do {
            let data = try Base32.decode(secret)
            return SymmetricKey(data: data)
        } catch {
            throw TOTPError.invalidSecret(error.localizedDescription)
        }
    }

    private static func counter(for date: Date, period: Int) -> UInt64 {
        let seconds = max(0, date.timeIntervalSince1970)
        let value = seconds / Double(period)
        if value >= Double(UInt64.max) { return UInt64.max }
        return UInt64(value)
    }

    private static func adjustedCounter(base: UInt64, offset: Int) -> UInt64 {
        guard offset != 0 else { return base }
        if offset > 0 {
            let (sum, overflow) = base.addingReportingOverflow(UInt64(offset))
            return overflow ? UInt64.max : sum
        }
        let delta = UInt64(offset.magnitude)
        return base >= delta ? base - delta : 0
    }

    private static func hotp(
        key: SymmetricKey,
        counter: UInt64,
        algorithm: OTPAlgorithm,
        digits: Int
    ) -> String {
        var bigEndian = counter.bigEndian
        let counterData = withUnsafeBytes(of: &bigEndian) { Data($0) }

        let mac: Data
        switch algorithm {
        case .sha1:
            mac = Data(HMAC<Insecure.SHA1>.authenticationCode(for: counterData, using: key))
        case .sha256:
            mac = Data(HMAC<SHA256>.authenticationCode(for: counterData, using: key))
        case .sha512:
            mac = Data(HMAC<SHA512>.authenticationCode(for: counterData, using: key))
        }

        let hash = [UInt8](mac)
        guard hash.count >= 20 else {
            return String(repeating: "0", count: digits)
        }

        let offset = Int(hash[hash.count - 1] & 0x0F)
        guard offset + 3 < hash.count else {
            return String(repeating: "0", count: digits)
        }

        let binary = (UInt32(hash[offset] & 0x7F) << 24)
            | (UInt32(hash[offset + 1]) << 16)
            | (UInt32(hash[offset + 2]) << 8)
            | UInt32(hash[offset + 3])

        let modulus: UInt32 = digits == 8 ? 100_000_000 : 1_000_000
        let value = Int(binary % modulus)
        return String(format: "%0\(digits)d", value)
    }

    private static func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
        let a = Array(lhs.utf8)
        let b = Array(rhs.utf8)
        guard a.count == b.count else { return false }
        var difference: UInt8 = 0
        for index in a.indices {
            difference |= a[index] ^ b[index]
        }
        return difference == 0
    }
}
