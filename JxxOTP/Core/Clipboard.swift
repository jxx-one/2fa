import UIKit

/// 剪贴板封装。仅由用户主动点击复制时调用。
///
/// 使用 `setItems` + `localOnly` + 过期时间：
/// - 不通过 Universal Clipboard / 接力同步到其他设备；
/// - 约 5 分钟后自动从剪贴板失效，减少验证码或含密钥的 otpauth 链接长期滞留。
enum Clipboard {
    private static let lifetime: TimeInterval = 300

    static func copy(_ value: String) {
        UIPasteboard.general.setItems(
            [["public.utf8-plain-text": value]],
            options: [
                .localOnly: true,
                .expirationDate: Date().addingTimeInterval(lifetime)
            ]
        )
    }
}
