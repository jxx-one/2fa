# Jxx OTP

> 离线 TOTP 身份验证器 · SwiftUI · iOS 17+ · 无第三方依赖

Jxx OTP 是一款完全离线运行的一次性验证码（TOTP）应用：账户密钥只保存在本机 Keychain，验证码在本机计算，不联网、不埋点、不云同步。界面使用 SwiftUI 与 iOS 17 原生玻璃材质构建，支持扫码 / 相册 / 粘贴链接 / 手动添加账户，分享前强制安全警告，并提供 Face ID / Touch ID / 设备密码应用锁与后台模糊遮罩。

本仓库同时提供一条 **Windows 10 → GitHub Actions → 未签名 IPA → 自签安装** 的完整路径：不需要 Mac，也不需要在本机安装 Xcode，即可得到可安装到 iPhone / iPad 的 `JxxOTP-unsigned.ipa`。

## 命名约定

| 项目 | 取值 |
| --- | --- |
| 产品名（界面与文档） | Jxx OTP |
| 工程 / Target / Scheme | JxxOTP |
| App 显示名（主屏幕） | Jxx OTP |
| Bundle ID | `com.jxx.jxxotp` |
| 最低系统版本 | iOS 17.0（iPhone 与 iPad） |
| 构建产物 | `JxxOTP-unsigned.ipa` |
| 版本 | `1.0.0`（build `1`，见 `project.yml`） |
| 语言模式 | Swift 5，无第三方依赖 |

## 特性亮点

- **完全离线**：不包含网络请求、统计埋点、云同步或第三方 SDK；验证码只在本机生成。
- **原生体验**：纯 SwiftUI，使用 `.ultraThinMaterial` / `.thinMaterial` 玻璃材质，适配浅色 / 深色模式、动态字体和“降低透明度”。
- **标准兼容**：RFC 6238 / RFC 4226 TOTP，Base32 密钥，HMAC-SHA1 / SHA256 / SHA512，6 位或 8 位验证码，默认 30 秒周期。
- **密钥隔离**：每个账户的 secret 单独存入 Keychain（`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`），元数据 JSON 中不包含 secret。
- **隐私保护**：应用锁、后台模糊遮罩、卡片 / 二维码 `.privacySensitive()`，降低透明度时自动退化为不透明背景。
- **可重复生成构建**：`project.yml` 由 XcodeGen 生成 Xcode 工程；GitHub Actions 在 macOS 上无签名构建并产出 IPA，源码仓库不包含 `JxxOTP.xcodeproj`。

## 功能清单

### 验证码生成

- 支持 RFC 6238 / RFC 4226 TOTP，密钥采用 Base32（RFC 4648），算法支持 SHA1、SHA256、SHA512。
- 验证码位数支持 6 位与 8 位；周期默认 30 秒，可在添加时自定义（正整数秒）。
- 每张账户卡片同时显示**当前验证码、下一个验证码、倒计时环与剩余秒数**，三者基于同一时间点计算，到 0 自动切换。
- 6 位验证码按 `123 456` 分组显示，8 位按 `1234 5678` 分组显示；点击当前验证码或复制图标复制**当前码**（复制的是未分组的原始数字），不会自动复制下一个码。
- `TOTPGenerator.verify` 提供验证码校验能力：默认允许前后各 1 个时间步长（默认周期 30 秒时约 ±30 秒）的容错，并使用常量时间比较。该能力仅作为算法接口提供，应用界面不包含“校验验证码”的入口（本应用只生成验证码）。

### 添加账户

- **扫码添加**：使用 AVFoundation 扫描 `otpauth://` 二维码；相机权限被拒绝、受限或设备无相机（如模拟器）时显示中文引导，并可直接改用相册、粘贴链接或手动输入。
- **相册识别**：通过系统 `PhotosPicker` 选择单张图片，用 `CIDetector` 识别二维码，读取相册不需要申请权限；仅当你在分享二维码图片时选择“存储图像”，系统才会按需请求“添加到相册”权限。
- **粘贴链接**：在链接导入页粘贴或手动输入 `otpauth://` 链接，解析成功后进入确认表单。
- **手动输入**：填写发行方、账户名、Base32 密钥、算法、位数、周期。
- 扫码、相册或链接识别成功后**先进入确认表单**，由用户核对后保存，不静默保存。
- `otpauth://` 解析执行严格校验：仅接受 `otpauth://totp/...`，校验 secret 为合法 Base32、位数 6/8、周期为正整数、算法属于 SHA1/SHA256/SHA512；错误均给出具体中文原因，不崩溃。
- 编辑账户时密钥只读且不显示（提示“密钥已安全存储在 Keychain，不可在此修改”），仅可修改发行方、账户名、算法、位数、周期。

### 列表与账户管理

- 主界面即账户卡片列表；支持按发行方或账户名搜索（不区分大小写，不搜索 secret）。
- 卡片菜单提供**编辑 / 分享 / 删除**；删除需二次确认，并明确提示密钥会从 Keychain 移除且无法恢复。
- 排序菜单提供三种方式：**手动拖动排序**、**按发行方排序**、**按添加时间排序**；拖动排序写入持久化顺序，搜索时禁用拖动以避免索引错位。
- **重复提示**：发行方 + 账户名（去掉首尾空白、大小写不敏感）与已有账户相同时会提示。添加模式下可确认“仍然添加”；编辑模式下直接阻止保存并提示修改名称。
- 空状态提供“扫码添加 / 粘贴链接 / 手动输入”入口；元数据损坏或个别密钥缺失时以中文提示跳过，不崩溃。

### 分享与导入

- **分享前强制安全警告**：打开分享面板先显示警告页，明确说明二维码与 `otpauth://` 链接包含账户密钥；在用户确认“我已知晓，继续分享”之前，不生成、不显示、不复制任何二维码或 URI。
- 确认后生成 `otpauth://` 链接与二维码（白底黑码、带静区、整数倍放大，保证可扫描），并显示发行方 / 账户名。
- 支持**复制 URI**、**分享二维码图片**、**分享 URI**（系统分享面板 `UIActivityViewController`，iPad 上已配置 popover 锚点）。
- 二维码或链接生成失败时给出中文错误与重试；二维码失败时仍可复制 / 分享链接。
- **URL Scheme**：注册 `otpauth` 与 `jxxotp` 两个 scheme。`otpauth://totp/...` 直接进入链接导入；`jxxotp://import?uri=<percent-encoded otpauth://...>` 会取出 `uri` 参数后进入导入。两者都只预填并进入确认表单，不静默保存；无效链接给出中文提示。

### 安全与隐私

- **应用锁（默认开启）**：使用 Face ID / Touch ID / 设备密码（`.deviceOwnerAuthentication`）解锁；启动、从后台返回时校验；设置页可关闭、开启或“立即锁定”。
- **后台模糊遮罩**：应用进入非活跃 / 后台状态时立即覆盖全屏遮罩（材质 + 半透明底色；降低透明度时改为不透明背景），阻止触摸；根视图与所有 sheet（添加、分享、设置、系统分享）均使用同一遮罩。
- **隐私敏感标记**：验证码、二维码、分享链接等区域标记 `.privacySensitive()`，与系统隐私保护配合。
- **降低透明度**：卡片、锁屏、遮罩、背景在“降低透明度”开启时改为不透明材质 / 纯色。
- **动态字体**：使用语义字体、`@ScaledMetric` 与自适应布局；无障碍大字号下卡片与操作按钮改为纵向排布。
- 不联网、不埋点、不云同步；不打印 secret、验证码或 URI。

## 项目结构

以下为仓库当前文件树（不含构建产物与生成文件；`JxxOTP.xcodeproj` 由 XcodeGen 生成，已被 `.gitignore` 忽略）：

```text
D:\JxxOTP
├── .github/
│   └── workflows/
│       └── build-unsigned-ipa.yml      # GitHub Actions：无签名构建并上传 IPA
├── docs/
│   ├── CONTRACT.md                     # 并行开发的接口契约（实现约定）
│   ├── API_NOTES.md                    # 关键 iOS API 与构建配置的核对笔记
│   ├── QA_COMPILE.md                   # 独立静态编译审查报告（未实际编译，需 CI 复核）
│   └── QA_REVIEW.md                    # 独立验收 / 安全审计报告（含待真机验证项）
├── JxxOTP/
│   ├── App/
│   │   ├── JxxOTPApp.swift             # @main 入口，注入 TokenStore 与 AppLockController
│   │   ├── RootView.swift              # 根视图：锁定页/列表切换、scenePhase、深链、隐私遮罩
│   │   └── AppLockController.swift     # 应用锁状态机（认证、前后台、失败与降级处理）
│   ├── Core/
│   │   ├── AppConfig.swift             # 产品名、Keychain service、元数据目录与文件名
│   │   ├── Base32.swift                # RFC 4648 Base32 编解码与规范化
│   │   ├── TOTPGenerator.swift         # TOTP 生成、快照与 ±1 步长校验
│   │   ├── OTPAuthURI.swift            # otpauth:// 解析与生成（严格校验）
│   │   ├── QRCodeService.swift         # 用 CIQRCodeGenerator 生成可扫描二维码
│   │   └── Clipboard.swift             # 剪贴板封装（仅用户点击复制时调用）
│   ├── Models/
│   │   ├── OTPAlgorithm.swift          # SHA1 / SHA256 / SHA512 枚举
│   │   ├── Token.swift                 # Token 与不含 secret 的 TokenMetadata
│   │   └── TokenDraft.swift            # 表单草稿、校验与规范化
│   ├── Storage/
│   │   ├── KeychainStore.swift         # Keychain 中按账户 UUID 存取 secret
│   │   └── TokenStore.swift            # 账户增删改查、排序、元数据 JSON、失败回滚
│   ├── Support/
│   │   └── Info.plist                  # 显示名、权限说明、URL Scheme 等
│   ├── Resources/
│   │   └── Assets.xcassets/            # AppIcon（iPhone / iPad 各尺寸）与 AccentColor
│   └── Views/
│       ├── TokenListView.swift         # 主列表：搜索、排序、添加/编辑/分享/删除、深链路由
│       ├── TokenCardView.swift         # 账户卡片：当前码、下一个码、倒计时环、菜单
│       ├── LockScreenView.swift        # 锁定页：解锁按钮与错误提示，不显示任何账户信息
│       ├── SettingsView.swift          # 设置：应用锁、安全说明、版本号
│       ├── Add/
│       │   ├── AddTokenFlowView.swift  # 添加/编辑流程容器（扫码 → 链接 → 表单）
│       │   ├── ScannerScreen.swift     # 扫码页、相机授权状态与相册/手动/链接入口
│       │   ├── QRScannerController.swift # AVFoundation 扫码控制器
│       │   ├── PhotoQRCodePicker.swift # PhotosPicker 选图 + CIDetector 识别
│       │   ├── LinkImportView.swift    # 粘贴链接导入与解析错误提示
│       │   └── TokenFormView.swift     # 确认/编辑表单、重复检查、保存与错误提示
│       ├── Share/
│       │   ├── ShareTokenView.swift    # 分享前安全警告页 + 二维码 / URI 分享
│       │   └── ActivityView.swift      # UIActivityViewController 的 SwiftUI 封装
│       └── Components/
│           ├── PrivacyShield.swift     # 后台模糊 / 不透明遮罩
│           ├── AppBackgroundView.swift # 浅色 / 深色背景
│           └── ToastView.swift         # 底部 Toast 提示
├── scripts/
│   └── generate_icon.py                # 可选：用 Pillow 重新生成 App 图标资源
├── .gitignore                          # 忽略生成的 Xcode 工程、DerivedData、IPA 等
├── project.yml                         # XcodeGen 工程定义（工程 / Target / Scheme / Bundle ID）
└── README.md
```

各层职责简述：

- **App**：应用入口、根视图与全局状态注入；应用锁状态机负责认证流程与前后台切换。
- **Core**：与界面无关的纯逻辑——Base32、TOTP、`otpauth://` 解析/生成、二维码、剪贴板与全局配置。
- **Models**：`Token` 是内存中的完整账户（含 secret）；`TokenMetadata` 是唯一可落盘的结构，**不包含 secret 字段**。
- **Storage**：`KeychainStore` 管密钥，`TokenStore` 协调“Keychain + 元数据 JSON”的一致性、排序与失败回滚。
- **Views**：SwiftUI 界面；`Add/` 负责添加入口，`Share/` 负责安全分享，`Components/` 为通用组件。
- **Support / Resources / scripts**：`Info.plist`、图标与强调色资源、图标生成脚本。
- **工程与 CI**：`project.yml` 生成 Xcode 工程；`.github/workflows/build-unsigned-ipa.yml` 在 macOS runner 上构建未签名 IPA。

## 关键设计

### TOTP 算法

- 时间步计数：`counter = floor(Unix 时间戳 / period)`，按 8 字节大端序编码。
- 使用 CryptoKit 的 `HMAC<Insecure.SHA1>` / `HMAC<SHA256>` / `HMAC<SHA512>` 计算摘要，再按 RFC 4226 做动态截断：取末字节低 4 位为偏移，取 4 字节并去掉最高位，对 `10^digits` 取模，左侧补零到 6 位或 8 位。
- `TOTPGenerator.snapshot` 用**同一个时间点**同时算出当前码、下一个码、剩余秒数、进度比例与计数器，避免卡片上的“当前码 / 下一个码 / 倒计时”不同步；卡片通过 `TimelineView(.periodic(from: .now, by: 0.1))` 定时刷新。
- `TOTPGenerator.verify` 默认 `tolerance = 1`：在 `-1...1` 三个计数器上计算并做常量时间比较；位数、字符不合法直接返回 false。
- Base32 解码忽略空白、大小写不敏感，允许末尾合法 `=` 填充；`canonicalSecret` 会重新编码为无填充、大写、无空格的规范形式，长度与填充位不合法时抛出中文错误。

### OTPAuth 解析与生成

- 解析：仅接受 `otpauth` scheme 与 `totp` 类型；账户名取自路径 `issuer:account`（兼容把分隔冒号编码为 `%3A` 的生成器）。`issuer` 查询参数优先于标签前缀，二者都为空时回退为“未命名服务”；账户名为空时报错。
- 校验：缺少 `secret`、secret 不是合法 Base32、`algorithm` 不属于 SHA1/SHA256/SHA512、`digits` 不是 6/8、`period` 不是正整数，都会抛出带中文说明的 `OTPAuthURIError`；未提供的可选参数按 `SHA1 / 6 / 30` 处理。
- 生成：`issuer` 与 `account` 分别做严格百分号编码后用未编码冒号连接，再附带 `secret`、`issuer`、`algorithm`、`digits`、`period` 查询参数；密钥输出为规范 Base32，不打印、不落盘。
- 深链 `otpauth://totp/...` 与 `jxxotp://import?uri=...` 都由根视图捕获后交给添加流程的链接导入页，保留用户确认步骤。

### 密钥与元数据存储

- **secret 仅存 Keychain**：`KeychainStore` 使用 `kSecClassGenericPassword`，`kSecAttrService = AppConfig.keychainService`，`kSecAttrAccount = token.id.uuidString`，`kSecAttrAccessible = kSecAttrAccessibleWhenUnlockedThisDeviceOnly`。不设置 access group、不设置 `synchronizable`，不参与备份 / 跨设备同步；写入优先 `SecItemUpdate`，不存在再 `SecItemAdd`，并处理 `errSecDuplicateItem`。
- **Keychain service 跟随 Bundle ID**：`AppConfig.keychainService` 取 `Bundle.main.bundleIdentifier`，仅当取不到时才回退为 `"com.jxx.jxxotp"`。
- **元数据 JSON**：位于应用沙盒的 `Application Support/JxxOTP/tokens.json`（`AppConfig.metadataDirectoryName` / `metadataFileName`）。只编码 `TokenMetadata`（`id`、`issuer`、`account`、`algorithm`、`digits`、`period`、`createdAt`、`sortOrder`），**结构中不存在 secret 字段**。
- 写入使用 `.atomic` + `.completeFileProtection`，并对目录与文件设置 `isExcludedFromBackup = true`，排除 iCloud 与 iTunes / Finder 备份。写前会在主文件仍可解码时更新同目录的 `tokens.json.bak`；主文件损坏/丢失时优先从备份恢复。
- 一致性：新增时先写 Keychain 再写 JSON，JSON 失败回滚 Keychain；删除时先删 Keychain 再写 JSON，JSON 失败尝试恢复密钥；编辑只改元数据、不改 secret；拖动 / 排序先持久化，失败回滚内存列表。
- 加载：`tokens.json` 不存在视为空列表；主文件损坏时尝试 `.bak`，均不可用才清空列表并给出中文 `loadWarning`（损坏主文件会另存 `tokens.json.corrupt` 取证副本）。逐条读取 Keychain：**明确“未找到”**的密钥视为缺失并跳过；**其他读取错误**（如设备暂时未解锁、Keychain 暂时不可用）会保留该条目的元数据并写入后续每次保存，不会因任意一次增删改/排序被当前可见列表覆盖而永久丢失，下次启动会重试读取。上述异常均以中文 `loadWarning` 提示。

### 应用锁状态机

- 状态由 `isEnabled`、`isLocked`、`isAuthenticating`、`isObscured` 与 `authErrorMessage` 组成；是否启用持久化到 `UserDefaults` 的 `appLockEnabledKey`，**默认启用**。
- 启动或回到前台（`.active`）时：清除遮罩；若已启用且仍锁定且未在认证，则自动触发认证（若上一次是用户取消/失败，则先不自动重弹，等用户点“解锁”或从后台再次返回，避免“取消→立刻再弹”循环）。
- 进入 `.inactive`（App 切换器过渡、系统弹窗等）：只遮罩、不锁定，避免相机或 Face ID 弹窗造成误锁。
- 进入 `.background`：立即遮罩并锁定；若认证进行中，让本次认证失效，回到前台后重新认证，避免在后台被旧回调解锁。
- 认证使用 `LAContext` 与 `.deviceOwnerAuthentication`（Face ID / Touch ID，失败可回退设备密码）；取消与失败均保持锁定并显示中文提示。
- 设备未设置密码 / 生物识别导致 `canEvaluatePolicy` 失败时，为免永久锁死会**自动解锁放行**，但应用锁并未生效：主账户列表顶部会显示常驻警告条（“应用锁当前未生效”，可去设置或点“知道了”），设置页也显示同一说明；在系统设置中为设备设置密码并重新开启应用锁前，应用不受锁保护。
- 使用递增的 `authGeneration` 丢弃过期认证回调；关闭应用锁会立即使进行中的认证失效并解锁；`lockNow()` 用于“立即锁定”。

### 后台模糊遮罩与隐私保护

- `privacyShield()` 通过 `.overlay` 覆盖全屏：常规为 `.thinMaterial` 叠加半透明系统背景，降低透明度时改用不透明 `systemBackground`；遮罩拦截触摸，防止切换应用瞬间误操作；不读取、不显示任何 secret 或验证码。
- 根视图（`RootView`）、添加 / 分享 / 设置 sheet、系统分享面板均应用 `.privacyShield()`；卡片、验证码、二维码、分享链接标记 `.privacySensitive()`。
- **不拦截系统截图 / 录屏**：iOS 没有面向普通应用的受支持接口可以可靠屏蔽截图，常见的“安全输入框”技巧还可能影响输入与辅助功能，因此本项目**未做**截图拦截，以保证正常使用。截图、录屏或另一台设备拍摄仍可能记录验证码与二维码，请自行避免在录制 / 共享屏幕时展示敏感内容。

### 错误处理

- 所有解析、校验、Keychain、文件读写、相机、相册与分享错误都转为中文提示；错误文案不包含 secret、验证码或 URI 原文。
- 保存 / 删除失败时保留表单内容或回滚，不崩溃；启动加载问题以 `loadWarning` 提示。
- 相机权限在首次使用时请求，拒绝或受限时引导前往系统设置，并提供相册 / 手动 / 链接替代路径。
- 不写日志输出 secret、验证码或 URI。

## 在 Windows 10 上开发、构建与安装

整体流程：

1. 在 Windows 10 上安装 Git（可选 VS Code），编辑仓库文件并推送到 GitHub；
2. GitHub Actions 在云端 macOS runner 上自动构建，产出 `JxxOTP-unsigned.ipa`；
3. 在 Windows 上用 Sideloadly 或 AltStore，以你自己的 Apple ID 对该 IPA 自签并安装到 iPhone / iPad。

### 1. 准备工具

- **Git for Windows**：从 [git-scm.com](https://git-scm.com/) 下载安装；安装后在 PowerShell 中执行 `git --version` 应显示版本号。
- **VS Code（可选）**：从 [code.visualstudio.com](https://code.visualstudio.com/) 安装，适合查看与编辑 `.swift`、`.yml`、`.md` 文件。
- **GitHub 账号**：用于托管仓库与运行 Actions。
- **不需要在 Windows 上安装 Xcode**；Xcode 只在 GitHub Actions 的 macOS runner（`macos-15`）或你自己的 Mac 上使用。

### 2. 在仓库目录编辑

- 在资源管理器打开 `D:\JxxOTP`（或你克隆到的目录），用 VS Code 打开该文件夹即可编辑。
- 常见需要修改的文件：
  - `project.yml`：工程名、Target / Scheme、`PRODUCT_NAME`、`PRODUCT_BUNDLE_IDENTIFIER`、版本号。
  - `JxxOTP/Support/Info.plist`：显示名 `CFBundleDisplayName`、权限说明、URL Scheme 与 URL 名称。
  - `.github/workflows/build-unsigned-ipa.yml`：构建步骤、IPA 文件名、Artifact 名称与保留天数。
  - `README.md`：本文件。
  - `JxxOTP/**/*.swift`：源代码（SwiftUI、TOTP、Keychain 等）。
- `.gitignore` 已忽略 `*.xcodeproj`、`DerivedData/`、`build/`、`Payload/`、`*.ipa`、`JxxOTP-unsigned.ipa` 等生成物；**不要把 IPA 或生成的 Xcode 工程提交到仓库**。
- 编辑时请保持文件为 UTF-8 编码（VS Code 默认即是）。

### 3. 初始化并推送到 GitHub

先在 GitHub 网页上创建一个**空仓库**（不要勾选初始化 README、`.gitignore` 或 License，避免与本地文件冲突），记下仓库地址。然后在 PowerShell 中执行（尖括号内容替换为你的实际值）：

```powershell
cd D:\JxxOTP

# 首次使用 Git 时配置身份（只需一次）
git config --global user.name "你的名字"
git config --global user.email "you@example.com"

git init -b main
git add .
git commit -m "Initial commit: Jxx OTP"
git remote add origin https://github.com/<your-github-username>/<your-repo>.git
git push -u origin main
```

说明：

- 如果仓库已经初始化过，跳过 `git init -b main`（旧版 Git 不支持 `-b` 时，先 `git init`，再 `git branch -M main`）。
- 如果已存在 `origin`，用 `git remote set-url origin https://github.com/<your-github-username>/<your-repo>.git` 修改。
- 推送时会弹出登录（Git Credential Manager）或要求凭据；GitHub 已不支持账号密码直接推送，请使用浏览器登录或 Personal Access Token。
- 后续每次修改后：

```powershell
git add .
git commit -m "更新 README 与构建配置"
git push
```

### 4. 触发 GitHub Actions 并下载 IPA

工作流文件为 `.github/workflows/build-unsigned-ipa.yml`，触发方式：

- **push 自动触发**：配置为 `on: push:`（无分支过滤），推送到任意分支都会触发；同一分支的旧构建会被取消（`concurrency`）。
- **手动触发**：在仓库页面进入 **Actions** → 左侧选择 **Build unsigned IPA** → **Run workflow** → 选择分支 → **Run workflow**。`workflow_dispatch` 按钮只会在默认分支上显示。

工作流执行内容：

1. `macos-15` runner 检出代码；
2. `brew install xcodegen` 并执行 `xcodegen generate`；
3. `xcodebuild` 以 Release、`iphoneos`、`generic/platform=iOS` 无签名构建（`CODE_SIGNING_ALLOWED=NO` 等）；
4. 将 `JxxOTP.app` 放入 `Payload/` 并压缩为 `JxxOTP-unsigned.ipa`；
5. 上传 Artifact `JxxOTP-unsigned`，保留 **30 天**。若保留期已过，重新运行工作流即可。

下载步骤：

1. 打开 **Actions**，点击本次运行，确认 job **`Build JxxOTP-unsigned.ipa`** 为成功（绿色）。
2. 在运行页面的 **Artifacts** 区域点击 **`JxxOTP-unsigned`** 下载。GitHub 会把它打包为 `.zip`。
3. 解压下载的 zip（压缩包内只有这一个文件），得到 **`JxxOTP-unsigned.ipa`**。
4. 这个 IPA 是**未签名**的，不能直接安装到 iPhone，需要按下一节自签。

可选：使用 GitHub CLI（`gh`，需先 `gh auth login`）在命令行下载（`gh` 会解压 artifact，直接得到 `JxxOTP-unsigned.ipa`）：

```powershell
gh run list --workflow "Build unsigned IPA" --limit 5
gh run watch <run-id>
gh run download <run-id> -n JxxOTP-unsigned
```

如果 job 失败，点开失败步骤查看日志（常见原因：`project.yml` 语法错误、源码编译错误、缺少文件、artifact 路径不匹配）。Artifact 只在构建成功并上传后才会出现。

## 自签安装到 iPhone / iPad（Windows 10）

> **未签名的 IPA 不能直接安装。** iOS 只运行经过 Apple 信任签名的应用；用“文件”App、AirDrop 或其他工具直接安装未签名 IPA 会失败。需要用自己的 Apple ID 通过自签工具重新签名。

准备：

- 一台 Windows 10 电脑、一根可传输数据的数据线、一台已设置锁屏密码的 iPhone / iPad（iOS 17+）。
- 一个 Apple ID（免费账号即可，但签名有效期通常为 7 天，见下文）。
- 安装 Apple 官方的 iTunes（建议从 Apple 官网下载桌面版，以便正确安装 Apple Mobile Device 驱动；Microsoft Store 版可能不带驱动）。Sideloadly / AltStore 也可能提示或自动安装所需驱动。
- 下面的工具请只从官方渠道获取：[Sideloadly 官网](https://sideloadly.io/)、[AltStore 官网](https://altstore.io/)。

### 方法一：Sideloadly（推荐，步骤最少）

1. 安装 iTunes 并启动一次，确认电脑能识别 iPhone 驱动。
2. 从 [sideloadly.io](https://sideloadly.io/) 下载并安装 Sideloadly。
3. 用数据线连接 iPhone 与电脑，解锁 iPhone；手机上弹出“信任此电脑”时点**信任**，必要时输入锁屏密码。
4. 打开 Sideloadly，确认窗口顶部已显示你的设备。
5. 将 `JxxOTP-unsigned.ipa` 拖入 Sideloadly 的 IPA 区域（或点击 IPA 图标选择文件）。
6. 在 Apple ID 一栏填入你的 Apple ID；开始签名时按提示输入 Apple ID 密码及双重认证验证码（若要求）。
7. 点击 **Start**，等待上传、签名与安装完成；期间保持设备连接、解锁并停留在主屏幕。
8. 安装完成后首次打开应用，如果提示“未受信任的开发者”，请到 iPhone 上信任证书：
   - **设置 → 通用 → VPN 与设备管理 → 开发者 App → 选择你的 Apple ID → 信任**。
   - 旧版系统路径可能是“设置 → 通用 → 描述文件与设备管理”。
9. 若系统提示需要**开发者模式**（iOS 16 及以上常见）：**设置 → 隐私与安全性 → 开发者模式 → 打开 → 重启设备并按提示确认**。如果看不到该选项，先完成一次签名安装或连接 Xcode 后再查看。
10. 回到主屏幕，点击 **Jxx OTP** 打开。

补充：

- 若提示 Bundle ID 冲突或 App ID 数量达到上限，见下文“常见问题”。
- 免费 Apple ID 的签名**通常 7 天后过期**：过期后应用无法打开，需要重新用 Sideloadly 签名安装（同一 Bundle ID 下通常可以重新签名；但数据能否保留取决于 Keychain 与安装行为，见“已知限制”）。

### 方法二：AltStore（需要电脑常驻 AltServer）

1. 按 [AltStore 官网](https://altstore.io/) 的 Windows 说明安装 Apple 官方的 iTunes 与 iCloud，并下载安装 AltServer。
2. 用数据线连接 iPhone，解锁并信任电脑；启动 AltServer（出现在系统托盘）。
3. 右键托盘中的 AltServer → **Install AltStore** → 选择你的设备 → 按提示输入 Apple ID 与密码（会向 Apple 注册并签名 AltStore）。
4. 在 iPhone 上信任开发者证书：**设置 → 通用 → VPN 与设备管理 → 开发者 App → 信任**；iOS 16+ 如提示，还需在**设置 → 隐私与安全性 → 开发者模式**中开启并重启。
5. 打开 AltStore，按提示登录同一个 Apple ID（用于后台刷新）。
6. 把 `JxxOTP-unsigned.ipa` 传到 iPhone 的“文件”App（例如通过 iCloud 云盘、数据线或你常用的文件传输方式）。
7. 打开 AltStore → **My Apps** → 点击左上角 **+** → 选择 `JxxOTP-unsigned.ipa` → 输入 Apple ID 密码开始安装；安装完成后在主屏幕打开 Jxx OTP。
8. **7 天刷新**：AltStore 在手机与电脑处于同一 Wi-Fi、且 AltServer 正在运行时，会在过期前自动后台刷新已安装的应用；也可以在 My Apps 中手动刷新。若应用已过期，请打开 AltStore 刷新或重新安装。

### 免费签名说明与常见问题

- **7 天限制**：免费 Apple ID 签发的描述文件通常 7 天有效。过期后应用无法打开，需要重新签名 / 刷新；这不是应用本身的限制。
- **免费账号数量限制**：同一 Apple ID 可同时安装的自签应用数量、每 7 天可注册的 App ID 数量均有限制，具体以 Apple 和签名工具的提示为准。达到上限时，等待限制周期结束或删除不用的自签应用后再试。
- **Bundle ID 冲突**：若签名工具提示 Bundle ID 已被占用 / 无法注册，可任选其一：
  1. 在签名工具支持的情况下，直接覆盖 Bundle ID 为唯一值（例如 `com.yourname.jxxotp`；以工具界面为准）；
  2. 修改 `project.yml` 的 `PRODUCT_BUNDLE_IDENTIFIER` 为唯一值，推送后重新构建，再下载新 IPA 安装。
  - 注意：更改 Bundle ID 后 Keychain service 随之改变，**旧数据不会自动迁移**，详见下一节。
- **开发者模式**：iOS 16 及以上使用开发签名应用时通常需要开启“开发者模式”并重启；若提示“需要开发者模式”，按上文路径开启后重试。
- **证书信任**：开发签名在“VPN 与设备管理 → 开发者 App”中信任；企业证书在“企业级开发者”中信任。本项目只产出**未签名** IPA，不提供企业签名，也不建议使用来源不明的企业证书。
- **安全提醒**：不要使用来源不明的 IPA、共享 Apple ID、第三方“永久签名”或破解工具；不要把 Apple ID 密码或双重认证验证码告诉他人。签名工具会接触你的 Apple ID 登录态，请仅从官方渠道下载并自行评估风险。

## 修改命名与 Bundle ID 的位置

下表列出需要同步修改的位置（改名后请重新构建，并检查 README 与工作流是否一致）：

| 要修改的内容 | 位置 | 说明 |
| --- | --- | --- |
| 工程名 / Target / Scheme `JxxOTP` | `project.yml` 的 `name`、`targets.JxxOTP`、`schemes.JxxOTP`；`.github/workflows/build-unsigned-ipa.yml` 的 `-project JxxOTP.xcodeproj`、`-scheme JxxOTP`、`JxxOTP.app`、`Payload/`；README 文案 | 若同时改了源码目录名，还要同步 `project.yml` 的 `sources.path`；文件名和 `@main` 类型名不必与显示名一致 |
| App 显示名 `Jxx OTP` | `JxxOTP/Support/Info.plist` 的 `CFBundleDisplayName` | 只改这里即可改变主屏幕名称 |
| 应用内产品名 `Jxx OTP` | `JxxOTP/Core/AppConfig.swift` 的 `productName` | 锁定页、设置页、分享页等界面文案来源；改显示名时建议同步 |
| 产品名 / 可执行文件名 `PRODUCT_NAME` | `project.yml` 的 `PRODUCT_NAME`（当前为 `JxxOTP`）；工作流中的 `JxxOTP.app`、`Payload/JxxOTP.app` 路径与 `JxxOTP-unsigned.ipa` 的 `PlistBuddy` 检查；README | 一般保持 `JxxOTP`；若改动，应用包名、可执行文件名与 CI 打包路径需同步调整 |
| Bundle ID `com.jxx.jxxotp` | `project.yml` 的 `PRODUCT_BUNDLE_IDENTIFIER` | `Info.plist` 的 `CFBundleIdentifier` 使用 `$(PRODUCT_BUNDLE_IDENTIFIER)`，无需另行修改 |
| URL Scheme `otpauth` / `jxxotp` | `JxxOTP/Support/Info.plist` 的 `CFBundleURLSchemes`；深链处理在 `JxxOTP/Views/TokenListView.swift` 的 `routeIncoming(_:)` | 修改 scheme 会改变所有外部链接格式，需同步 README 示例与导入逻辑；通常不建议修改 |
| URL 名称 | `JxxOTP/Support/Info.plist` 的 `CFBundleURLName`（`com.jxx.jxxotp.otpauth`、`com.jxx.jxxotp.import`） | 仅作标识，可按新 Bundle ID 改名；**scheme 名 `otpauth` / `jxxotp` 不要改**，否则深链失效 |
| 产物名 `JxxOTP-unsigned.ipa` / Artifact `JxxOTP-unsigned` | `.github/workflows/build-unsigned-ipa.yml` 的打包、`PlistBuddy` 检查、上传 `path` 与 `name`、Job 名称；`.gitignore`（仅忽略 `JxxOTP-unsigned.ipa` 文件，不涉及 Artifact 名）；README | 三者需保持一致，否则找不到产物或上传失败 |
| 版本号 | `project.yml` 的 `MARKETING_VERSION`、`CURRENT_PROJECT_VERSION` | 构建时写入 Info.plist，设置页会显示 `CFBundleShortVersionString` |

关于 Bundle ID 与 Keychain：

- Keychain service 在 `JxxOTP/Core/AppConfig.swift` 中由 `Bundle.main.bundleIdentifier` 自动决定（取不到时才回退 `com.jxx.jxxotp`），**不需要手动改 service**。修改 `PRODUCT_BUNDLE_IDENTIFIER` 后，新 IPA 会使用新的 service 和新沙盒容器。
- **改变 Bundle ID 后，旧 Keychain 数据不会自动迁移**：旧账户密钥仍留在旧 service 下，但新应用读不到；旧 `tokens.json` 位于旧应用容器中，也不会出现在新应用里。若想保留账户，请在修改前通过“分享”导出各账户的二维码 / `otpauth://` 链接（**导出内容包含密钥，请妥善保管**），改完后在新应用中重新添加。
- 同样，删除应用、重装、更换签名证书或 Bundle ID 时，Keychain 条目可能被系统清除或无法再访问，应用容器内的 `tokens.json` 会随卸载删除；不要假设数据一定保留。

## 本地 macOS 构建（可选）

如果手边有 Mac 与 Xcode（Xcode 16 或更新版本），可以本地构建：

```bash
brew install xcodegen
cd /path/to/JxxOTP
xcodegen generate
open JxxOTP.xcodeproj
```

- 在 Xcode 中选择 `JxxOTP` scheme 与任意 iPhone 模拟器，按 Run 即可在模拟器运行（无需签名；模拟器没有相机，可用相册 / 链接 / 手动添加）。
- 想在真机运行，需要在 Xcode 的 **Signing & Capabilities** 中选择自己的 Team，并使用唯一的 Bundle ID；免费 Apple ID 同样受 7 天有效期限制。首次运行还需在设备上开启开发者模式并信任证书。
- 也可以命令行做无签名构建（与 CI 相同）：

```bash
xcodegen generate
xcodebuild \
  -project JxxOTP.xcodeproj \
  -scheme JxxOTP \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  build

rm -rf Payload JxxOTP-unsigned.ipa
mkdir Payload
cp -R build/Build/Products/Release-iphoneos/JxxOTP.app Payload/
zip -qry JxxOTP-unsigned.ipa Payload
```

说明：无签名构建的 `.app` / `.ipa` 不能直接装到真机，仍需按上文自签；`build/`、`Payload/`、`JxxOTP-unsigned.ipa` 均已被 `.gitignore` 忽略。`scripts/generate_icon.py` 仅用于重新生成 `Assets.xcassets` 中的图标资源（需要 Python 3 与 Pillow），平时无需运行。

## 已知限制与安全提示

- **系统时间必须准确**：TOTP 依赖设备时钟。时间偏差过大会导致验证码被服务端拒绝；请开启“自动设置日期与时间”。本应用不联网校时，也不会修改系统时间。
- **无 iCloud 同步 / 无云备份或导出导入菜单**：账户只保存在当前设备上，不提供 iCloud 同步、云备份、完整导入导出或跨设备自动迁移（仅在应用沙盒内保留 `tokens.json.bak` 作为本地损坏恢复）。更换手机、卸载应用或设备丢失后无法自动恢复；跨设备迁移只能通过分享二维码 / URI 手动完成（会暴露密钥，请谨慎）。
- **删除应用或重签可能丢失数据**：卸载会删除应用容器中的 `tokens.json`；Keychain 在卸载、重签、更换 Bundle ID 或签名证书后的行为由 iOS 决定，**不保证保留**。重签 / 删除前请确认已知晓风险，必要时先安全地导出账户。
- **不拦截截图 / 录屏**：应用不做截图拦截（见“关键设计”），截图、录屏、投屏或他人拍摄仍可能泄露验证码与二维码；分享屏幕或录制时请避免展示账户内容。
- **相机权限**：仅扫码功能需要相机；拒绝后可使用相册（`PhotosPicker`，读取无需相册权限）、粘贴链接或手动输入。模拟器没有相机。分享二维码图片时若选择“存储图像”，系统会按需请求“添加到相册”权限，用途仅为保存你主动选择的二维码图片。
- **URL Scheme 可能被其他 App 抢占，深链来源不可信**：`otpauth://` 是通用 scheme，iOS 可能把它交给另一个验证器；`jxxotp://` 也可能被其他应用声明。若深链没有打开 Jxx OTP，请把链接复制到 Jxx OTP 的“粘贴链接导入”中手动导入。任何网页或 App 都能构造 `otpauth://totp/可信名称:账户?secret=攻击者密钥` 唤起本应用并预填表单（仍需你主动点“添加账户”）；请勿盲目保存来源不明的深链，务必核对发行方/账户名与密钥来源，必要时改用“粘贴链接导入”手动检查。
- **免费签名 7 天**：免费 Apple ID 签名通常 7 天过期，需要重新签名 / 刷新；不适合无人值守的长期使用。长期使用请考虑 Apple Developer Program 或自行评估。
- **应用锁不是数据加密**：应用锁是界面层的隐私保护，密钥的安全最终依赖设备锁屏密码 / 生物识别与 iOS 沙盒、Keychain；若设备未设置密码或生物识别，应用锁无法生效，应用会自动解锁并在主列表顶部与设置页显示“应用锁当前未生效”的警告（直到你设置设备密码并重新开启应用锁），此期间无法提供有效保护。
- **剪贴板风险**：复制的验证码或 URI 会进入系统剪贴板，可能被其他应用或剪贴板历史读取。本应用使用 `localOnly`（不通过通用剪贴板 / 接力同步到其他设备）并设置约 5 分钟自动过期；验证码本身很快失效，但分享 URI 包含长期密钥，复制后仍请及时覆盖/清理剪贴板并避免在不可信应用中粘贴。
- **妥善保管导出的二维码 / URI**：分享功能生成的二维码和 `otpauth://` 链接等同于账户密钥，任何拿到它的人都能生成验证码。请只保存在可信位置，不要截图、发群或上传网盘；一旦泄露，请尽快在对应服务中重新生成密钥并更新账户。
- **仅支持 TOTP**：不支持 HOTP（`otpauth://hotp/...` 会被拒绝）；仅支持 SHA1 / SHA256 / SHA512、6 / 8 位验证码。
- **系统版本**：需要 iOS 17.0 及以上；未在更低版本测试或支持。
- **仅供个人使用**：本项目未经过第三方安全审计；自签与分发请遵守 Apple 条款及当地法律；因密钥泄露、数据丢失或签名过期造成的损失由使用者自行承担。

## 验收对照清单

可按以下要点快速验收（对应本 README 与 `docs/CONTRACT.md`）：

- [ ] 推送后 GitHub Actions 运行 **Build JxxOTP-unsigned.ipa** 成功，Artifacts 中的 **JxxOTP-unsigned** 解压得到 `JxxOTP-unsigned.ipa`。
- [ ] 自签安装后主屏幕显示 **Jxx OTP**，应用信息中 Bundle ID 为 `com.jxx.jxxotp`。
- [ ] 添加账户（扫码 / 相册 / 粘贴链接 / 手动）：识别后进入确认表单；非法 `otpauth://` 给出具体中文错误。
- [ ] 当前验证码与另一验证器一致，倒计时正确；6 / 8 位与 SHA1 / SHA256 / SHA512 均可生成。
- [ ] 点击当前验证码或复制按钮只复制当前码；下一个码不可复制。
- [ ] 分享前出现安全警告；确认后才显示二维码、URI，并可复制 URI、分享二维码图片 / 链接。
- [ ] 搜索（发行方 / 账户）、编辑（密钥不显示）、删除二次确认、拖动排序、按发行方 / 添加时间排序均正常。
- [ ] 添加重复的发行方 + 账户会提示；编辑为重复名称会被阻止。
- [ ] 应用锁：启动 / 回前台需验证，可关闭、可立即锁定；进入后台时界面被遮罩。
- [ ] `otpauth://totp/...` 与 `jxxotp://import?uri=...` 可进入导入表单。
- [ ] 降低透明度开启时卡片 / 遮罩变为不透明；大字号下布局不截断、不重叠。

## 致谢与许可

- 感谢 Apple 提供的系统框架：SwiftUI、CryptoKit、Security、LocalAuthentication、AVFoundation、CoreImage、PhotosUI 等；以及 XcodeGen、GitHub Actions 提供的工程生成与构建能力。
- 自签安装环节使用社区工具 Sideloadly 与 AltStore；本项目与它们没有隶属或合作关系，请从各自官网获取并遵守其许可与条款。
- 本仓库当前**未附带 LICENSE 文件**，也未声明 MIT 或其他开源许可证：**仅供个人学习与使用，未授予明示许可**。如需再分发、商用或用于其他项目，请先与作者确认。第三方工具与系统框架分别遵循各自的许可。
