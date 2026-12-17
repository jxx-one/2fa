import Foundation

/// 表单草稿（添加与编辑共用）。`secret` 只存在于内存；编辑时由原 Token 带入。
struct TokenDraft: Equatable, Sendable {
    var issuer: String
    var account: String
    var secret: String
    var algorithm: OTPAlgorithm
    var digits: Int
    var period: Int

    init(
        issuer: String = "",
        account: String = "",
        secret: String = "",
        algorithm: OTPAlgorithm = .sha1,
        digits: Int = 6,
        period: Int = 30
    ) {
        self.issuer = issuer
        self.account = account
        self.secret = secret
        self.algorithm = algorithm
        self.digits = digits
        self.period = period
    }

    init(token: Token) {
        self.init(
            issuer: token.issuer,
            account: token.account,
            secret: token.secret,
            algorithm: token.algorithm,
            digits: token.digits,
            period: token.period
        )
    }
}

/// 校验并规范化后的输入。
struct ValidatedTokenInput: Equatable, Sendable {
    let issuer: String
    let account: String
    let secret: String
    let algorithm: OTPAlgorithm
    let digits: Int
    let period: Int
}

enum TokenValidationError: LocalizedError, Equatable {
    case emptyAccount
    case emptySecret
    case invalidSecret(String)
    case invalidDigits
    case invalidPeriod

    var errorDescription: String? {
        switch self {
        case .emptyAccount:
            return "请输入账户名。"
        case .emptySecret:
            return "请输入 Base32 密钥。"
        case .invalidSecret(let message):
            return "密钥无效：\(message)"
        case .invalidDigits:
            return "验证码位数只能是 6 或 8。"
        case .invalidPeriod:
            return "周期必须是大于 0 的整数（秒）。"
        }
    }
}

extension TokenDraft {
    /// 校验并规范化表单输入。发行方为空时回退“未命名服务”；账户名必填。
    func validated() throws -> ValidatedTokenInput {
        let trimmedIssuer = issuer.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAccount = account.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAccount.isEmpty else { throw TokenValidationError.emptyAccount }

        let trimmedSecret = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSecret.isEmpty else { throw TokenValidationError.emptySecret }

        let canonicalSecret: String
        do {
            canonicalSecret = try Base32.canonicalSecret(trimmedSecret)
        } catch {
            throw TokenValidationError.invalidSecret(error.localizedDescription)
        }

        guard digits == 6 || digits == 8 else { throw TokenValidationError.invalidDigits }
        guard period > 0 else { throw TokenValidationError.invalidPeriod }

        return ValidatedTokenInput(
            issuer: trimmedIssuer.isEmpty ? AppConfig.defaultIssuer : trimmedIssuer,
            account: trimmedAccount,
            secret: canonicalSecret,
            algorithm: algorithm,
            digits: digits,
            period: period
        )
    }
}
