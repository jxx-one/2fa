# Jxx OTP — 开发接口契约（所有 Agent 必读）

> 产品名 **Jxx OTP**；工程 / Target / Scheme 名 **JxxOTP**；Bundle ID `com.jxx.jxxotp`；iOS 17.0+；纯 SwiftUI；无第三方依赖；完全离线。
> 本文件是并行开发的唯一接口契约。**只修改分配给你的文件**；发现契约问题先按契约实现，并在给 lead 的汇报中说明。
> 编译语言模式：Swift 5（Xcode 16 / Swift 5 模式，`SWIFT_VERSION = 5.0`，`SWIFT_STRICT_CONCURRENCY = minimal`）。不要使用 Swift 6 专属语法/严格并发标注。不要引入任何第三方库。

## 1. 目录与文件所有权

| 文件 | 负责人 |
|---|---|
| `JxxOTP/Core/AppConfig.swift`, `Base32.swift`, `TOTPGenerator.swift`, `OTPAuthURI.swift`, `Clipboard.swift` | lead |
| `JxxOTP/Models/OTPAlgorithm.swift`, `Token.swift`, `TokenDraft.swift` | lead |
| `JxxOTP/App/JxxOTPApp.swift` | lead |
| `JxxOTP/Core/QRCodeService.swift` | share-flow |
| `JxxOTP/Views/Share/*` | share-flow |
| `JxxOTP/Storage/KeychainStore.swift`, `TokenStore.swift` | storage-security |
| `JxxOTP/App/AppLockController.swift` | storage-security |
| `JxxOTP/Views/Components/PrivacyShield.swift` | storage-security |
| `JxxOTP/App/RootView.swift`, `JxxOTP/Views/TokenListView.swift`, `TokenCardView.swift`, `LockScreenView.swift`, `SettingsView.swift`, `JxxOTP/Views/Components/AppBackgroundView.swift`, `ToastView.swift` | main-ui |
| `JxxOTP/Views/Add/*` | add-flow |
| `JxxOTP/Resources/Assets.xcassets/**` | assets |
| `project.yml`, `.github/workflows/build-unsigned-ipa.yml`, `JxxOTP/Support/Info.plist`, `README.md`, `.gitignore` | lead |
| `docs/API_NOTES.md` | api-verify |
| `docs/QA_REVIEW.md` | qa |

**其他文件一律不要写。** 如需要新增辅助文件，先写入你的汇报并让 lead 决定；尽量在分配文件内完成。

## 2. 通用约定

- 所有界面文案以简体中文为主；产品名显示 `Jxx OTP`（带空格）。
- 使用 `@EnvironmentObject var tokenStore: TokenStore`、`@EnvironmentObject var appLock: AppLockController`。App 入口会注入这两个对象。
- 不打印 secret / 验证码 / URI（不要 `print`、`os_log` 它们）。不联网、不埋点、不用 UserDefaults 存 secret。
- 所有 Keychain、解析、二维码生成、相机、相册、分享均需错误处理；面向用户显示中文错误，不崩溃。
- 不使用 iOS 18+ / iOS 26 API；玻璃效果用 `.ultraThinMaterial` / `.thinMaterial`；当 `accessibilityReduceTransparency == true` 时卡片/锁屏/遮罩改用不透明 `Color(uiColor: .secondarySystemGroupedBackground)` / `.systemBackground`。
- 使用 `@Environment(\.dynamicTypeSize)`、`@ScaledMetric` 等支持动态字体；`dynamicTypeSize.isAccessibilitySize` 时卡片改为纵向布局。
- 不配置签名、证书、Provisioning Profile、entitlements；不使用付费账号能力。
- 不要添加推送、Widget、Watch、iCloud、App Groups、Associated Domains、HealthKit 等。
- 只使用 iOS 17 稳定 API。谨慎使用不确定的 API（例如 UIPasteboard localOnly），优先保证编译。
- 代码风格：4 空格缩进，`// MARK:` 分区；import 明确；类型显式；不要留下 TODO/占位实现。

## 3. 核心接口（lead 已实现，可直接使用）

### 3.1 AppConfig
```swift
enum AppConfig {
    static let productName = "Jxx OTP"
    static let projectName = "JxxOTP"
    static let keychainService: String   // 来源于 Bundle.main.bundleIdentifier，兜底 "com.jxx.jxxotp"
    static let appLockEnabledKey = "appLockEnabled"
    static let defaultIssuer = "未命名服务"
    static let metadataDirectoryName = "JxxOTP"
    static let metadataFileName = "tokens.json"
}
```

### 3.2 OTPAlgorithm
```swift
enum OTPAlgorithm: String, Codable, CaseIterable, Identifiable, Sendable {
    case sha1 = "SHA1"
    case sha256 = "SHA256"
    case sha512 = "SHA512"
    var id: String { rawValue }
    var displayName: String { rawValue }
}
```

### 3.3 Token / TokenMetadata
```swift
struct Token: Identifiable, Equatable, Sendable {
    let id: UUID
    var issuer: String
    var account: String
    var secret: String      // Base32；仅 Keychain 持久化，禁止写入 JSON/UserDefaults/日志
    var algorithm: OTPAlgorithm
    var digits: Int
    var period: Int
    let createdAt: Date
    var sortOrder: Int

    init(id: UUID = UUID(), issuer: String, account: String, secret: String,
         algorithm: OTPAlgorithm = .sha1, digits: Int = 6, period: Int = 30,
         createdAt: Date = Date(), sortOrder: Int = 0)
}

struct TokenMetadata: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    var issuer: String
    var account: String
    var algorithm: OTPAlgorithm
    var digits: Int
    var period: Int
    let createdAt: Date
    var sortOrder: Int

    init(token: Token)
    func makeToken(secret: String) -> Token
}
```
`TokenMetadata` 一定不能包含 secret 字段。

### 3.4 TokenDraft / 校验
```swift
struct TokenDraft: Equatable, Sendable {
    var issuer: String = ""
    var account: String = ""
    var secret: String = ""
    var algorithm: OTPAlgorithm = .sha1
    var digits: Int = 6
    var period: Int = 30

    init()
    init(token: Token)
}

struct ValidatedTokenInput: Equatable, Sendable {
    let issuer: String       // 已 trim；空时使用 AppConfig.defaultIssuer
    let account: String      // 已 trim，非空
    let secret: String       // 规范 Base32（无空格、无 padding、大写）
    let algorithm: OTPAlgorithm
    let digits: Int          // 6 或 8
    let period: Int          // > 0
}

enum TokenValidationError: LocalizedError, Equatable {
    case emptyAccount
    case emptySecret
    case invalidSecret(String)   // 内层为 Base32 错误描述，不含 secret 原文
    case invalidDigits
    case invalidPeriod
    var errorDescription: String? { get }
}

extension TokenDraft {
    /// 校验并规范化。throws TokenValidationError。period 使用 Int。
    func validated() throws -> ValidatedTokenInput
}
```
**表单实现提示**：周期推荐用 `@State private var periodText: String` 文本输入；保存时把 `Int(periodText.trimmed)` 写入 `draft.period`（解析失败时设为 0，让 `validated()` 抛出 `.invalidPeriod`）。数字键盘 `.keyboardType(.numberPad)`。

### 3.5 Base32
```swift
enum Base32Error: LocalizedError, Equatable {
    case empty
    case invalidCharacter(Character)
    case invalidLength
    case invalidPadding
    case invalidPaddingBits
    var errorDescription: String? { get }
}

enum Base32 {
    static func decode(_ string: String) throws -> Data
    static func encode(_ data: Data) -> String
    static func canonicalSecret(_ string: String) throws -> String
    static func isValid(_ string: String) -> Bool
}
```
- 忽略空白；大小写不敏感；仅 A–Z、2–7，允许末尾 `=` padding；空或非法 → throw。
- `canonicalSecret` 返回解码后重新编码的无 padding 大写字符串。

### 3.6 TOTPGenerator
```swift
struct TOTPSnapshot: Equatable, Sendable {
    let currentCode: String
    let nextCode: String
    let remainingSeconds: Int     // 1...period
    let period: Int
    let progress: Double          // 剩余比例 0...1
    let counter: UInt64
    let generatedAt: Date
}

enum TOTPError: LocalizedError, Equatable {
    case invalidSecret(String)
    case invalidDigits
    case invalidPeriod
    var errorDescription: String? { get }
}

enum TOTPGenerator {
    /// RFC 6238 / RFC 4226；SHA1/SHA256/SHA512；6/8 位；counterOffset 用于 ±1 容错。
    static func generate(secret: String, algorithm: OTPAlgorithm, digits: Int, period: Int,
                         date: Date = Date(), counterOffset: Int = 0) throws -> String

    /// 同时返回当前码、下一个码与倒计时信息，保证三者基于同一时间点/计数器。
    static func snapshot(secret: String, algorithm: OTPAlgorithm, digits: Int, period: Int,
                         date: Date = Date()) throws -> TOTPSnapshot

    /// 校验验证码，默认允许前后各 1 个时间步长（tolerance = 1）。
    static func verify(code: String, secret: String, algorithm: OTPAlgorithm, digits: Int,
                       period: Int, date: Date = Date(), tolerance: Int = 1) -> Bool
}
```
UI 每个卡片用 `TimelineView(.periodic(from: .now, by: 0.1))` 调 `TOTPGenerator.snapshot(...)`，用 `context.date`；trypt 失败显示错误占位（不要崩溃）。**不要自动复制下一个验证码**。

### 3.7 OTPAuthURI
```swift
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
    var errorDescription: String? { get }
}

struct ParsedOTPAuth: Equatable, Sendable {
    let issuer: String
    let account: String
    let secret: String          // 规范 Base32
    let algorithm: OTPAlgorithm
    let digits: Int
    let period: Int
    var draft: TokenDraft { get }
}

enum OTPAuthURI {
    /// 从 otpauth://totp/... 字符串解析。校验 scheme、type=totp、secret 合法 Base32、digits=6/8、period 正整数、algorithm=SHA1/SHA256/SHA512。
    /// issuer 缺失时回退 AppConfig.defaultIssuer；account 为空 → .missingAccount。
    static func parse(_ input: String) throws -> ParsedOTPAuth
    static func parse(url: URL) throws -> ParsedOTPAuth

    /// 生成 otpauth://totp/issuer:account?secret=...&issuer=...&algorithm=...&digits=...&period=...
    static func build(for token: Token) throws -> String
    static func build(issuer: String, account: String, secret: String,
                      algorithm: OTPAlgorithm, digits: Int, period: Int) throws -> String
}
```

### 3.8 Clipboard
```swift
enum Clipboard {
    /// 复制文本；当前实现为 UIPasteboard.general.string = value（保证 iOS 17 编译稳定）。
    static func copy(_ value: String)
}
```
复制后由调用方给触觉/Toast 反馈。

## 4. 存储与安全接口（storage-security 实现）

### 4.1 KeychainStore
```swift
enum KeychainError: LocalizedError {
    case unexpectedStatus(OSStatus, operation: String)
    case invalidData
    var errorDescription: String? { get }
}

final class KeychainStore {
    init(service: String = AppConfig.keychainService)
    func saveSecret(_ secret: String, for id: UUID) throws
    /// 不存在返回 nil；其他错误 throw。
    func readSecret(for id: UUID) throws -> String?
    /// 不存在视为成功；其他错误 throw。
    func deleteSecret(for id: UUID) throws
}
```
- `kSecClassGenericPassword`，`kSecAttrService = service`，`kSecAttrAccount = id.uuidString`，`kSecAttrAccessible = kSecAttrAccessibleWhenUnlockedThisDeviceOnly`。
- 不设置 access group / synchronizable；不存日志；错误描述不含 secret。
- 更新用 `SecItemUpdate`，不存在则 `SecItemAdd`；处理 `errSecDuplicateItem`。
- 读取结果 `kSecReturnData` Data → UTF-8 String；非法数据 throw `.invalidData`。

### 4.2 TokenStore
```swift
enum TokenSortOption: Equatable, Sendable {
    case issuer
    case createdAt
}

enum TokenStoreError: LocalizedError {
    case tokenNotFound
    case tokenAlreadyExists
    case keychain(Error)
    case persistence(String)
    var errorDescription: String? { get }
}

final class TokenStore: ObservableObject {
    @Published private(set) var tokens: [Token] = []
    /// 启动加载元数据/密钥时的非致命问题（中文，不含 secret/验证码）；无问题时 nil。
    @Published private(set) var loadWarning: String?

    init(keychain: KeychainStore = KeychainStore(), metadataURL: URL? = nil)

    func clearLoadWarning()

    /// 检查重复：issuer/account 去首尾空白后大小写不敏感比较；excluding 用于编辑时排除自己。
    func duplicateToken(issuer: String, account: String, excluding id: UUID? = nil) -> Token?

    /// 追加到末尾；sortOrder = 当前最大值 + 1；先写 Keychain，再写元数据；元数据失败回滚 Keychain。
    func add(_ token: Token) throws

    /// 按 id 更新 issuer/account/algorithm/digits/period；保留原 id、createdAt、sortOrder、secret（不改 Keychain）。
    func update(_ token: Token) throws

    /// 先删 Keychain，再写元数据；元数据失败时尝试恢复 Keychain 并抛出。
    func delete(id: UUID) throws

    /// 拖动排序：按 IndexSet/toOffset 重排并重写 sortOrder；失败回滚并抛出。
    func move(fromOffsets source: IndexSet, toOffset destination: Int) throws

    /// 排序并重写 sortOrder；.issuer 按发行方/账户本地化不区分大小写，.createdAt 按创建时间升序。
    func sort(by option: TokenSortOption) throws
}
```
- 元数据文件：`Application Support/JxxOTP/tokens.json`；目录与文件设置 `isExcludedFromBackup = true`；写入用 `.atomic` + `.completeFileProtection`；JSON 中绝不能出现 secret 字段。
- 加载：`tokens.json` 不存在视为空；损坏/读取失败 → `tokens = []` 且 `loadWarning` 中文提示，不崩溃；逐条从 Keychain 读 secret，缺失/失败的条目跳过并设置 warning；按 sortOrder、createdAt 排序。
- 所有方法在主线程调用。`add` 不负责重复检查（由表单在用户确认后调用）；`update` 也不拒绝重复（由表单校验并提示）。`duplicateToken` 供表单使用。
- 错误信息中不得包含 secret。可记录不含 secret 的调试信息，但不要 `print` 验证码/密钥。
- 提供合理的默认 `metadataURL`（Application Support/JxxOTP/tokens.json），便于测试注入。

### 4.3 AppLockController
```swift
import SwiftUI
import LocalAuthentication

final class AppLockController: ObservableObject {
    @Published private(set) var isEnabled: Bool
    @Published private(set) var isLocked: Bool
    @Published private(set) var isAuthenticating: Bool
    @Published private(set) var isObscured: Bool
    /// 认证失败/取消/不可用时的中文提示；成功时清空。
    @Published private(set) var authErrorMessage: String?

    init(defaults: UserDefaults = .standard)

    /// RootView 在 scenePhase 变化时调用：
    /// .active: isObscured=false；若已启用且仍锁定且未在认证 → 触发 authenticate()
    /// .inactive: isObscured=true（不锁定，避免相机/系统弹窗导致意外锁定）
    /// .background: isObscured=true；若已启用 → isLocked=true, authErrorMessage=nil
    func handleScenePhase(_ phase: ScenePhase)

    /// 启动/回到前台时调用；仅在 isEnabled && isLocked && !isAuthenticating 时触发认证。
    func authenticateIfNeeded()

    /// 触发 Face ID / Touch ID / 设备密码认证（.deviceOwnerAuthentication）。
    func authenticate()

    /// 设置页开关：关闭则立即解锁；开启则立即触发认证。持久化到 UserDefaults key AppConfig.appLockEnabledKey（默认 true）。
    func setEnabled(_ enabled: Bool)

    /// 若已启用则立即锁定（供“立即锁定”按钮/测试）。
    func lockNow()
}
```
- 默认启用应用锁（`appLockEnabledKey` 未设置时为 `true`）。
- 使用 `LAContext`、`.deviceOwnerAuthentication`；`localizedReason` 用中文，如 `"解锁 Jxx OTP 以查看你的验证码"`；`localizedCancelTitle = "取消"`。
- 若 `canEvaluatePolicy` 失败（例如设备未设置密码/没有生物识别）：**不能把用户永久锁在门外**。自动解锁（`isLocked = false`），设置中文 `authErrorMessage` 说明需在系统设置中设置设备密码/生物识别；`isAuthenticating = false`。SettingsView 应显示该提示。
- 回调可能不在主线程，所有 `@Published` 更新必须在主线程（`DispatchQueue.main.async` 或 `Task { @MainActor in ... }`）。
- 认证进行中进入后台：成功时若已不在前台，不要解锁（保持 `isLocked = true`），回到前台后再触发认证。
- 认证取消/失败：保持锁定，设置中文提示（如“已取消验证，请点击解锁重试。”/“验证失败，请重试。”）。
- 不使用 `@MainActor` 修饰整个类，避免 Swift 5 模式下初始化/回调并发告警；主线程更新自行保证。
- `LockScreenView` 读取 `isAuthenticating`、`authErrorMessage`、调用 `authenticate()`。

### 4.4 PrivacyShield
```swift
extension View {
    /// 当 appLock.isObscured 为 true 时，在最上层覆盖模糊遮罩（降低透明度时用不透明背景），
    /// 防止 App 切换器泄露验证码/二维码。根视图与所有 sheet 根视图都应使用。
    func privacyShield() -> some View
}
```
- 读 `@EnvironmentObject var appLock`、`@Environment(\.accessibilityReduceTransparency)`。
- 遮罩内容：`.ultraThinMaterial` 或 `.thinMaterial` 全屏 + 居中的锁图标（SF Symbol `lock.fill`）+ “Jxx OTP” 小字；降低透明度时使用 `Color(uiColor: .systemBackground)` 不透明背景。`.ignoresSafeArea()`、`.allowsHitTesting(true)`，避免后台切换时误操作；过渡简洁。
- 不得读取或显示任何 secret / 验证码。

## 5. RootView / TokenListView / 组件约定（main-ui 实现）

### 5.1 App 注入（lead 写）
```swift
@main struct JxxOTPApp: App {
    @StateObject private var tokenStore = TokenStore()
    @StateObject private var appLock = AppLockController()
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(tokenStore)
                .environmentObject(appLock)
        }
    }
}
```
`RootView` 需要接收 `@EnvironmentObject` 并处理 scenePhase、onOpenURL、启动认证。

### 5.2 RootView 行为
```swift
struct RootView: View {
    @EnvironmentObject private var appLock: AppLockController
    @Environment(\.scenePhase) private var scenePhase
    @State private var incomingURL: URL?
    var body: some View {
        ZStack {
            if appLock.isEnabled && appLock.isLocked {
                LockScreenView()
            } else {
                TokenListView(incomingURL: $incomingURL)
            }
        }
        .privacyShield()
        .onOpenURL { incomingURL = $0 }
        .onChange(of: scenePhase) { _, newPhase in appLock.handleScenePhase(newPhase) }
        .task { appLock.authenticateIfNeeded() }
    }
}
```
- 可自行添加适当过渡动画（如 `.opacity`）；锁定状态切换不能泄露内容。
- 注意：进入后台的瞬间先由 `handleScenePhase(.inactive)` 设 `isObscured=true`，再过 `privacyShield` 遮罩，随后 `.background` 锁定。根视图遮罩 + 各 sheet 的 `.privacyShield()` 双重保护。
- 若 TokenStore 有 `loadWarning`，TokenListView 用 alert 或 banner 显示一次（提供“知道了”清除）。

### 5.3 TokenListView 要求
- `@State private var incomingURL: URL?` 的 Binding 传入；在 `.task` / `.onChange(of: incomingURL)` 处理深链：
  - `otpauth://...` → 打开添加流程的链接导入，并预填该 URI；
  - `jxxotp://import?uri=<percent-encoded otpauth://...>` → 取出 `uri` 参数后同上；
  - 其他 scheme / 无 uri → 忽略或给出短提示；不崩溃。
  - 处理后把 binding 置 nil。
- 主界面即账户列表：`NavigationStack` + `.searchable(text: $searchText, prompt: "搜索发行方或账户")`（过滤 issuer/account，大小写不敏感；不搜索 secret）。
- 工具栏：
  - 左侧：设置按钮（`gearshape`）打开 `SettingsView`。
  - 右侧：添加按钮（`plus`，可使用 `Menu`，直接提供“扫码添加 / 粘贴链接导入 / 手动输入”三个入口）+ 排序按钮（`arrow.up.arrow.down`，tokens 非空且非搜索时显示）；进入编辑排序时显示“完成”。按钮不要堆太多。
  - 空状态时提供醒目的“扫码添加 / 粘贴链接 / 手动输入”按钮（例如玻璃卡片/`ContentUnavailableView` 自定义），且工具栏添加仍可用。
- 列表：使用 `List` + `.listStyle(.plain)` + `.scrollContentBackground(.hidden)` + 自定义 `AppBackgroundView`；每行 `TokenCardView`，`listRowInsets` 适当、`listRowBackground(Color.clear)`、`listRowSeparator(.hidden)`；使用 `ForEach(filteredTokens)` + `.onMove` 实现拖动排序（编辑模式）。
  - 排序按钮：Menu 包含“手动排序（拖动）”“按发行方排序”“按添加时间排序”；或采用等价清晰方案。拖动排序时搜索应禁用/退出编辑模式，避免过滤后索引错位。
  - 搜索无结果：`ContentUnavailableView.search(text: searchText)` 或自定义提示。
  - `.refreshable` 不需要（自动刷新倒计时）。
- 卡片操作：
  - 点击当前验证码或复制按钮 → `Clipboard.copy(currentCode)`（仅当前码）+ 触觉反馈 + 底部 Toast（如“已复制验证码”，约 1.6 秒自动消失）。**不得复制下一个码**。
  - 卡片菜单（ellipsis）：编辑、分享、删除。删除必须二次确认（alert，说明密钥会从 Keychain 移除），确认后 `try tokenStore.delete(id:)`，失败用 alert/toast 报错。删除失败不崩溃。
  - 分享入口打开 `ShareTokenView`（在 `TokenListView` 内管理 `.sheet` 或由根管理）。分享前安全警告由 `ShareTokenView` 实现。
  - 编辑打开 `AddTokenFlowView` 的编辑模式（或等价编辑表单）；保存调用 `tokenStore.update`；重复（issuer+account 与其它条目相同）必须提示并且不允许保存（或明确二次确认，推荐不允许并提示）。编辑时 secret 不可见、不可改。
- 所有 `.sheet` 根内容都应 `.privacyShield()`（包括添加、分享、设置）。sheet 使用 `.presentationDetents` 可按需；添加/分享建议大尺寸。
- Toast：底部胶囊材质/不透明降级；`@State` + Task 定时取消；不阻塞交互。
- 空状态/加载警告/删除确认/错误提示均需实现。

### 5.4 TokenCardView 要求
输入：
```swift
struct TokenCardView: View {
    let token: Token
    let onCopy: (String) -> Void       // 传原始未分组当前码
    let onEdit: () -> Void
    let onShare: () -> Void
    let onDelete: () -> Void
}
```
- 卡片：圆角 24 continuous、`.ultraThinMaterial`（降低透明度时用不透明 `secondarySystemGroupedBackground`）、细描边、轻阴影。内容边距约 16–18。
- 顶部：发行方（标题，最多 2 行）、账户名（secondary，小号）、右侧 ellipsis 菜单（编辑/分享/删除，删除 role destructive）；左侧可加小头像/首字母圆形徽标（可选，保持简约）。
- 主体（`TimelineView(.periodic(from: .now, by: 0.1))`）：
  - 当前码：大号等宽字体（`@ScaledMetric(relativeTo: .largeTitle)`，基础约 36–38pt），6 位显示 `123 456`，8 位显示 `1234 5678`；当前码 + 小复制图标组成按钮（`.buttonStyle(.plain)`），`.privacySensitive()`。
  - 下一个码：小号等宽字体（基础约 15–16pt），明确标注“下一个”，不能作为复制按钮；`.privacySensitive()`。
  - 倒计时环：圆环进度（remaining/period），中心显示剩余秒数；旋转 -90°；剩余 ≤5 秒时可换强调色/警示色。与当前/下一个码使用同一个 `TOTPSnapshot`，保证同步；到 0 自动切新码。
  - 动态字体：`@Environment(\.dynamicTypeSize)`；accessibility 尺寸时纵向布局（码在上，下一码+倒计时环在下），避免挤压；`lineLimit(1)` + `minimumScaleFactor` 防止 8 位码换行。
  - 生成失败：显示“无法生成验证码”及小号错误说明，不崩溃。
  - 卡片 `.privacySensitive()`。
- 访问性：按钮有明确 `accessibilityLabel`（如“复制当前验证码”），倒计时环 `accessibilityLabel("剩余 \(remaining) 秒")`。

### 5.5 LockScreenView / SettingsView / AppBackgroundView / ToastView
- `LockScreenView`：极简玻璃风；锁图标（`lock.fill`/`faceid`）、`Jxx OTP` 标题、“应用已锁定”、说明“使用 Face ID / Touch ID 或设备密码解锁”、主按钮“解锁”（触发 `appLock.authenticate()`；`isAuthenticating` 时显示 ProgressView 并禁用）；显示 `authErrorMessage`；`.privacyShield()` 由 Root 提供，无需重复。不显示账户信息/验证码。支持深色/浅色、降低透明度、动态字体。
- `SettingsView`：极简，不要复杂分组。至少包含：应用锁开关（绑定 `appLock.setEnabled`；开启时触发认证；当 `authErrorMessage != nil` 且未锁定时显示说明）、安全说明（secret 存 Keychain、离线、无云同步；进入后台模糊遮罩）、版本号（`Bundle.main` 的 CFBundleShortVersionString）。可加“立即锁定”按钮（`appLock.lockNow()`，仅启用时）。不要出现导出/导入/备份/主题等多余设置。sheet 根 `.privacyShield()`。
- `AppBackgroundView`：浅/深色都好看的极简背景（`systemGroupedBackground` 基底 + 低饱和蓝/青/靛渐变或模糊光斑）；降低透明度时退化为纯色不透明背景。
- `ToastView`：胶囊材质/不透明降级，SF Symbol `checkmark.circle.fill`，文字，轻阴影；`ToastMessage` 可放同文件或单独 `Toast.swift`（优先同文件，避免跨文件契约）。注意 main-ui 所有权只包含列出的文件；`ToastView.swift` 可同时放 `ToastMessage` 模型。

## 6. Add 流程（add-flow 实现）

文件：`AddTokenFlowView.swift`、`TokenFormView.swift`、`LinkImportView.swift`、`ScannerScreen.swift`、`QRScannerController.swift`、`PhotoQRCodePicker.swift`（可选但推荐实现）。

入口 API（供 main-ui 调用，请严格保持）：
```swift
enum AddEntryMode: Equatable {
    case scanner
    case link(prefill: String?)
    case manual
}

struct AddTokenFlowView: View {
    @EnvironmentObject private var tokenStore: TokenStore
    @Environment(\.dismiss) private var dismiss
    let mode: AddEntryMode
    /// 编辑模式：传 token 时 secret 只读、表单预填；保存走 tokenStore.update。
    let editingToken: Token?
    init(mode: AddEntryMode = .manual, editingToken: Token? = nil)
    var body: some View { ... }
}
```
- 模式流转建议：`@State private var stage`（scanner / link / form）；`@State private var draft: TokenDraft`；`@State private var originalToken: Token?`。
  - `.scanner`：打开相机扫描界面（`ScannerScreen`）；识别到二维码字符串 → `OTPAuthURI.parse`；成功 → 进入 `TokenFormView` 预填并可确认保存；解析失败 → 停留扫描并显示明确中文错误（可“重新扫描”/“手动输入”）。相机权限拒绝/受限/无相机 → 引导页 + “前往系统设置”按钮（`UIApplication.openSettingsURLString`）+ “改为手动输入/粘贴链接”。不要崩溃。
  - `.link(prefill:)`：显示粘贴链接界面；若 prefill 非空，进入时自动尝试解析，成功进入表单，失败则在链接页显示错误并保留文本便于修改；不因出错崩溃。解析失败提示具体原因（scheme/type/secret/digits/period/algorithm）。支持粘贴按钮读取剪贴板。提供“改为手动输入”。
  - `.manual`：直接显示空表单。
  - 编辑模式：直接显示表单，预填 `TokenDraft(token: editingToken)`；隐藏/锁定 secret（显示“密钥已安全存储在 Keychain，不可在此修改”），保存调用 `tokenStore.update`。
  - 扫码/相册识别到合法 otpauth 后，进入表单而不是静默直接保存；表单显示可编辑字段并让用户点“添加账户”。
- 表单字段：发行方、账户名、Base32 密钥（添加模式用 `SecureField` + 显示/隐藏切换，或等效安全输入；编辑模式不显示）、算法 Picker（SHA1/SHA256/SHA512）、位数 Picker（6/8）、周期（数字键盘文本输入，默认 30）。表单顶部可显示“已识别二维码/链接”提示。使用 `Form` 或自绘极简列表；浅/深色、动态字体良好；`.privacyShield()` 用于整个 `AddTokenFlowView` 根视图。
- 保存：
  1. `try draft.validated()` → 校验错误显示中文错误横幅/alert，不崩溃。
  2. 重复检测：`tokenStore.duplicateToken(issuer:account:excluding: editingToken?.id)`。
     - 添加模式：若重复 → alert“账户已存在”，说明“已存在相同发行方和账户名的账户。”提供“仍然添加”与“取消”；选“仍然添加”则继续保存（TokenStore 允许重复）。 
     - 编辑模式：若重复 → 显示错误并阻止保存（“已存在相同发行方和账户名的账户，请修改名称。”）。
  3. 构造 `Token`：添加时 `id = UUID()`、`createdAt = Date()`、`sortOrder = 0`，`secret` 用 `validated.secret`；编辑时保留原 `id`、`createdAt`、`secret`、`sortOrder`，更新其余字段；`try tokenStore.add` / `try tokenStore.update`。成功：触觉反馈 + `dismiss()`；失败：显示错误 alert（`error.localizedDescription`）。
  4. 防重复提交（`isSaving`）；失败时表单内容保留。
- 扫码（重要）：
  - 使用 AVFoundation；`AVCaptureDevice.authorizationStatus(for: .video)` / `requestAccess`；`notDetermined` 时请求；`denied/restricted` 显示引导；无相机设备（模拟器）显示“当前设备没有可用相机，请改用粘贴链接或手动输入”。
  - `AVCaptureSession` 配置/startRunning 在专用后台队列；UI 更新主线程；`AVCaptureMetadataOutput` delegate 回调主队列或自建队列后切主线程；只处理 `.qr`；识别一次后停止 session 并回调（防重复）；在视图消失/representable dismantle 时 `stopRunning`。预览层 `AVCaptureVideoPreviewLayer` 布局正确（`resizeAspectFill`）。添加扫描取景框和“将二维码放入框内”的简洁中文提示；可加手电筒？不需要（保持简单）。
  - 相机页面不显示敏感账户信息；根视图 `.privacyShield()`。
  - 相册识别（可选但推荐）：`PhotosPicker` 选择单张图片；用 `CIDetector` 识别 QR；错误/未识别给中文提示。不需要相册权限描述（PHPicker）。
- `TokenFormView` 供 `AddTokenFlowView` 复用；可自行定义子视图参数，但外部只需 `AddTokenFlowView` 的公共初始化器。
- 注意：`PhotosPicker` / `PhotosUI` 导入；`UIImage` 解码在后台或主线程均可，避免阻塞太久；大图压缩/缩放可选。
- 所有相机/相册/解析错误均有中文提示；不得打印 secret。

## 7. Share 流程（share-flow 实现）

文件：`JxxOTP/Views/Share/ShareTokenView.swift`、`ActivityView.swift`、`JxxOTP/Core/QRCodeService.swift`。

```swift
enum QRCodeError: LocalizedError {
    case generationFailed
    var errorDescription: String? { get }
}

enum QRCodeService {
    /// 用 CIQRCodeGenerator 生成黑码白底、带静区、放大后的 UIImage（保证可扫描）；失败 throw。
    static func generate(from string: String) throws -> UIImage
}

struct ShareTokenView: View {
    let token: Token
    @Environment(\.dismiss) private var dismiss
    init(token: Token)
    var body: some View { ... }
}
```
- **强制安全警告**：sheet 打开时先显示警告页（未确认前**绝不生成/显示二维码，也不显示/复制 URI**？至少不显示敏感内容；建议连 URI 都隐藏）。警告文案必须明确：“二维码和 otpauth:// 链接中包含账户密钥（secret），任何获得它的人都可以生成验证码。请仅分享给你信任的人或可信的验证器。”按钮：“取消”（dismiss）与“我已知晓，继续分享”（`hasConfirmed = true`）。确认后才生成并展示分享内容。可加 `exclamationmark.triangle.fill` 图标。
- 确认后：
  - 通过 `OTPAuthURI.build(for: token)` 生成 URI；失败显示可读错误（不崩溃）。
  - 用 `QRCodeService.generate(from: uri)` 生成二维码；失败显示错误 + 仍允许复制/分享 URI（若 URI 生成成功）。
  - 二维码展示：白色圆角卡片 + `Image(uiImage:)` `.interpolation(.none)` `.resizable().scaledToFit()`；附带发行方/账户名；`.privacySensitive()`；保证浅/深色下可扫描（白底黑码）。
  - 按钮：复制 otpauth:// URI（调用 `Clipboard.copy`，Toast/短暂内联反馈，如“已复制链接”）；分享二维码图片；分享 URI。分享用 `ActivityView`（`UIActivityViewController`）以 `.sheet(item:)` 弹出。
  - 额外提示：分享二维码/链接含 secret，请勿公开。
  - 选项：长按保存图片？不需要。
  - `.privacyShield()`：sheet 根视图必须覆盖；在警告页与内容页都生效。
- `ActivityView`：`UIViewControllerRepresentable` 包装 `UIActivityViewController(activityItems: [Any], applicationActivities: nil)`；iPad 上需配置 `popoverPresentationController` 的 sourceView/sourceRect，避免崩溃（即使 iPhone 为主也要处理）。
- 不从 `TokenStore` 读取/显示 secret 之外的额外数据；不把 URI/二维码写入磁盘或日志。
- 注意：这个 sheet 显示二维码时截图/后台切换可能泄露；依赖 `privacyShield` + `.privacySensitive()`。

## 8. 设计规范（所有 UI）

- 风格：极简、通透、克制、原生 iOS 17 玻璃材质；圆角 22–26；间距 12–18；不使用花哨彩色堆叠；SF Symbols 统一。
- 色板：主色自定义 AccentColor（亮 `#3F6BFF` / 深 `#6E9BFF`）；背景 `systemGroupedBackground`；卡片材质 `.ultraThinMaterial`；辅助文字 `.secondary`；错误 `.red`；成功 `.green`。
- 浅色/深色模式都需可读；不要硬编码白色/黑色文本，用语义色；二维码图片区域固定白底。
- 动态字体：标题/代码/说明使用相对字体或 `@ScaledMetric`；不要用固定 frame 截断文字；按钮最小点击区域 44pt。
- 降低透明度：卡片不透明、遮罩不透明、背景纯色；保证对比度。
- 动效：轻微、克制；倒计时环可不做动画或用短线性动画；避免整个列表每 0.1s 触发布局大幅变化。
- 无障碍标签：复制、菜单、编辑、分享、删除、锁定、倒计时、添加等按钮都要有清晰标签。
- 中文标点与措辞统一；空状态文案友好（如“还没有账户”“添加第一个账户，开始离线生成验证码”）。

## 9. 深链与 URL Scheme

- Info.plist 注册 `otpauth` 与 `jxxotp` 两个 scheme（`CFBundleURLTypes`）。
- `otpauth://totp/...` 直接由 Root 捕获后进入添加流程链接导入（预填）；不静默保存，进入确认表单。
- `jxxotp://import?uri=<encoded otpauth://...>` 由 TokenListView 解析 `uri` 查询项后同样处理。
- 其他 URL 忽略；无效 otpauth 链接在导入页显示明确错误，不崩溃。

## 10. 交付与验证

- 所有代码必须可被 `xcodebuild`（Xcode 16 / iOS 17 deployment target，无签名）编译；不要引用不存在的类型、属性或方法。若对某 API 不确定，选保守写法并在汇报中标出。
- 完成后向 lead 汇报：文件清单、实现要点、任何与契约不同的地方、风险/未验证项。不要修改不属于你的文件。
- 本地无 Swift 编译器，请通过细致自审 + `api-verify` 的 docs/API_NOTES.md（如已生成）降低风险。

## 11. 已知边界（不要越界实现）

- 不做截图拦截（可选未做）、不做推送/Widget/Watch/iCloud/备份导出/主题切换/分组/多选/生物识别单独设置。
- 不做 HOTP；不实现验证码校验 UI（`TOTPGenerator.verify` 仅作为算法能力）。
- 不实现自动复制下一个码；不实现剪贴板监听；不自动读取剪贴板（除用户主动点击“粘贴”）。
- 不请求通讯录/照片库完整权限；相册仅 PHPicker 单图选择（如实现）。
