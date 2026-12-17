import Foundation

/// RFC 4648 Base32 编解码（不填充输出）。用于 TOTP secret 的校验与规范化。
enum Base32Error: LocalizedError, Equatable {
    case empty
    case invalidCharacter(Character)
    case invalidLength
    case invalidPadding
    case invalidPaddingBits

    var errorDescription: String? {
        switch self {
        case .empty:
            return "密钥不能为空。"
        case .invalidCharacter(let character):
            return "密钥包含无效字符“\(character)”。Base32 密钥只能包含 A–Z 和 2–7。"
        case .invalidLength:
            return "密钥长度不合法，无法按 Base32 解码。"
        case .invalidPadding:
            return "密钥的 Base32 填充（=）格式不正确。"
        case .invalidPaddingBits:
            return "密钥末尾的比特不符合 Base32 规范。"
        }
    }
}

enum Base32 {
    private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")

    /// 解码 Base32。忽略空白与大小写；仅接受 A–Z、2–7 及末尾合法 `=` 填充。
    static func decode(_ string: String) throws -> Data {
        let compact = String(string.filter { !$0.isWhitespace })
        guard !compact.isEmpty else { throw Base32Error.empty }

        var normalized = compact.uppercased()

        if let paddingStart = normalized.firstIndex(of: "=") {
            let padding = normalized[paddingStart...]
            guard padding.allSatisfy({ $0 == "=" }) else { throw Base32Error.invalidPadding }
            guard [1, 3, 4, 6].contains(padding.count) else { throw Base32Error.invalidPadding }
            // 带填充的 Base32 总长度必须是 8 的倍数。
            guard normalized.count % 8 == 0 else { throw Base32Error.invalidPadding }
            normalized = String(normalized[..<paddingStart])
        }

        guard !normalized.isEmpty else { throw Base32Error.empty }

        var bytes: [UInt8] = []
        bytes.reserveCapacity(normalized.count * 5 / 8)
        var buffer: UInt32 = 0
        var bitsLeft = 0

        for character in normalized {
            guard let value = alphabet.firstIndex(of: character) else {
                throw Base32Error.invalidCharacter(character)
            }
            buffer = (buffer << 5) | UInt32(value)
            bitsLeft += 5
            while bitsLeft >= 8 {
                bitsLeft -= 8
                bytes.append(UInt8((buffer >> UInt32(bitsLeft)) & 0xFF))
            }
            if bitsLeft == 0 {
                buffer = 0
            } else {
                buffer &= (UInt32(1) << UInt32(bitsLeft)) - 1
            }
        }

        // 合法未填充 Base32 的长度余数只能是 0/2/4/5/7。
        // bitsLeft >= 5 表示剩余比特不足以构成合法编码；剩余比特必须为 0。
        if bitsLeft >= 5 { throw Base32Error.invalidLength }
        if buffer != 0 { throw Base32Error.invalidPaddingBits }
        guard !bytes.isEmpty else { throw Base32Error.empty }

        return Data(bytes)
    }

    /// 编码为无填充、大写的 Base32。
    static func encode(_ data: Data) -> String {
        guard !data.isEmpty else { return "" }

        let bytes = [UInt8](data)
        var output = ""
        output.reserveCapacity((bytes.count * 8 + 4) / 5)
        var buffer: UInt32 = 0
        var bitsLeft = 0

        for byte in bytes {
            buffer = (buffer << 8) | UInt32(byte)
            bitsLeft += 8
            while bitsLeft >= 5 {
                bitsLeft -= 5
                let index = Int((buffer >> UInt32(bitsLeft)) & 0x1F)
                output.append(alphabet[index])
            }
            if bitsLeft == 0 {
                buffer = 0
            } else {
                buffer &= (UInt32(1) << UInt32(bitsLeft)) - 1
            }
        }

        if bitsLeft > 0 {
            let index = Int((buffer << UInt32(5 - bitsLeft)) & 0x1F)
            output.append(alphabet[index])
        }

        return output
    }

    /// 校验并返回规范形式：去空白、去 `=` 填充、大写、重新编码。
    static func canonicalSecret(_ string: String) throws -> String {
        let data = try decode(string)
        return encode(data)
    }

    static func isValid(_ string: String) -> Bool {
        (try? decode(string)) != nil
    }
}
