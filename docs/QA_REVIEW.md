# Jxx OTP 验收 / 安全审计报告（QA_REVIEW）

- 审查日期：2026-12-17
- 审查范围：`docs/CONTRACT.md`、`README.md`、`project.yml`、`.github/workflows/build-unsigned-ipa.yml`、`JxxOTP/Support/Info.plist`、`docs/API_NOTES.md`、全部 Swift 源码、`Assets.xcassets`、`.gitignore`（以磁盘最新内容为准；`add-flow` 已收尾）。
- 方法：逐文件静态审查 + 依赖/网络/持久化关键字检索 + 用 Python 独立复核 TOTP 标准向量。
- 环境限制：Windows，无 macOS/Xcode、无 iOS 设备、无已运行的 CI；**未实际编译、未真机运行**。
- 只读声明：本次未修改任何源码、配置或文档；仅新增本文件 `docs/QA_REVIEW.md`。

## 0. 结论摘要

| 级别 | 编号 | 问题 | 结论 |
|---|---|---|---|
| Blocker（验收证据缺口） | B-1 | 无 macOS 构建 / CI 成功记录 / iOS 17 真机运行证据；验收项“iOS 17 编译运行”不能签收 | 需首次 CI + 真机冒烟后才能 PASS；静态审查未发现必然编译失败 |
| Major | M-1 | 设备无密码/生物识别时应用锁**静默降级**：自动解锁，主界面无任何提示，仅设置页可见；`README:180` 与实现不符 | 需修（安全预期落差） |
| Major | M-2 | Keychain 读取的**任何错误**都被当作“账户缺失”跳过；此后任意一次增删改/排序会用当前 `tokens` 覆盖 `tokens.json`，旧账户元数据被永久剔除（密钥滞留 Keychain）。元数据损坏后的提示“密钥仍保存在钥匙串中，请重新添加”也具有误导性 | 需修（潜在数据丢失） |
| Minor | m-1…m-12 | 见 §1 与 §B–§E | 建议修/补文档 |

**验收标准整体判断**：命名、Bundle ID、四类添加、当前码/下一码/倒计时、Keychain 隔离、分享前警告、应用锁主干、后台遮罩、玻璃材质、动态字体、降低透明度、中文 UI、无第三方/无网络/无 entitlement/无自动签名配置，静态均可 PASS；**“iOS 17 编译运行”与 CI 产物为 UNVERIFIED**，`README` 与 `API_NOTES` 存在数处过期/不一致，细节见 D。

## 1. 分级问题清单（可操作）

| ID | 级别 | 位置 | 问题 / 建议 |
|---|---|---|---|
| B-1 | Blocker（签收） | 无构建证据；`project.yml`、workflow | 必须实跑 `xcodegen generate` + `xcodebuild`（或触发 Actions）并真机验证。首次构建重点看：`developmentLanguage: zh-Hans`（`project.yml:7`）、`scheme JxxOTP`、`ASSETCATALOG`/Info.plist 合并、`QRCodeService`/`PhotosUI`/`LocalAuthentication` 编译。构建失败即升级为代码 Blocker。 |
| M-1 | Major | `AppLockController.swift:129-134, 175-195`；`RootView.swift:14-18`；`SettingsView.swift:77-81`；`README.md:180` | `canEvaluatePolicy` 失败 → `isLocked=false`；`RootView` 随即切到列表，`authErrorMessage` 只能进设置页看到。**启动/回前台时用户完全不知道应用锁已失效**，而设置页开关仍显示“开”。建议：在主列表顶部显示常驻警告条（带“去设置/重新开启应用锁”），或冷启动时先弹中文提示再放行；并修正 README 表述。 |
| M-2 | Major | `TokenStore.swift:66-113`（88-99 catch-all、107-112 警告）、`:138-165/188-211/216-277`（都会 persist）、`:282-303`；`TokenStore.swift:80-84` | 启动读 Keychain 返回 `errSecInteractionNotAllowed` 等“暂时性”错误时也按缺失处理（`loadFromDisk` 只存 `tokens` 列表，不保留原始元数据）；后续任何写操作把“当前列表”当全量写回。建议：区分 `errSecItemNotFound` 与其他错误；非“缺失”错误时保留该条目元数据并重试/只读；写回前保留 `tokens.json.bak`；损坏文件不要直接覆盖。同时把“密钥仍保存在钥匙串中，请重新添加”改为可恢复的真实指引（如“旧密钥仍可能留在钥匙串，但本应用无法恢复，请重新扫描/导入”）。 |
| m-1 | Minor | `TokenStore.swift:159-161, 204-207` | 回滚用 `try?` 静默失败：add 回滚删除失败 → 钥匙串孤儿条目；delete 回滚写回失败 → 元数据仍显示账户但 Keychain 已无密钥（下次启动被跳过）。建议至少记录/上报中文可恢复提示，或让操作失败信息更明确。 |
| m-2 | Minor | `SettingsView.swift:67-71`；`AppLockController.swift:200-218` | 已解锁时关闭应用锁无需再验证身份；无“超时自动重新锁定”。作为隐私锁，建议关闭开关前要求一次设备认证（并可加 idle 超时）。 |
| m-3 | Minor | `ShareTokenView.swift:99-105`；`PrivacyShield.swift:16-30`；`Info.plist` 系统 UI | 遮罩覆盖根与全部自建 sheet；但 **系统级 UI（alert、PhotosPicker、UIActivityViewController 及其内层）无法静态确认被覆盖**：`ActivityView` 的 `UIActivityViewController` 若由系统另起呈现，`.privacyShield()` 可能盖不住其预览。需真机切换后台验证“系统分享面板 / 相册选择器 / 删除确认 alert”期间快照。另 `.privacySensitive()` 未加在密钥输入框（`TokenFormView.swift:228-243`）与链接输入框（`LinkImportView.swift:110-117`）。 |
| m-4 | Minor | `TokenListView.swift:460-484`；`LinkImportView.swift:246-252`；`TokenFormView` | 任意 App/网页可唤起 `otpauth://`；本 App 会**自动解析并直接跳到预填的添加表单**（仍需用户点“添加账户”）。建议：外部深链先停留在链接页让用户主动点“解析并继续”；`jxxotp` 只接受 `host == import`；README 增加“深链来源不可信/防钓鱼”提示（README:404 只提了 scheme 被抢占）。 |
| m-5 | Minor | `OTPAuthURI.swift:154-163`；`Base32.swift:31-77`；`TokenDraft.swift:75-101` | 导入字段无长度上限（issuer/account 可任意长、period 可达极大整数、secret 无上限）；虽不崩溃但可能造成巨大内存/JSON、UI 卡顿或 `period` 几乎永不切换。建议 clamp（如 issuer/account ≤ 256 字符、secret ≤ 4096 字符、period ≤ 3600）。 |
| m-6 | Minor | `Clipboard.swift:4-7`；`ShareTokenView.swift:576-588`；`LinkImportView.swift:272-282` | 复制 URI（含长期 secret）写入通用剪贴板，无 `localOnly`/过期时间；README:407 仅作提醒。可改用 `setItems(...[.localOnly: true, .expirationDate: ...])`。另“粘贴”读取被系统拒绝时，错误文案“剪贴板中没有可粘贴的文本”不准确。 |
| m-7 | Minor | `README.md` | 过期/不准内容：①`docs/` 文件树缺 `QA_REVIEW.md`，且 `API_NOTES.md` 标注“（如存在）”（实际已存在）；②“可复现构建”（`README:29`）过强，当前无 bit-for-bit 复现措施，建议改“可重复生成/重建”；③`README:176` 的 `.active` 自动认证未提“取消后抑制自动重弹（`suppressAutoAuthentication`）”，与 `AppLockController.swift:29, 53, 171` 的实际行为描述不完整；④`README:353` 说 `.gitignore` 同步产物名/Artifact 名，但 `.gitignore` 仅覆盖 `JxxOTP-unsigned.ipa`；⑤`README:180` 见 M-1。 |
| m-8 | Minor | `docs/API_NOTES.md:56`、`:107`、`:551` | ①`:56` 注释“回调保证在主线程调用”与同文档 `:16/:39/:70-73` 及实际实现（`AppLockController.swift:124-126` 切主线程）矛盾，应删除；②`:107` 称“AppLockController.swift 中的 `.biometryDisallowed` 合法”，但 `AppLockController.swift:253-271` 并未处理该 case（会落入 `default` 通用文案）；③`:551` 称仅 `ScannerScreen` 用 `#Preview`，实际 `AddTokenFlowView:198`、`TokenFormView:605`、`LinkImportView:287` 也用。 |
| m-9 | Minor | 仓库无测试 target；workflow 无测试步骤 | 无 TOTP/Base32/OTPAuth/重复检测/TokenStore 回滚的自动化测试；本次 TOTP 校验靠 Python 独立复算（§C-1）。建议加 XCTest 或以脚本在 CI 校验向量。 |
| m-10 | Minor | `AppConfig.swift:6-16`、`Base32.swift:118-120`、`OTPAuthURI.swift:79-84` | 死代码/未使用：`AppConfig.projectName`、`Base32.isValid`、`OTPAuthURI.parse(url:)` 无调用方；`TOTPGenerator.verify` 仅算法能力（README 已说明）。可保留但请在注释或文档中明确。 |
| m-11 | Minor | `TokenFormView.swift:229-247` | 密钥“显示”模式变成普通 `TextField`（即使禁用自动更正），键盘学习/输入历史可能接触明文；更稳妥是保持 `SecureField` 或加 `.textContentType(.password)`/`.oneTimeCode`。属加固项。 |
| m-12 | Minor | `ScannerScreen.swift:337-352`；`QRScannerController.swift:220-250` | 扫码/相册一次识别即停；解析失败后“重新扫描”恢复。`isDelivering` 在成功解析后置 true 且不再复位，但随后即进入表单、视图销毁，无实际问题。仅提示：若未来支持“解析成功但不进表单”，需复位。 |

> 无“静态可确认”的 Blocker 代码缺陷；B-1 是验收证据/流程阻断，M-1/M-2 是必须处理的高优先缺口。

## A. 验收标准逐条核对

图例：PASS=静态实现满足；UNVERIFIED=本环境无法验证；PARTIAL=部分满足。

| # | 验收项 | 结果 | 证据 | 风险/备注 |
|---|---|---|---|---|
| A1 | 显示名 `Jxx OTP` | PASS（静态） | `JxxOTP/Support/Info.plist:7-8`；`project.yml:29`；workflow `:64,79` 打印校验 | 未实机构建；主屏名由 CFBundleDisplayName 决定 |
| A2 | 工程/Target/Scheme `JxxOTP` | PASS（静态） | `project.yml:1,19,39-51`；workflow `:45-46` | 同上；scheme 为共享 scheme |
| A3 | Bundle ID `com.jxx.jxxotp` | PASS（静态） | `project.yml:30`；`Info.plist:11-12`；`AppConfig.swift:14-15` | 改名后 Keychain service 自动跟随（README:358） |
| A4 | 扫码/粘贴链接/手动/相册添加 | PASS（静态）/ 设备 UNVERIFIED | 扫码 `ScannerScreen.swift:259-271, 336-352` + `QRScannerController.swift:64-92,170-250`；粘贴 `LinkImportView.swift:255-282`；手动 `AddTokenFlowView.swift:60-82,120-157`；相册 `PhotoQRCodePicker.swift:133-189`；入口 `TokenListView.swift:251-276, 543-647` | 真机相机/相册未测；模拟器无相机有引导（`Controller:72-78`） |
| A5 | 生成二维码 + URI + 系统分享 + 分享前安全警告 | PASS（静态） | 警告页 `ShareTokenView.swift:118-211`；确认门 `:53, 535-539`；生成 `:548-573`；二维码 `QRCodeService.swift:50-100`；复制/分享 `:576-598`；`ActivityView.swift:34-69`；sheet 守卫 `:100-105` | 确认前 `uri`/`qrImage` 均为 nil，**未生成/未展示/未复制**；系统分享面板覆盖与截图见 m-3 |
| A6 | 每账户当前码 + 下一个码 + 倒计时自动刷新 | PASS（静态） | `TokenCardView.swift:68-74, 214-316`；`TOTPGenerator.swift:55-87` | `TimelineView(.periodic 0.1s)`；`remainingSeconds` 恒为 `1...period`（不显示 0，边界立即换码）；需真机目视 |
| A7 | secret 仅 Keychain（WhenUnlockedThisDeviceOnly）+ 重启保留 | PASS（静态），有 M-2 风险 | `KeychainStore.swift:63-96,101-135`；`TokenStore.swift:88-99, 282-303`；`Token.swift:39-59` | 重启加载走 `tokens.json` + Keychain；M-2 的短暂读取失败会导致跳过。见 §B-1/B-2 |
| A8 | Face ID / Touch ID / 设备密码应用锁 | PASS（静态），有 M-1 | `AppLockController.swift:35-43, 93-135, 175-195, 200-218`；`Info.plist:27-28`；`LockScreenView.swift:127-157` | 默认开启、启动/后台返回认证、取消保持锁定、无密码自动解锁（M-1 静默） |
| A9 | 后台模糊遮罩 | PASS（静态），需真机验证系统 UI | `PrivacyShield.swift:16-30,37-74`；`RootView.swift:21`；`TokenListView.swift:327-342`；`ShareTokenView.swift:99-105`；`AddTokenFlowView.swift:114`；`SettingsView.swift:42`；`ScannerScreen.swift:58` | 根 + 全部自建 sheet + 分享内层 sheet；系统 alert / PhotosPicker / 分享面板见 m-3 |
| A10 | GitHub Actions 产出 `JxxOTP-unsigned.ipa` | UNVERIFIED（静态 PASS） | workflow `:17,29-37,39-54,56-72,85-90`；`README:254-284` | 无运行记录/无产物；路径 `Payload/JxxOTP.app` → zip；`CODE_SIGNING_ALLOWED=NO` |
| A11 | iOS 17 编译运行 | UNVERIFIED | `project.yml:5,13,22`；`API_NOTES.md:3`（未实际编译） | 见 B-1；静态未见必然编译错误 |
| A12 | 玻璃材质 | PASS | `.ultraThinMaterial`：`TokenCardView.swift:182-184`、`TokenListView.swift:610-612`、`SettingsView.swift:280-289`、`ShareTokenView.swift:639-658`、`LockScreenView.swift:69-76`、`AddTokenFlowView`/`TokenFormView` 同样模式 | 无 iOS 18 API；`#Preview` 仅开发期 |
| A13 | 动态字体 / 降低透明度 | PASS（静态） | 动态：`TokenCardView.swift:196-233`（accessibility 纵向）、`TokenListView.swift:578-588`、`TokenFormView.swift:290-302`、`LockScreenView.swift:10-11`；降透明：`PrivacyShield.swift:63-74` 及各卡片/背景/Toast | 大字号的真实排版未目视 |
| A14 | 中文 UI | PASS | 全部视图/错误文案中文；`Info.plist:5-6`；`project.yml:7`；`README.md` | 无本地化文件（硬编码中文），不要求多语言 |
| A15 | 无第三方库 | PASS | `project.yml` 无 `packages`/依赖；全仓 `import` 仅 Apple 框架（见附录命令） | `scripts/generate_icon.py` 为开发脚本（Pillow），不参与 App |
| A16 | 无网络 / 埋点 / 云同步 | PASS | 无 `URLSession/NWConnection/Network/WKWebView/SFSafari/StoreKit/CloudKit/NSUserTracking` 命中；仅注释/文案出现 “iCloud”；无第三方 SDK | 静态；无 `Info.plist` ATS/网络权限 |
| A17 | 无付费 entitlement / 自动签名配置 | PASS | 无 `*.entitlements` / `*.mobileprovision`；`project.yml` 无 `DEVELOPMENT_TEAM/CODE_SIGN_STYLE`；workflow `:51-53` 显式关闭签名 | 免费 Apple ID 自签说明在 README:286-338 |

## B. 安全审计

### B-1 secret 持久化面（UserDefaults / JSON / 日志 / 错误 / 剪贴板）

- **JSON/元数据**：落盘仅 `TokenMetadata`，结构无 `secret` 字段（`Token.swift:39-59`；`TokenStore.swift:281-303`）；`Token`/`TokenDraft` 均未实现 `Codable`（`Token.swift:5-37`；`TokenDraft.swift:4-38`），不会被编码器误写。**PASS**
- **UserDefaults**：仅 `appLockEnabled`（`AppLockController.swift:35-38, 200-202`）；无 secret/验证码。**PASS**
- **日志**：全仓无 `print/os_log/NSLog`（附录命令）；无 `TODO` 占位。**PASS**
- **错误信息**：`KeychainStore.swift:10-38` 只含操作名/OSStatus 中文映射；`TOTPError`/`OTPAuthURIError`/`TokenStoreError`/`AddFlowErrorText` 均不含完整 secret。**注意**：`Base32.swift:15-16` 的 `invalidCharacter(Character)` 会把 secret 中的**单个非法字符**放进用户可见错误（`TokenDraft.swift:63-64`、`OTPAuthURI.swift:25-26`）；若按“错误信息不得包含 secret 任何片段”的严格口径，应改为不含字符的通用文案。**Minor（m-16 并入 m-5）**
- **剪贴板**：仅三处主动写入：当前验证码（`TokenListView.swift:488-494`）、分享 URI（`ShareTokenView.swift:576-578`）、读取用户点击“粘贴”的剪贴板（`LinkImportView.swift:272-282`）。不复制下一码；不自动读剪贴板。URI 进通用剪贴板无过期（m-6）。**PASS（有加固项）**
- **截图/切换器**：根+sheet 遮罩（A9）；`.privacySensitive()` 共 7 处实际使用：`TokenCardView.swift:84,247,259,283,288`；`ShareTokenView.swift:286,462`。未做截图拦截（README:187 诚实说明）。**PASS（有 m-3 加固项）**
- **其他持久化面**：未用 `@SceneStorage`、`NSUserActivity`、`UIPasteboard` 监听、临时文件写入；`@State` 中的 secret 不持久化；`PresentedSheet.id` 每次新 UUID，不把 token/secret 放进标识符（`TokenListView.swift:11-37` 注释/实现）。**PASS**

### B-2 Keychain 可访问性 / service / 回滚

- `kSecClassGenericPassword`；`service = AppConfig.keychainService`（= `Bundle.main.bundleIdentifier ?? "com.jxx.jxxotp"`，`AppConfig.swift:14-15`）；`account = id.uuidString`；无 access group、无 `synchronizable`（`KeychainStore.swift:140-146`、`:63-79`）。**PASS**
- 可访问性：新增与更新都显式 `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`（`KeychainStore.swift:64-67, 76-77`）。更新优先、`errSecDuplicateItem` 重试（`:69-95`）。读取只按 service+account，不限定 accessibility，兼容遗留条目（`:139-146`）。**PASS**
- 回滚：add 先 Keychain 后元数据，失败删密钥（`:148-162`）；delete 先删后写，失败写回（`:194-208`）；update/move/sort 仅写元数据（`:169-185, 216-277`）；失败时内存回滚（`:231-234, 272-275`）。**PASS，但回滚失败 `try?` 被吞（m-1）**。
- 读取时机：`TokenStore.init` 即读全部 secret（`TokenStore.swift:47-51, 86-99`）——即使应用锁仍锁定，secret 已进内存。属“应用锁是 UI 层、Keychain 在设备解锁时可读”的设计前提（README:406 有说明）；若要求更强，需改用带访问控制/生物识别的 Keychain，但会破坏“当前码/下一码”自动计算，不建议在本需求内做。**记录为设计边界**。

### B-3 元数据备份排除 / 文件保护

- 写入：`.atomic` + `.completeFileProtection`（`TokenStore.swift:298`）；目录与文件均 `isExcludedFromBackup = true`（`:294-299, 306-311`）。Keychain 条目 `ThisDeviceOnly`、不同步 → 不入 iCloud Keychain/iTunes 备份。**PASS**
- 顺序：先写文件、后设排除（`:298-299`）；崩溃窗口内可能被备份一次 → **Minor**（建议先设目录排除并 `fsync`；或写入前先创建并排除）。
- 目录为 `Application Support/JxxOTP`，不设置文件共享；`UIFileSharingEnabled` 未开（Info.plist 无）。**PASS**

### B-4 应用锁状态机（启动 / 后台 / 取消 / 无密码降级 / 认证中进后台 / 设置开关）

逐场景核对（`AppLockController.swift`）：

| 场景 | 行为 | 结论 |
|---|---|---|
| 冷启动、首次安装 | 默认 `isEnabled/isLocked = true`（`:37-40`）；`RootView` 显示 LockScreen（`:14-18`）；`.task → authenticateIfNeeded`（`RootView.swift:28-30`）；首次 `.active` 也会触发（`:53-55`），`isAuthenticating` 防重入（`:101`） | PASS |
| 回到前台 | `.background` 置 `isLocked = true`、清错误（`:61-69`）；`.active` 清遮罩并自动认证（`:50-55`） | PASS |
| 进入 `.inactive`（Face ID 弹窗、相机/权限弹窗、App 切换器过渡） | 仅置 `isObscured = true`，不锁定（`:57-59`）；避免系统弹窗误锁 | PASS（契约约定） |
| 认证取消/失败 | 保持锁定、`authErrorMessage` 中文（`:153-171, 253-271`）；`suppressAutoAuthentication` 防止弹窗关闭触发的 `.active` 立刻重弹；用户点“解锁”或后台往返才再试（`:29, 53, 171, 94`） | PASS（README 未写此细节 → m-7③） |
| 认证中进后台 | `.background` 递增 `authGeneration`、`invalidate`、`isAuthenticating=false`（`:72-77`）；回调因 generation 不匹配丢弃（`:138-141`）；`isInBackground` 下成功也不解锁（`:143-149`）；回前台重新认证 | PASS |
| 设备无密码/生物识别（`canEvaluatePolicy == false`） | 自动解锁 + 中文 `authErrorMessage`（`:129-134, 175-195`）；但主界面无提示，只有设置页（`:77-81`），且开关仍“开” | **M-1（Major）** |
| 设置开/关 | 关：立即解锁、递增 generation、无效化 context（`:209-217`）；开：置锁定并立即认证（`:204-208`）；认证中开关禁用（`SettingsView.swift:70`） | PASS；关闭开关不需再认证 → m-2 |
| “立即锁定” | `lockNow()` 使旧回调失效并锁定（`:221-230`）；`SettingsView.swift:130-149` 调 `lockNow()` + `dismiss` | PASS |
| 回调线程 | 所有 `@Published` 更新走 `onMain`（`:235-241`） | PASS |
| 过期回调 | `authGeneration` + `isAuthenticating`/`suppress` 组合；未发现绕过路径 | PASS |

补充：应用锁不在 `Keychain` 层，设备解锁后 secret 可读；属于功能边界而非缺陷（README:406 已声明）。**未发现通过深链/后台可绕过锁定的路径**：锁定态下 `TokenListView` 不参与渲染（`RootView.swift:14-18`），其 `.onOpenURL` 只存 URL，解锁后才处理（`RootView.swift:22-24`；`TokenListView.swift:86-102`）。

### B-5 遮罩覆盖

- 根：`RootView.swift:21`；添加/编辑：`TokenListView.swift:327,332` + `AddTokenFlowView.swift:114`；分享：`TokenListView.swift:337` + `ShareTokenView.swift:99`（自身，重复覆盖）；设置：`TokenListView.swift:342` + `SettingsView.swift:42`；系统分享内层：`ShareTokenView.swift:100-105`（`ActivityView.privacyShield()`）；扫码页：`ScannerScreen.swift:58`；粘贴页：`LinkImportView.swift:56`。
- 遮罩内容：材质/不透明 + 锁图标 + “Jxx OTP”，忽略安全区、拦截触摸（`PrivacyShield.swift:37-74`）；不读 secret。**PASS**
- 已知/待验证缺口：系统 alert（删除确认含发行方/账户名）、PhotosPicker、UIActivityViewController 内层，以及被 `.inactive` 遮挡瞬间的截图时序；`.privacySensitive` 未覆盖密钥/链接输入框（m-3）。**需真机 + 多任务截图验证**。

### B-6 分享前确认是否真正阻止生成/展示 URI 与二维码

- 初始 `hasConfirmed=false`，`uri`/`qrImage` 均 nil（`ShareTokenView.swift:53-61, 77-85`）；警告页不显示发行方/账户名/URI/二维码（`:118-211`）；只有 `confirmAndContinue()` 才 `prepareShareContent()`（`:535-545, 548-573`），内部再做 `guard hasConfirmed`（`:549`）。复制/分享按钮只在 `contentPage`（`:215-238, 385-439`）且 guard 有值（`:576-598`）。**PASS**
- 警告文案含“密钥/任何人可生成验证码/仅信任的人/勿公开”四项（`:168-174`），按钮“取消”“我已知晓，继续分享”（`:180-211`）；确认后仍有警示（`:356-381, 464`）。**PASS**
- 二维码/链接失败有中文错误与重试；二维码失败仍可复制/分享链接（`:220-229, 302-352, 476-508`）。**PASS**
- token 切换时重置状态（`:106-109, 600-611`）。**PASS**

### B-7 相机权限 / 相册权限

- `NSCameraUsageDescription`、`NSFaceIDUsageDescription` 已配置（`Info.plist:27-30`）；无麦克风/定位/通讯录描述；未用 `PHPhotoLibrary`，`PhotosPicker` 无需 `NSPhotoLibraryUsageDescription`（`PhotoQRCodePicker.swift:1-4,133-148`；`API_NOTES.md:22`）。**PASS**
- 相机状态：无设备 → 中文提示（`QRScannerController.swift:72-78`）；`notDetermined` 请求（`:80-91, 118-131`）；`denied/restricted` 显示“前往系统设置”+ 替代入口（`ScannerScreen.swift:70-83, 136-147, 331-334`）；配置/启动失败中文提示（`QRScannerController.swift:169-215`）；只在 `.qr` 识别、首个结果停 session、主队列回调（`:205-250`）；`onDisappear` 停（`ScannerScreen.swift:50-53`）；`deinit` 兜底（`QRScannerController.swift:43-52`）。**PASS（静态）**
- 相册：`PhotosPicker` 单图 → 后台 data 解码 → `CIDetector`；归一化方向/白底、1600px、原图兜底（`PhotoQRCodePicker.swift:36-106, 162-189`）；错误中文（`:15-26`）。**PASS（静态）**
- 建议：相机页面首次请求权限时，`scenePhase` 进入 `.inactive` 会触发遮罩（符合设计）；真机确认权限弹窗后恢复扫码。

### B-8 URL Scheme 风险

- 注册 `otpauth` + `jxxotp`（`Info.plist:51-73`）；`otpauth` 直接进链接导入、`jxxotp?uri=` 解析后进导入（`TokenListView.swift:467-484`）；不静默保存、不崩溃；未知 scheme 忽略。**功能 PASS**
- 风险：`otpauth` 为通用 scheme，可能被其他验证器占用；任何网页/App 可构造 `otpauth://totp/<可信发行方>:<账户>?secret=<攻击者密钥>` 触发本 App 并**自动跳到预填表单**（`LinkImportView.swift:53-56, 246-252`）——用户若顺手保存，后续验证码会由攻击者控制。需用户点“添加账户”，且仍需“解析并继续”的自动流程已跳过。建议外部深链不自动解析/不自动进表单；`jxxotp` 校验 host；README 补“深链来源不可信”。**Minor（m-4）**
- 另：贴到/输入 `jxxotp://` 到粘贴框不会被识别（`OTPAuthURI.parse` 只接受 `otpauth`）；仅作深链使用。可接受。

### B-9 汇总

secret 未进入 UserDefaults/JSON/日志/错误全文/剪贴板之外的持久化；剪贴板仅显式操作；Keychain 可访问性、service、备份排除符合要求；分享确认门有效；主要缺口是 **M-1 静默降级**、**M-2 元数据可被静默剔除**，以及系统 UI 遮罩/`.privacySensitive` 覆盖的待验证项。

## C. 功能逻辑

### C-1 TOTP 正确性

- 实现：`counter = floor(timestamp / period)`（`TOTPGenerator.swift:141-146`）；8 字节大端（`:164-165`）；HMAC-SHA1/256/512（`:168-175`）；RFC 4226 动态截断（`:177-194`）；6/8 位 mod 与补零（`:192-194`）；`snapshot` 同点算当前/下一个/剩余/进度（`:55-87`）；`verify` ±tolerance、常量时间比较（`:90-123, 197-206`）。
- 独立复核（Python 按同一逻辑实现）：RFC 6238 SHA1 六个向量（T=59/1111111109/1111111111/1234567890/2000000000/20000000000）全部一致；SHA256/SHA512 T=59 一致（46119246/90693936）；RFC 4226 10 个 6 位 HOTP 向量全部一致。命令与输出见附录。**PASS（算法逻辑）**
- 注意：复核是“同构 Python 端口”，不是执行 Swift；且无 Swift 编译/单测。**静态 PASS，运行时未验证**。
- `remainingSeconds` 被 clamp 到 `1...period`（`:71-76`），不会显示 0；边界即换码。`progress` 与倒计时同一 snapshot。**符合契约**。
- Base32：忽略空白/大小写、校验填充与末尾比特、去填充重编码（`Base32.swift:31-77, 113-120`）；`canonicalSecret` 结果无填充大写。逻辑自审通过（无自动化用例）。
- `TOTPGenerator.verify` 未接 UI（README:39 说明）；不属缺陷。

### C-2 OTPAuth 严格校验

- 接受：仅 `otpauth` scheme、`totp` host（大小写不敏感）；`secret` 必须存在且 Base32 可规范化；`algorithm` ∈ SHA1/SHA256/SHA512（大小写不敏感）；`digits` ∈ 6/8；`period` 正整数；缺省 SHA1/6/30；label 缺失/为空 → `missingAccount`；`issuer` 查询参数优先于 label 前缀，否则默认“未命名服务”（`OTPAuthURI.swift:86-173`）。**PASS**
- 构建：issuer/account 严格 percent-encode 后用未编码 `:` 连接；携带 `secret/issuer/algorithm/digits/period`（`:226-267`）。**PASS**
- 可改进/边界：无长度上限（m-5）；`secret` 中空白会被接受（`Base32` 忽略空白，便于用户粘贴，属于有意宽容）；重复参数取第一个（`:175-185`）；`period` 值可为极大 Int；`issuer` 查询值优先可能覆盖标签中的发行方，属常规实现。无功能性错误发现。

### C-3 重复提示（添加 vs 编辑）

- 判定：issuer+account 去首尾空白、大小写不敏感；`excluding` 排除自身（`TokenStore.swift:122-132`）。
- 添加：重复 → 弹窗“账户已存在”，可选“仍然添加”继续（`TokenFormView.swift:61-70, 518-530, 537-541`；`tokenStore.add` 允许重复）。**PASS**
- 编辑：重复 → 表单错误 + alert，阻止保存（`:519-524`）。**PASS**
- `TokenFormView` 编辑时以 `editingToken.secret` 校验，不信任界面 secret（`:499-502`）。**PASS（防误改）**

### C-4 排序 / 搜索 / 删除 / 编辑

- 搜索：issuer/account，`localizedCaseInsensitiveContains`，不搜 secret（`TokenListView.swift:397-405`）；`.searchable` prompt 正确（`:60`）。**PASS**
- 排序：`.issuer` 本地化不区分大小写，tie-break account/createdAt/id；`.createdAt` 升序（`TokenStore.swift:239-277`）；菜单 3 项（`TokenListView.swift:278-304`）；排序持久化 sortOrder，失败回滚（`:270-276`）。**PASS**
- 拖动：`onMove` + 自定义 `moveElements` 与 SwiftUI 语义对齐（`TokenStore.swift:216-236, 316-334`）；搜索中禁用移动（`TokenListView.swift:423-431`）；进入编辑即退出搜索（`:89-94, 409-414`）；“完成”退出。**PASS（静态）**
- 删除：二次确认 alert 明示“密钥会从 Keychain 移除且无法恢复”（`TokenListView.swift:66-73`）；失败提示（`:496-510`）。**PASS**
- 编辑：`AddTokenFlowView(editingToken:)` 直接进表单、secret 不显示且不可改（`AddTokenFlowView.swift:66-67`；`TokenFormView.swift:187-204`）；保留 id/createdAt/sortOrder（`:544-556`）；`tokenStore.update` 只改元数据（`TokenStore.swift:169-185`）。**PASS**
- 加载异常：`tokens.json` 损坏 → `loadWarning` 中文 alert（`TokenStore.swift:75-84`；`TokenListView.swift:74-80, 361-370`）；缺失 secret 跳过并提示（`TokenStore.swift:88-112`）。**提示文案/数据保留问题见 M-2**。

### C-5 深链

- Root `.onOpenURL` 接收（`RootView.swift:22-24`）→ `TokenListView` 的 `.task`/`.onChange` 处理并置 nil（`:86-88, 100-102, 460-465`）。
- `otpauth` → `AddEntryMode.link(prefill: url.absoluteString)`（`:469-471`）；`jxxotp` → 取 `uri` query，缺则中文 Toast（`:472-479`）；其他忽略（`:480-483`）。
- 乱序/失败：链接解析失败在导入页显示具体中文错误并保留文本（`LinkImportView.swift:255-268`）；不静默保存。**PASS**
- 锁定态：URL 暂存于 Root，解锁后 TokenListView 出现时 `.task` 处理。**PASS**
- 风险：见 m-4（自动进表单/无 host 校验/来源不可信）。

### C-6 相册 / 相机

- 相册：`PhotosPicker` 只在扫码页底部（`ScannerScreen.swift:259-271`），相机不可用时仍可用；识别成功 `process` 与扫码共用解析（`:337-352`）；失败中文提示。**PASS（静态）**
- 相机：见 B-7；权限被拒/受限/无相机均有替代路径，不崩溃。**PASS（静态）**。真机横屏预览方向问题见 `API_NOTES.md:379`（体验，非阻断）。

### C-7 倒计时 / 下一码

- 同一 `TOTPSnapshot` 驱动当前码、下一码、倒计时环与数字（`TokenCardView.swift:214-316`）；`nextCode = hotp(counter+1)`（`TOTPGenerator.swift:65-68`）；0.1s `TimelineView` 刷新；不跨 token 共享。**PASS**
- 8 位分组 `1234 5678`、6 位 `123 456`（`TokenCardView.swift:38-48`）；复制传原始未分组码（`:237-263`）。**PASS**

### C-8 复制不复制下一码

- 下一码仅 `Text` + 可访问性标签，不是按钮（`TokenCardView.swift:265-289`）；唯一复制路径 = 当前码按钮（`:237-263`）→ `TokenListView.copyCode`（`:488-494`）→ `Clipboard.copy(currentCode)`。**PASS**

### C-9 重启保留与一致性

- 首次启动无文件 → 空列表（`TokenStore.swift:68-73`）；之后 `tokens.json` + Keychain 重建（`:86-113`）；排序按 sortOrder/createdAt/id（`:101-105`）。**PASS**
- 写一致性：见 B-2；`add` 回滚 Keychain、`delete` 写回密钥、`move/sort` 失败回滚内存。**PASS（有 m-1/M-2）**

## D. 需求 / 文档一致性

已核对一致项：命名（README:11-20 vs `project.yml:1,19,30,39`、`Info.plist:7-8`）；产物名/Artifact/保留 30 天（README:267 vs workflow:72,88-89）；Windows 10 → Actions → Sideloadly/AltStore → 7 天（README:196-338 与 workflow 步骤一致；Actions 触发为 `push` + `workflow_dispatch`（workflow:3-5 vs README:258-259））；修改位置表（README:340-360）与文件现状基本一致（Bundle ID→Keychain service 自动跟随、`CFBundleIdentifier` 用变量、`PRODUCT_NAME`/路径关系、URL Scheme 在 `routeIncoming`）。无可执行步骤与文件不符的硬错误。

**README 错误/过期清单**：

1. `README:180`：“自动解锁并给出中文说明”——主界面无提示，仅在设置页，且开关仍显示开启（M-1）。
2. `README:176`：`.active` 自动认证未说明取消后 `suppressAutoAuthentication` 抑制重弹；实际需点“解锁”或后台往返（`AppLockController.swift:29, 53, 171`）。
3. `README:78-135` 文件树：新增 `docs/QA_REVIEW.md` 未列入；`README:87` “API_NOTES.md（如存在）”应为已存在；`README` 应把 QA 报告纳入 `docs/`。
4. `README:29` “可复现构建”用词过强（当前仅工程生成可重复，未做 bit-for-bit 复现）。
5. `README:353` 说 `.gitignore` 同步产物名/Artifact 名，实际 `.gitignore` 只有 `JxxOTP-unsigned.ipa`（无 `JxxOTP-unsigned` Artifact 名）。
6. `README:346-353` 改名清单未列 `AppConfig.keychainService` 兜底串、`Info.plist` 内 URL `CFBundleURLName` 之外无遗漏；若改源码目录名，还隐含 `project.yml:31 INFOPLIST_FILE`；建议补“搜索全仓 `JxxOTP`/`com.jxx.jxxotp`”。
7. `README:373` 模拟器运行依赖 Xcode 选择模拟器；`ASSETCATALOG`/Info.plist 合并需首次构建确认（属 B-1）。
8. `README` 未提 `.privacySensitive` 不覆盖的输入框、未提深链自动进表单（m-3/m-4）；`README:187` 已诚实说明截图不拦截（无需改）。
9. `README:39` “±30 秒”仅对默认 period=30 成立（已限定“默认”，可保留；建议改为“±1 个时间步长”）。

**docs/API_NOTES.md 过期/不一致**（详见 m-8）：`:56` 主线程断言错误；`:107` 引用当前不存在的 `.biometryDisallowed` 处理；`:551` `#Preview` 列表不全。`API_NOTES.md:3` 已声明“未实际编译”，与本次结论一致。`docs/CONTRACT.md` 为接口契约，实现基本遵循（新增 `suppressAutoAuthentication`/`authGeneration` 属契约要求的增强或等价实现；`ShareTokenView` 额外展示链接文本但仍在确认后）。

**契约偏差/实现细节**（不构成失败）：
- `TokenListView` 用 `@Binding incomingURL` + `.onChange/.task` 处理（契约建议一致）。
- `ShareTokenView` 把 URI 文本放在内容页显示并允许选中（确认后才显示；契约允许）。
- `AppConfig.projectName` 未被使用（m-10）。
- `PhotoQRCodePicker` 为可选实现，已完成；相册入口仅在扫码页（契约允许）。

## E. 缺口 / 过度实现 / 改进优先级

**P0（验收前必须）**
1. **B-1**：在 macOS/CI 生成工程并构建，下载 IPA；核对 Info.plist 实际值（显示名、Bundle ID、版本）、图标/AccentColor、Scheme；iOS 17 真机（至少 1 台）跑通：启动 → Face ID/设备密码 → 列表 → 四类添加（扫码/相册/粘贴/手动）→ 当前码/下一码/倒计时 → 复制 → 分享警告与二维码 → 系统分享 → 应用锁开关/立即锁定/取消/无密码设备/取消后回前台 → 后台切换器截图 → 删除/编辑/重复/排序/搜索/深链。
2. **M-1**：加主界面可见的“应用锁当前不可用”警告与恢复引导；修 README。
3. **M-2**：Keychain 读取错误分类处理 + 元数据保留/备份，修正提示文案。

**P1（发布前建议）**
4. 真机验证 B-5 列表中的系统 UI 遮罩与 `.privacySensitive`（系统分享面板、PhotosPicker、删除 alert、iPad popover、屏幕录制）。
5. 加最小 XCTest/CI 校验（RFC 6238/4226、Base32、OTPAuth 解析边界、duplicate、TokenStore 回滚）；或在 README 记录手工验收脚本。
6. 关闭应用锁前要求认证、可选空闲超时（m-2）。
7. 深链不自动进表单、`jxxotp` 校验 host、README 补钓鱼风险（m-4）。
8. 导入字段长度上限（m-5）。

**P2（加固）**
9. `Clipboard` 用 `setItems` + `localOnly` + `expirationDate`（尤其 URI）；修复粘贴被拒文案（m-6）。
10. 密钥/链接输入加 `.privacySensitive`；考虑密钥显示态用安全字段（m-3/m-11）。
11. 记录回滚失败而非静默 `try?`（m-1）。
12. 文档：m-7/m-8 全部修正；README 文件树加入 QA_REVIEW。
13. 元数据备份排除时序（先建目录/设置再写文件）。

**P3（清理）**
14. 删除或标注未使用 API（`AppConfig.projectName`、`Base32.isValid`、`OTPAuthURI.parse(url:)`）；`TOTPGenerator.verify` 明确为待接接口（m-10）。
15. 去除 `README:29` “可复现”表述或加复现说明；更新 `#Preview` 清单。
16. 可选：把 `scripts/generate_icon.py` 的依赖与用法写清（README 已提 Pillow）。

**过度实现评估**：无越界功能（无 Widget/推送/iCloud/导出/主题/多选/HOTP/自动复制下一码/自动读剪贴板/截图拦截）；`TOTPGenerator.verify` 与 `AppConfig.projectName` 属预留/未用。`PhotoQRCodePicker` 的归一化重绘、分享页的双层遮罩/失败降级属于合理健壮性投入。

## 附录：关键复核命令与输出

- 依赖/网络/日志检索（`import` 汇总）：`AVFoundation/CoreImage/CryptoKit/Foundation/LocalAuthentication/PhotosUI/Security/SwiftUI/UIKit`，无第三方；`URLSession|NWConnection|Network\.|WKWebView|StoreKit|CloudKit|NSUserTracking|TODO|FIXME` 无命中（`iCloud` 仅注释/文案）。
- 文件清单：无 `*.entitlements`、`*.mobileprovision`、`*.xcodeproj`；无 `.git`（可作为“未提交仓库”核对）。
- `privacySensitive` 实际使用 7 处：`ShareTokenView.swift:286,462`；`TokenCardView.swift:84,247,259,283,288`。
- `privacyShield()` 调用：`RootView.swift:21`；`TokenListView.swift:327,332,337,342`；`ShareTokenView.swift:99,104`；`AddTokenFlowView.swift:114`；`LinkImportView.swift:56`；`ScannerScreen.swift:58`；`SettingsView.swift:42`；定义 `PrivacyShield.swift:9`。
- TOTP 独立复核（Python，按 `TOTPGenerator.swift` 同构逻辑）：
  - `RFC6238 SHA1 t=59/1111111109/1111111111/1234567890/2000000000/20000000000`：`94287082 / 07081804 / 14050471 / 89005924 / 69279037 / 65353130` 全部一致；
  - `RFC6238 SHA256/SHA512 t=59`：`46119246 / 90693936` 一致；
  - `RFC4226 HOTP 6-digit 0..9`：全部一致；
  - 6 位与 8 位尾数一致（`755224`）。
- 限制：以上不含 Swift 编译/运行；未在 iOS 17 真机或模拟器实测；未触发 GitHub Actions。

---

**签收建议**：代码静态质量较好，安全主干（Keychain/分享确认/遮罩/权限）实现完整；**在 B-1 构建与真机冒烟完成、M-1/M-2 修复前不建议签收**。预留给 lead 的下一次构建记录应附：Actions run 链接、`JxxOTP-unsigned.ipa` 的 `Info.plist` 抽查、iOS 17 真机验证清单结果、M-1/M-2 的修复提交。

---

## 附：lead 收尾修复记录（2026-12-17，审查后）

> 以下为审查完成后的实际修复，供后续复核；本报告以上正文保留审查时快照。

- **M-1 已修复**：`AppLockController.dismissUnavailableWarning()` + `TokenListView` 增加 `AppLockUnavailableBanner`（`contentView` 顶部 `safeAreaInset`）：当 `appLock.isEnabled && !isLocked && authErrorMessage != nil` 时，主列表顶部常驻显示“应用锁当前未生效”警告条、说明、`去设置` 与 `知道了`；设置页原有提示保留。README 设计/限制/验收描述已同步。
- **M-2 已修复**：`TokenStore` 区分 Keychain `nil`（明确未找到）与抛错（暂时不可读）：抛错条目的 `TokenMetadata` 存入 `preservedMetadata`，后续 `persistMetadata` 一并写回，避免被当前可见列表覆盖丢失；新增 `tokens.json.bak` 写前备份、主文件损坏/缺失时从备份恢复、损坏主文件另存 `tokens.json.corrupt`；`loadWarning` 分项说明并修正损坏提示文案。README 已同步。
- **已处理的 Minor**：`Clipboard` 改为 `setItems` + `localOnly` + 300 秒过期（README 同步）；`TokenListView` 深链 `jxxotp` 增加 `host == import` 校验并更新 README 钓鱼风险；密钥输入框与链接输入框增加 `.privacySensitive()`；`AddTokenFlowView` 补 `import UIKit`；`Info.plist` 补 `CFBundleIconName`、`NSPhotoLibraryAddUsageDescription`（分享图片存相册所需的按需权限说明）；`.gitignore` 补 `__pycache__/`、`*.pyc`；`QRCodeService` 改为原生分辨率后最近邻放大；`API_NOTES.md` 的 3 处过期描述已修正；README 的构建/命名/文件树/取消后抑制重弹等描述已更新。
- **仍未完成（需环境）**：B-1 的 macOS 构建 / Actions run / iOS 17 真机冒烟；m-2（关闭应用锁前再认证 / 空闲超时）、m-5（长度上限）、m-9（XCTest/CI 测试）、m-11（密钥显示态安全输入）为可选加固，未在本轮实现；系统级 UI 切换器遮罩、Face ID/相机/相册真机时序仍需真机确认。
