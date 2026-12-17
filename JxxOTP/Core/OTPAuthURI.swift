import Foundation

enum OTPAuthURIError: LocalizedError, Equatable {
    case malformed
    case unsupportedScheme
    case unsupportedType(String)
    case missingSecret
    case invalidSecret(String)
    case missingAccount
    case invalidAlgorithm(String)
    case invalidDigits(String)
    case invalidPeriod(String)
    case cannotBuild

    var errorDescription: String? {
        switch self {
        case .malformed:
            return "无法解析该链接，请确认它是完整的 otpauth:// 链接。"
        case .unsupportedScheme:
            return "仅支持 otpauth:// 开头的链接。"
        case .unsupportedType(let type):
            return "不支持的类型“\(type)”，Jxx OTP 仅支持 TOTP 账户。"
        case .missingSecret:
            return "链接中缺少 secret（密钥）参数。"
        case .invalidSecret(let message):
            return "链接中的密钥无效：\(message)"
        case .missingAccount:
            return "链接中缺少账户名。"
        case .invalidAlgorithm(let value):
            return "不支持的算法“\(value)”，仅支持 SHA1、SHA256、SHA512。"
        case .invalidDigits(let value):
            return "不支持的验证码位数“\(value)”，仅支持 6 或 8。"
        case .invalidPeriod(let value):
            return "不支持的周期“\(value)”，周期必须是正整数（秒）。"
        case .cannotBuild:
            return "无法生成 otpauth:// 链接，请检查账户信息。"
        }
    }
}

struct ParsedOTPAuth: Equatable, Sendable {
    let issuer: String
    let account: String
    let secret: String
    let algorithm: OTPAlgorithm
    let digits: Int
    let period: Int

    var draft: TokenDraft {
        TokenDraft(
            issuer: issuer,
            account: account,
            secret: secret,
            algorithm: algorithm,
            digits: digits,
            period: period
        )
    }
}

/// otpauth:// URI 的解析与生成。严格校验 scheme、type、secret、digits、period、algorithm；
/// 任何无效输入都抛出带中文说明的错误，不崩溃。
enum OTPAuthURI {

    private static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    // MARK: - Parsing

    static func parse(_ input: String) throws -> ParsedOTPAuth {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let components = URLComponents(string: trimmed) else {
            throw OTPAuthURIError.malformed
        }
        return try parse(components: components)
    }

    static func parse(url: URL) throws -> ParsedOTPAuth {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw OTPAuthURIError.malformed
        }
        return try parse(components: components)
    }

    private static func parse(components: URLComponents) throws -> ParsedOTPAuth {
        guard let rawScheme = components.scheme, !rawScheme.isEmpty else {
            throw OTPAuthURIError.malformed
        }
        guard rawScheme.lowercased() == "otpauth" else {
            throw OTPAuthURIError.unsupportedScheme
        }
        guard let rawType = components.host, !rawType.isEmpty else {
            throw OTPAuthURIError.malformed
        }
        guard rawType.lowercased() == "totp" else {
            throw OTPAuthURIError.unsupportedType(rawType.lowercased())
        }

        let parameters = queryParameters(from: components)

        // 标签：issuer:account。优先使用百分号编码形式，兼容少数把分隔冒号也编码的生成器。
        let rawPath = components.percentEncodedPath
        let rawLabel = rawPath.hasPrefix("/") ? String(rawPath.dropFirst()) : rawPath
        let label = try decodeLabel(rawLabel)

        let queryIssuer = (parameters["issuer"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let labelIssuer = label.issuer.trimmingCharacters(in: .whitespacesAndNewlines)
        let account = label.account.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !account.isEmpty else { throw OTPAuthURIError.missingAccount }

        let resolvedIssuer: String
        if !queryIssuer.isEmpty {
            resolvedIssuer = queryIssuer
        } else if !labelIssuer.isEmpty {
            resolvedIssuer = labelIssuer
        } else {
            resolvedIssuer = AppConfig.defaultIssuer
        }

        guard let rawSecret = parameters["secret"] else {
            throw OTPAuthURIError.missingSecret
        }
        let canonicalSecret: String
        do {
            canonicalSecret = try Base32.canonicalSecret(rawSecret)
        } catch {
            throw OTPAuthURIError.invalidSecret(error.localizedDescription)
        }

        let algorithm: OTPAlgorithm
        if let rawAlgorithm = parameters["algorithm"] {
            let trimmed = rawAlgorithm.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let parsed = OTPAlgorithm(rawValue: trimmed.uppercased()) else {
                throw OTPAuthURIError.invalidAlgorithm(trimmed)
            }
            algorithm = parsed
        } else {
            algorithm = .sha1
        }

        let digits: Int
        if let rawDigits = parameters["digits"] {
            let trimmed = rawDigits.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed == "6" || trimmed == "8" else {
                throw OTPAuthURIError.invalidDigits(trimmed)
            }
            digits = trimmed == "8" ? 8 : 6
        } else {
            digits = 6
        }

        let period: Int
        if let rawPeriod = parameters["period"] {
            let trimmed = rawPeriod.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let parsed = Int(trimmed), parsed > 0 else {
                throw OTPAuthURIError.invalidPeriod(trimmed)
            }
            period = parsed
        } else {
            period = 30
        }

        return ParsedOTPAuth(
            issuer: resolvedIssuer,
            account: account,
            secret: canonicalSecret,
            algorithm: algorithm,
            digits: digits,
            period: period
        )
    }

    private static func queryParameters(from components: URLComponents) -> [String: String] {
        var parameters: [String: String] = [:]
        for item in components.queryItems ?? [] {
            let key = item.name.lowercased()
            // 重复参数以第一个为准，避免歧义。
            if parameters[key] == nil {
                parameters[key] = item.value ?? ""
            }
        }
        return parameters
    }

    private static func decodeLabel(_ rawLabel: String) throws -> (issuer: String, account: String) {
        guard !rawLabel.isEmpty else { return ("", "") }

        if let separator = rawLabel.firstIndex(of: ":") {
            let rawIssuer = String(rawLabel[..<separator])
            let rawAccount = String(rawLabel[rawLabel.index(after: separator)...])
            return (try percentDecode(rawIssuer), try percentDecode(rawAccount))
        }

        // 未编码冒号，或分隔符本身被编码为 %3A：整体解码后再按第一个冒号拆分。
        let decoded = try percentDecode(rawLabel)
        if let separator = decoded.firstIndex(of: ":") {
            let issuer = String(decoded[..<separator])
            let account = String(decoded[decoded.index(after: separator)...])
            return (issuer, account)
        }
        return ("", decoded)
    }

    private static func percentDecode(_ value: String) throws -> String {
        guard let decoded = value.removingPercentEncoding else {
            throw OTPAuthURIError.malformed
        }
        return decoded
    }

    // MARK: - Building

    static func build(for token: Token) throws -> String {
        try build(
            issuer: token.issuer,
            account: token.account,
            secret: token.secret,
            algorithm: token.algorithm,
            digits: token.digits,
            period: token.period
        )
    }

    static func build(
        issuer: String,
        account: String,
        secret: String,
        algorithm: OTPAlgorithm,
        digits: Int,
        period: Int
    ) throws -> String {
        let trimmedIssuer = issuer.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedIssuer = trimmedIssuer.isEmpty ? AppConfig.defaultIssuer : trimmedIssuer
        let trimmedAccount = account.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedAccount.isEmpty, digits == 6 || digits == 8, period > 0 else {
            throw OTPAuthURIError.cannotBuild
        }

        let canonicalSecret: String
        do {
            canonicalSecret = try Base32.canonicalSecret(secret)
        } catch {
            throw OTPAuthURIError.cannotBuild
        }

        // 分别编码再以未编码冒号连接，避免 issuer/account 内的冒号破坏解析。
        let encodedIssuer = try encodeUnreserved(normalizedIssuer)
        let encodedAccount = try encodeUnreserved(trimmedAccount)

        var components = URLComponents()
        components.scheme = "otpauth"
        components.host = "totp"
        components.percentEncodedPath = "/" + encodedIssuer + ":" + encodedAccount
        components.queryItems = [
            URLQueryItem(name: "secret", value: canonicalSecret),
            URLQueryItem(name: "issuer", value: normalizedIssuer),
            URLQueryItem(name: "algorithm", value: algorithm.rawValue),
            URLQueryItem(name: "digits", value: String(digits)),
            URLQueryItem(name: "period", value: String(period))
        ]

        guard let url = components.url else { throw OTPAuthURIError.cannotBuild }
        return url.absoluteString
    }

    private static func encodeUnreserved(_ value: String) throws -> String {
        guard let encoded = value.addingPercentEncoding(withAllowedCharacters: unreserved) else {
            throw OTPAuthURIError.cannotBuild
        }
        return encoded
    }
}
