import Foundation
import Security

// MARK: - KeychainError

enum KeychainError: LocalizedError {
    case unexpectedStatus(OSStatus, operation: String)
    case invalidData

    var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status, let operation):
            return "\(operation)失败：\(KeychainError.message(for: status))"
        case .invalidData:
            return "密钥数据无法解析，请重新添加该账户。"
        }
    }

    /// 把常见 OSStatus 映射为中文说明；任何情况下都不包含 secret。
    private static func message(for status: OSStatus) -> String {
        switch status {
        case errSecNotAvailable:
            return "钥匙串服务不可用"
        case errSecAuthFailed:
            return "身份验证失败"
        case errSecInteractionNotAllowed:
            return "设备当前未解锁，无法访问钥匙串"
        case errSecMissingEntitlement:
            return "缺少钥匙串访问权限"
        case errSecDuplicateItem:
            return "钥匙串中已存在相同条目"
        case errSecItemNotFound:
            return "钥匙串中未找到对应条目"
        case errSecDecode:
            return "钥匙串数据无法解码"
        default:
            return "钥匙串错误（错误码 \(status)）"
        }
    }
}

// MARK: - KeychainStore

/// 负责把每个账户的 Base32 密钥单独存入钥匙串。
/// 条目类型：`kSecClassGenericPassword`；service 固定为 `AppConfig.keychainService`；
/// account 为 token 的 UUID 字符串；可访问性固定为 `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`，
/// 不设置 access group / synchronizable，不参与备份与跨设备同步。
final class KeychainStore {
    private let service: String

    init(service: String = AppConfig.keychainService) {
        self.service = service
    }

    // MARK: - 写入

    /// 保存（或覆盖）指定账户的密钥。更新优先，不存在时新增。
    func saveSecret(_ secret: String, for id: UUID) throws {
        guard let data = secret.data(using: .utf8) else {
            throw KeychainError.invalidData
        }

        let query = baseQuery(for: id)
        let updateAttributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, updateAttributes as CFDictionary)
        switch updateStatus {
        case errSecSuccess:
            return

        case errSecItemNotFound:
            var addQuery = query
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly

            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            switch addStatus {
            case errSecSuccess:
                return
            case errSecDuplicateItem:
                // 极端并发/遗留条目：再尝试更新一次，仍失败才报错。
                let retryStatus = SecItemUpdate(query as CFDictionary, updateAttributes as CFDictionary)
                guard retryStatus == errSecSuccess else {
                    throw KeychainError.unexpectedStatus(retryStatus, operation: "保存密钥")
                }
            default:
                throw KeychainError.unexpectedStatus(addStatus, operation: "保存密钥")
            }

        default:
            throw KeychainError.unexpectedStatus(updateStatus, operation: "保存密钥")
        }
    }

    // MARK: - 读取

    /// 读取指定账户的密钥；不存在返回 nil，其他错误抛出。
    func readSecret(for id: UUID) throws -> String? {
        var query = baseQuery(for: id)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data,
                  let secret = String(data: data, encoding: .utf8) else {
                throw KeychainError.invalidData
            }
            return secret

        case errSecItemNotFound:
            return nil

        default:
            throw KeychainError.unexpectedStatus(status, operation: "读取密钥")
        }
    }

    // MARK: - 删除

    /// 删除指定账户的密钥；不存在视为成功，其他错误抛出。
    func deleteSecret(for id: UUID) throws {
        let status = SecItemDelete(baseQuery(for: id) as CFDictionary)
        switch status {
        case errSecSuccess, errSecItemNotFound:
            return
        default:
            throw KeychainError.unexpectedStatus(status, operation: "删除密钥")
        }
    }

    // MARK: - 查询构造

    /// 基础查询：generic password + service + account(UUID)。不包含可访问性等属性，避免查询不到历史条目。
    private func baseQuery(for id: UUID) -> [String: Any] {
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString
        ]
    }
}
