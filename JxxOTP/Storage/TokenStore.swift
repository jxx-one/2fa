import Combine
import Foundation

// MARK: - TokenSortOption

enum TokenSortOption: Equatable, Sendable {
    case issuer
    case createdAt
}

// MARK: - TokenStoreError

enum TokenStoreError: LocalizedError {
    case tokenNotFound
    case tokenAlreadyExists
    case keychain(Error)
    case persistence(String)

    var errorDescription: String? {
        switch self {
        case .tokenNotFound:
            return "未找到该账户，它可能已被删除。"
        case .tokenAlreadyExists:
            return "该账户已存在。"
        case .keychain(let error):
            return "无法访问钥匙串：\(error.localizedDescription)"
        case .persistence(let reason):
            return reason
        }
    }
}

// MARK: - TokenStore

/// 账户元数据与密钥的协调者：
/// - 元数据（绝不含 secret）写入 Application Support/JxxOTP/tokens.json，排除 iCloud/iTunes 备份，atomic + 完整文件保护；
/// - secret 只通过 KeychainStore 存取；
/// - 所有公开方法都应在主线程调用（类本身不使用 @MainActor，避免 Swift 5 模式下的并发标注问题）。
final class TokenStore: ObservableObject {
    @Published private(set) var tokens: [Token] = []
    /// 启动加载元数据/密钥时的非致命问题（中文，不含 secret/验证码）；无问题时 nil。
    @Published private(set) var loadWarning: String? = nil

    private let keychain: KeychainStore
    private let metadataURL: URL

    /// Keychain 读取发生“非未找到”错误时暂存的元数据：这些条目可能只是暂时不可读，
    /// 保留并在后续写入元数据时一并写回，避免被当前可见列表覆盖后永久丢失。
    private var preservedMetadata: [TokenMetadata] = []

    /// 上一次成功元数据的备份位置：tokens.json.bak（与主文件同目录，同受备份排除）。
    private var backupURL: URL {
        metadataURL.appendingPathExtension("bak")
    }

    init(keychain: KeychainStore = KeychainStore(), metadataURL: URL? = nil) {
        self.keychain = keychain
        self.metadataURL = metadataURL ?? TokenStore.defaultMetadataURL()
        loadFromDisk()
    }

    // MARK: - 加载

    /// 默认路径：Application Support/JxxOTP/tokens.json。
    private static func defaultMetadataURL() -> URL {
        let fileManager = FileManager.default
        let baseDirectory = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        return baseDirectory
            .appendingPathComponent(AppConfig.metadataDirectoryName, isDirectory: true)
            .appendingPathComponent(AppConfig.metadataFileName, isDirectory: false)
    }

    private func loadFromDisk() {
        let metadata: [TokenMetadata]
        var didRecoverFromBackup = false

        if let primary = decodeMetadata(at: metadataURL) {
            metadata = primary
        } else if let backup = decodeMetadata(at: backupURL) {
            // 主文件缺失/损坏，但存在上一次成功写入的备份：尽量恢复，至少不让已有账户凭空消失。
            metadata = backup
            didRecoverFromBackup = true
        } else if FileManager.default.fileExists(atPath: metadataURL.path) {
            // 主文件存在但无法解码，且没有可用备份：不崩溃，也不在之后静默覆盖损坏文件（持久化前会另存取证副本）。
            tokens = []
            preservedMetadata = []
            loadWarning = "账户列表文件已损坏或无法读取，无法恢复其中的账户。旧密钥可能仍留在钥匙串中，但应用无法再关联它们；请重新扫描、导入或手动添加账户。"
            return
        } else {
            // 首次启动：没有元数据文件视为空列表，不是错误。
            tokens = []
            preservedMetadata = []
            loadWarning = nil
            return
        }

        var loadedTokens: [Token] = []
        var preserved: [TokenMetadata] = []
        var missingCount = 0
        var failedCount = 0

        for item in metadata {
            do {
                if let secret = try keychain.readSecret(for: item.id) {
                    loadedTokens.append(item.makeToken(secret: secret))
                } else {
                    // 明确返回“未找到”：元数据还在但密钥已不在钥匙串，跳过以避免“空壳”账户。
                    missingCount += 1
                }
            } catch {
                // 非“未找到”错误（例如设备暂时未解锁、Keychain 暂时不可用）：密钥可能稍后可恢复。
                // 保留元数据，避免之后任意一次增删改/排序用当前可见列表把该账户永久剔除。
                preserved.append(item)
                failedCount += 1
            }
        }

        preservedMetadata = preserved
        loadedTokens.sort { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }

        tokens = loadedTokens

        var notes: [String] = []
        if didRecoverFromBackup {
            notes.append("账户列表主文件损坏或丢失，已从备份恢复；备份之后新增的账户可能需要重新添加。")
        }
        if failedCount > 0 {
            notes.append("有 \(failedCount) 个账户的密钥暂时无法读取，已保留其元数据并在下次启动时重试；请确认设备已解锁后重新打开应用。")
        }
        if missingCount > 0 {
            notes.append("有 \(missingCount) 个账户的密钥缺失，已跳过显示；请重新扫描、导入或手动添加这些账户。")
        }
        loadWarning = notes.isEmpty ? nil : notes.joined(separator: "\n")
    }

    private func decodeMetadata(at url: URL) -> [TokenMetadata]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode([TokenMetadata].self, from: data)
    }

    func clearLoadWarning() {
        loadWarning = nil
    }

    // MARK: - 重复检查

    /// issuer/account 去首尾空白后大小写不敏感比较；excluding 用于编辑时排除自己。
    func duplicateToken(issuer: String, account: String, excluding id: UUID? = nil) -> Token? {
        let targetIssuer = issuer.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetAccount = account.trimmingCharacters(in: .whitespacesAndNewlines)
        return tokens.first { token in
            if let excludingID = id, token.id == excludingID { return false }
            let tokenIssuer = token.issuer.trimmingCharacters(in: .whitespacesAndNewlines)
            let tokenAccount = token.account.trimmingCharacters(in: .whitespacesAndNewlines)
            return tokenIssuer.caseInsensitiveCompare(targetIssuer) == .orderedSame
                && tokenAccount.caseInsensitiveCompare(targetAccount) == .orderedSame
        }
    }

    // MARK: - 增删改

    /// 追加到末尾；sortOrder = 当前最大值 + 1；先写 Keychain，再写元数据；元数据失败回滚 Keychain。
    /// 不负责 issuer/account 重复检查（由表单确认后调用）。
    func add(_ token: Token) throws {
        guard !tokens.contains(where: { $0.id == token.id }) else {
            throw TokenStoreError.tokenAlreadyExists
        }

        var newToken = token
        let maxSortOrder = tokens.map { $0.sortOrder }.max()
        newToken.sortOrder = (maxSortOrder ?? -1) + 1

        // 1. 先写 Keychain（失败则什么都不落盘）。
        do {
            try keychain.saveSecret(newToken.secret, for: newToken.id)
        } catch {
            throw TokenStoreError.keychain(error)
        }

        // 2. 再写元数据；失败则回滚刚写入的密钥。
        var candidate = tokens
        candidate.append(newToken)
        do {
            try persistMetadata(candidate)
        } catch {
            try? keychain.deleteSecret(for: newToken.id)
            throw error
        }

        tokens = candidate
    }

    /// 按 id 更新 issuer/account/algorithm/digits/period；保留原 id、createdAt、sortOrder、secret（不改 Keychain）。
    /// 不拒绝重复（由表单校验并提示）。
    func update(_ token: Token) throws {
        guard let index = tokens.firstIndex(where: { $0.id == token.id }) else {
            throw TokenStoreError.tokenNotFound
        }

        var updated = tokens[index]
        updated.issuer = token.issuer
        updated.account = token.account
        updated.algorithm = token.algorithm
        updated.digits = token.digits
        updated.period = token.period

        var candidate = tokens
        candidate[index] = updated
        try persistMetadata(candidate)
        tokens = candidate
    }

    /// 先删 Keychain，再写元数据；元数据失败时尝试恢复 Keychain 并抛出。
    func delete(id: UUID) throws {
        guard let index = tokens.firstIndex(where: { $0.id == id }) else {
            throw TokenStoreError.tokenNotFound
        }
        let removedToken = tokens[index]

        do {
            try keychain.deleteSecret(for: id)
        } catch {
            throw TokenStoreError.keychain(error)
        }

        var candidate = tokens
        candidate.remove(at: index)
        do {
            try persistMetadata(candidate)
        } catch {
            // 元数据写入失败：尝试恢复密钥，避免账户看似还在却无法生成验证码。
            try? keychain.saveSecret(removedToken.secret, for: id)
            throw error
        }

        tokens = candidate
    }

    // MARK: - 排序

    /// 拖动排序：按 IndexSet/toOffset 重排并重写 sortOrder；失败回滚并抛出。
    func move(fromOffsets source: IndexSet, toOffset destination: Int) throws {
        let previous = tokens
        var reordered = previous
        reordered.moveElements(fromOffsets: source, toOffset: destination)

        var updated: [Token] = []
        updated.reserveCapacity(reordered.count)
        for (index, token) in reordered.enumerated() {
            var mutableToken = token
            mutableToken.sortOrder = index
            updated.append(mutableToken)
        }

        do {
            try persistMetadata(updated)
        } catch {
            tokens = previous
            throw error
        }
        tokens = updated
    }

    /// 排序并重写 sortOrder；.issuer 按发行方/账户本地化不区分大小写，.createdAt 按创建时间升序。
    func sort(by option: TokenSortOption) throws {
        let previous = tokens
        let sorted: [Token]

        switch option {
        case .issuer:
            sorted = previous.sorted { lhs, rhs in
                let issuerOrder = lhs.issuer.localizedCaseInsensitiveCompare(rhs.issuer)
                if issuerOrder != .orderedSame { return issuerOrder == .orderedAscending }
                let accountOrder = lhs.account.localizedCaseInsensitiveCompare(rhs.account)
                if accountOrder != .orderedSame { return accountOrder == .orderedAscending }
                if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
                return lhs.id.uuidString < rhs.id.uuidString
            }

        case .createdAt:
            sorted = previous.sorted { lhs, rhs in
                if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
                if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
                return lhs.id.uuidString < rhs.id.uuidString
            }
        }

        var updated: [Token] = []
        updated.reserveCapacity(sorted.count)
        for (index, token) in sorted.enumerated() {
            var mutableToken = token
            mutableToken.sortOrder = index
            updated.append(mutableToken)
        }

        do {
            try persistMetadata(updated)
        } catch {
            tokens = previous
            throw error
        }
        tokens = updated
    }

    // MARK: - 元数据持久化

    /// 把候选列表写入 tokens.json。只编码 TokenMetadata（结构上不含 secret 字段）。
    /// 若启动时有因 Keychain 暂时不可读而保留的元数据，会一并写回，避免被当前可见列表覆盖后永久丢失。
    private func persistMetadata(_ candidate: [Token]) throws {
        var metadata = candidate.map { TokenMetadata(token: $0) }

        // 保留未能读取密钥的条目：ID 已在候选列表中的以候选为准；其余追加到末尾。
        let candidateIDs = Set(metadata.map { $0.id })
        var nextOrder = (metadata.map { $0.sortOrder }.max() ?? -1) + 1
        for var item in preservedMetadata where !candidateIDs.contains(item.id) {
            item.sortOrder = nextOrder
            nextOrder += 1
            metadata.append(item)
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        let data: Data
        do {
            data = try encoder.encode(metadata)
        } catch {
            throw TokenStoreError.persistence("无法生成账户列表数据，请重试。")
        }

        let directoryURL = metadataURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
            try excludeFromBackup(directoryURL)

            // 写前备份：只在上一次主文件仍可解码时更新 .bak，避免损坏内容覆盖掉原本可用的备份。
            if let existingData = try? Data(contentsOf: metadataURL) {
                if (try? JSONDecoder().decode([TokenMetadata].self, from: existingData)) != nil {
                    try? existingData.write(to: backupURL, options: [.atomic, .completeFileProtection])
                    try? excludeFromBackup(backupURL)
                } else if !FileManager.default.fileExists(atPath: corruptURL.path) {
                    // 主文件已损坏：保留一份取证副本，避免首次写入后无法再排查损坏原因。
                    try? existingData.write(to: corruptURL, options: [.atomic, .completeFileProtection])
                }
            }

            try data.write(to: metadataURL, options: [.atomic, .completeFileProtection])
            try excludeFromBackup(metadataURL)
        } catch {
            throw TokenStoreError.persistence("无法保存账户列表，请检查设备可用存储空间后重试。")
        }
    }

    /// 损坏主文件的取证副本路径：tokens.json.corrupt（不参与恢复，仅保留现场）。
    private var corruptURL: URL {
        metadataURL.appendingPathExtension("corrupt")
    }

    /// 标记目录/文件不参与备份（iCloud 与 iTunes/Finder 备份）。
    private func excludeFromBackup(_ url: URL) throws {
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        var mutableURL = url
        try mutableURL.setResourceValues(resourceValues)
    }
}

// MARK: - 重排辅助

private extension Array where Element == Token {
    /// 与 SwiftUI `move(fromOffsets:toOffset:)` 语义一致：
    /// destination 是移除元素前数组中的插入位置；移除后按被移除且位于 destination 之前的元素数量修正。
    mutating func moveElements(fromOffsets source: IndexSet, toOffset destination: Int) {
        guard !isEmpty, !source.isEmpty else { return }

        let validOffsets = source.sorted().filter { $0 >= 0 && $0 < count }
        guard !validOffsets.isEmpty else { return }

        // 注意：本方法位于 Array 扩展内，`min`/`max` 会被解析为 Array 的实例方法；
        // 必须显式使用 Swift 标准库的全局函数，否则会编译失败。
        let clampedDestination = Swift.min(Swift.max(destination, 0), count)
        let adjustedDestination = clampedDestination - validOffsets.filter { $0 < clampedDestination }.count
        let movingTokens = validOffsets.map { self[$0] }

        for offset in validOffsets.reversed() {
            remove(at: offset)
        }
        let insertionIndex = Swift.min(Swift.max(adjustedDestination, 0), count)
        insert(contentsOf: movingTokens, at: insertionIndex)
    }
}
