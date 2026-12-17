import Foundation

/// 全局只读配置。修改 Bundle ID 时：
/// 1. 修改 `project.yml` 中的 `PRODUCT_BUNDLE_IDENTIFIER`；
/// 2. Keychain service 会自动跟随 Bundle ID（兜底值如下）。
enum AppConfig {
    static let productName = "Jxx OTP"
    static let projectName = "JxxOTP"
    static let defaultIssuer = "未命名服务"
    static let appLockEnabledKey = "appLockEnabled"
    static let metadataDirectoryName = "JxxOTP"
    static let metadataFileName = "tokens.json"

    /// 正式 App 中等于 `com.jxx.jxxotp`。Keychain service 与 Bundle ID 保持一致。
    static let keychainService: String = Bundle.main.bundleIdentifier ?? "com.jxx.jxxotp"
}
