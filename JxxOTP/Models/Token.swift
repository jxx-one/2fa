import Foundation

/// 内存中的完整账户模型。`secret` 只允许保存在 Keychain 与内存中，
/// 绝不通过 `TokenMetadata` 写入 UserDefaults / JSON / 日志。
struct Token: Identifiable, Equatable, Sendable {
    let id: UUID
    var issuer: String
    var account: String
    var secret: String
    var algorithm: OTPAlgorithm
    var digits: Int
    var period: Int
    let createdAt: Date
    var sortOrder: Int

    init(
        id: UUID = UUID(),
        issuer: String,
        account: String,
        secret: String,
        algorithm: OTPAlgorithm = .sha1,
        digits: Int = 6,
        period: Int = 30,
        createdAt: Date = Date(),
        sortOrder: Int = 0
    ) {
        self.id = id
        self.issuer = issuer
        self.account = account
        self.secret = secret
        self.algorithm = algorithm
        self.digits = digits
        self.period = period
        self.createdAt = createdAt
        self.sortOrder = sortOrder
    }
}

/// 可持久化的账户元数据：**不包含 secret**。
struct TokenMetadata: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    var issuer: String
    var account: String
    var algorithm: OTPAlgorithm
    var digits: Int
    var period: Int
    let createdAt: Date
    var sortOrder: Int

    init(token: Token) {
        self.id = token.id
        self.issuer = token.issuer
        self.account = token.account
        self.algorithm = token.algorithm
        self.digits = token.digits
        self.period = token.period
        self.createdAt = token.createdAt
        self.sortOrder = token.sortOrder
    }

    func makeToken(secret: String) -> Token {
        Token(
            id: id,
            issuer: issuer,
            account: account,
            secret: secret,
            algorithm: algorithm,
            digits: digits,
            period: period,
            createdAt: createdAt,
            sortOrder: sortOrder
        )
    }
}
