# Jxx OTP · 独立静态编译审查（QA_COMPILE）

> 审查时间：2026-12-17。审查人：qa-compile（独立只读审查，未修改任何源码/配置；本文件是唯一写入）。
> 依据：`docs/API_NOTES.md`、`docs/CONTRACT.md`、`project.yml`、`JxxOTP/Support/Info.plist`、`Assets.xcassets`、`.github/workflows/build-unsigned-ipa.yml`，以及磁盘最新版全部 29 个 `JxxOTP/**/*.swift`（已 glob 全量列出并逐个通读；`AddTokenFlowView.swift` 202 行、`ScannerScreen.swift` 448 行、`TokenListView.swift` 647 行、`ShareTokenView.swift` 706 行、`TokenFormView.swift` 618 行，与任务给的行数一致）。
> 环境：Windows，无 Swift/Xcode 编译器；以下为逐文件“像编译器一样”的静态核验。**未实际运行 `xcodegen`/`xcodebuild`。**

---

## 1. 结论

**静态审查未发现会导致 `xcodebuild` 失败的 Blocker 或确认的 Major。代码可以进入首次 `xcodegen generate` + `xcodebuild` 验证。**

- 29 个 Swift 文件的跨文件签名、类型、参数标签、访问控制、ViewBuilder/结果构建器、iOS 17 可用性、Swift 5（`SWIFT_VERSION=5.0`、`SWIFT_STRICT_CONCURRENCY=minimal`）并发模型均一致；未发现重复类型名/枚举 case 冲突、缺失 import、私有类型跨文件使用、`private` 成员越界访问。
- 关键接口已逐个对齐：`AddTokenFlowView(mode:editingToken:)` ↔ `TokenListView.swift:326/331`、`TokenFormView(initialDraft:editingToken:sourceHint:onSaved:)` ↔ `AddTokenFlowView.swift:147-154`、`ScannerScreen(onParsed:onManualEntry:onLinkEntry:)` ↔ `AddTokenFlowView.swift:123-135`、`LinkImportView(prefill:onParsed:onManualEntry:)` ↔ `AddTokenFlowView.swift:137-145`、`PhotoQRCodePicker(onCode:onError:label:)` ↔ `ScannerScreen.swift:260-269`、`TokenCardView(token:onCopy:onEdit:onShare:onDelete:)` ↔ `TokenListView.swift:202-216`、`ShareTokenView(token:)`、`SettingsView()`、`ActivityView(activityItems:onComplete:)`。
- 其余仅剩“环境/工具链类”与“运行时行为类”不确定项（见 §4），均不阻断编译，且都给了降级改法。

**给 lead 的一句话**：不需要为“能不能编译”改任何源码；请直接跑 CI（`xcodegen generate` → `xcodebuild -list` → `xcodebuild ... CODE_SIGNING_ALLOWED=NO`），首次失败若发生，最可能出在 XcodeGen 的 `developmentLanguage`（§4.1）或我无法在本机验证的 SDK 标注差异，而不是业务代码。

---

## 2. Blocker 列表

**无。** 未发现任何“必然或高概率导致 `xcodebuild` 失败”的静态问题。

以下为审查中重点怀疑、但**确认不会编译失败**的项（逐条排除，避免重复怀疑）：

| 怀疑点 | 位置 | 结论 |
|---|---|---|
| `withAnimation { do { try ... } catch { failure = error } }`：闭包内 `try` 是否要求 `withAnimation` 可抛出 | `TokenListView.swift:435-441`、`:498-504` | **不是错误**。`withAnimation(_:_:)` 是 `rethrows`，且 `try` 已在闭包内被 `do/catch` 消化，闭包不抛出；`failure` 在非逃逸闭包内赋值合法。`API_NOTES.md` 已确认。 |
| `Task.sleep(nanoseconds:)` 只是 `async throws` | `TokenListView.swift:521`、`:534`；`ShareTokenView.swift:584` | **不是错误**。已用 `try? await`。`duration` 为 `UInt64`（`TokenListView.swift:519`），类型匹配。 |
| `PhotosPickerItem` 不可 `Equatable` 会导致 `.task(id:)` 失败 | `PhotoQRCodePicker.swift:145` | **不是错误**。`PhotosPickerItem` 官方实现 `Equatable`（`API_NOTES.md` §3.1 已核验）；`selectedItem` 为 `PhotosPickerItem?`，Optional 的 `Equatable` 成立。 |
| `.fill(.ultraThinMaterial)` / `.fill(.thinMaterial)` | `TokenCardView.swift:183`、`TokenListView.swift:611`、`ScannerScreen.swift:302/314/325`、`ShareTokenView.swift:651/701`、`PrivacyShield.swift:69`、`SettingsView.swift:287` 等 | **合法**。`Material: ShapeStyle`；`Shape.fill(_:style:)` 接受 `ShapeStyle`。 |
| `Color(uiColor: .systemGroupedBackground)` 所在文件只 `import SwiftUI` | `AddTokenFlowView.swift:1`、`:113` | **预计可编译**（`Color.init(uiColor:)` 声明于 SwiftUI，隐式成员解析用参数类型 `UIColor`，无需显式 import UIKit）。见 §4.2 的兜底改法（低风险，不确定项）。 |
| `.toolbar { if cond { ToolbarItem { ... } } }`（不带 else 的条件工具栏） | `ShareTokenView.swift:89-96`；`AddTokenFlowView.swift:102-110` | **合法**。`ToolbarContentBuilder` 提供 `buildOptional`/`buildEither`（已核对 SwiftUI 接口文档，`ToolbarContentBuilder.buildOptional(_:)` 存在，`buildEither` 可见于 Apple 文档）；部署目标 iOS 17.0。 |
| 结构体有 `private` 的 `@Environment`/`@ScaledMetric`/`@State` 属性，成员初始化器会不会变成 private，导致跨文件 `TokenCardView(token:...)`/`TokenListView(incomingURL:)`/`ScannerScreen(onParsed:...)` 不可用 | `TokenCardView.swift:61-62`、`TokenListView.swift:43-53`、`ScannerScreen.swift:16-26` | **不会**。带默认值/包装器默认初始化的存储属性不进入成员初始化器参数，其访问级别不影响成员初始化器；`TokenListView` 的成员初始化器仅为 `init(incomingURL: Binding<URL?>)`，`RootView.swift:17` 的 `TokenListView(incomingURL: $incomingURL)` 合法。 |
| `NSError?` 转 `LAError` 的 `as?` | `AppLockController.swift:247` | **合法**。`LAError` 为 `_BridgedStoredNSError` 桥接结构体，`NSError as? LAError` 是受支持的条件桥接转换（与 `error as? LAError` 同理，`:254` 也对）。 |
| `@MainActor` 的 `handleSelection()` 从 `.task(id:)` 调用 / 在 `@MainActor` 上下文里 `await` 非隔离 async `recognizeQRCode` | `PhotoQRCodePicker.swift:145-147`、`:152-175`、`:178-189` | **合法**（Swift 5 模式）。`.task` 闭包是 async、可 `await` `@MainActor` 方法；非隔离 async 方法可从任意 actor 调用。仅在未来切 Swift 6 严格并发时需调整。 |
| `withCheckedThrowingContinuation` 的 `continuation` 被 `DispatchQueue.global().async` 逃逸捕获 | `PhotoQRCodePicker.swift:179-189` | **合法**。`CheckedContinuation` 设计为可逃逸 resume；`continuation: CheckedContinuation<String, Error>` 显式标注使 `T=String` 推断明确。 |
| `withUnsafeBytes(of: &bigEndian) { Data($0) }` / `HMAC<Insecure.SHA1>` / `SymmetricKey(data:)` | `TOTPGenerator.swift:165`、`:170-174`、`:135` | **合法**。`UnsafeRawBufferPointer` 可构造 `Data`；`CryptoKit` 提供 `Insecure.SHA1`、`HMAC`、`SymmetricKey(data:)`（`Data: ContiguousBytes`）；文件已 `import CryptoKit`（`:2`）。 |
| `String(format: "%0\(digits)d", value)` | `TOTPGenerator.swift:194` | **可编译**。`Foundation` 已导入，`value` 为 `Int`（`CVarArg`）；格式化宽度 6/8，值域 < 10^8，无溢出。 |
| `Data.write(to:options: [.atomic, .completeFileProtection])` | `TokenStore.swift:298` | **合法**。两个均为 `Data.WritingOptions`，可组合。 |
| `URLComponents.percentEncodedPath` 赋值 / 读取 | `OTPAuthURI.swift:256`、`:103` | **合法**。`percentEncodedPath: String` 可读写（iOS 7+）；`URLQueryItem` 负责 query 编码。 |
| `Array.moveElements(fromOffsets:toOffset:)` 是否依赖 SwiftUI 的 `move(fromOffsets:toOffset:)` | `TokenStore.swift:219`、`:316-334` | **合法**。`moveElements` 是本文件 `private extension Array where Element == Token` 自定义方法（注意名字不同，不复用 SwiftUI 扩展），`IndexSet` 由 `Foundation` 提供（`TokenStore.swift:2`）。 |
| `KeychainStore` 中 `errSecDecode`、`errSecMissingEntitlement` 等常量 | `KeychainStore.swift:23-38` | **存在**（`Security` 模块：`errSecDecode = -26275`、`errSecMissingEntitlement = -34018`）。`import Security`（`:2`）；`kSec* as String` 桥接、`[String: Any] as CFDictionary`、`SecItemCopyMatching(query, &result)`（`result: CFTypeRef?`）均为标准写法。 |
| `@ViewBuilder private func section<Content: View>(..., @ViewBuilder content: () -> Content) -> some View` | `TokenFormView.swift:434-454` | **合法**。结果构建器可标注在返回 `some View` 的函数上；函数体是单一 `VStack` 表达式；`section("密钥") { if ... else ... }` 的 `@ViewBuilder` 闭包返回 `_ConditionalContent`，`Content` 推断正常。 |
| `@ToolbarContentBuilder private var toolbarContent: some ToolbarContent` 内含 `if/else` 与嵌套 `if` | `TokenListView.swift:224-249` | **合法**。iOS 16+ `ToolbarContentBuilder` 支持 `buildEither`/`buildOptional`/`buildBlock`，部署目标 17.0。 |
| `@ViewBuilder private var content: some View { switch stage { ... } }`、`TokenCardView.body` 内 `switch state`（`TokenCardView.swift:202-209`） | `AddTokenFlowView.swift:119-157`、`TokenCardView.swift:64-85` | **合法**。`View.body` 自带 `@ViewBuilder`；`switch` 在结果构建器中生成 `_ConditionalContent`。 |
| `if let x { ... }` 简写、`if let toast`、`if let qrImage`、`if let uri` | `TokenListView.swift:310`、`TokenFormView.swift:359`、`ShareTokenView.swift:267/226/577` | **合法**（Swift 5.7+ 简写；Xcode 16 的 Swift 5.10 编译器支持）。**无版本问题**。 |

---

## 3. Major 列表

**无确认项。** 本次没有发现“高概率编译失败”的问题。

（为避免误导：以下曾作为候选，但均已在上表逐条排除，不应再作为 Major 上报：`withAnimation` rethrows、`ToolbarContentBuilder` 条件分支、`private` 属性下的成员初始化器、`NSError → LAError`、`Color(uiColor:)` 的 import、`@MainActor` + `.task(id:)`、`PhotosPickerItem: Equatable`。）

---

## 4. Minor / 需首次构建或真机确认（均不阻断编译）

### 4.1 `project.yml:7` `developmentLanguage: zh-Hans`（XcodeGen 层，非 Swift 编译）
`project.yml` 第 7 行 `developmentLanguage: zh-Hans`。XcodeGen 该选项长期存在，与 `Info.plist` 第 5-6 行 `CFBundleDevelopmentRegion = zh-Hans` 一致；但 `API_NOTES.md` §6.1 标为“中置信度”。**若 `xcodegen generate` 报错**：删掉该行或改 `developmentLanguage: en`，再把 `Info.plist` 的 `CFBundleDevelopmentRegion` 改成 `en`（纯 runbook 改法，不影响 Swift 编译）。**建议**：首次 CI 失败时先看这一步。

### 4.2 `AddTokenFlowView.swift:113` 仅 `import SwiftUI` 却用 `Color(uiColor: .systemGroupedBackground)`（低风险，需首构建确认）
本文件是仓库中唯一用 `Color(uiColor:)` 却没有 `import UIKit` 的文件（其余 `TokenFormView`/`ScannerScreen`/`TokenListView`/`SettingsView`/`LockScreenView`/`ShareTokenView`/`LinkImportView`/`PrivacyShield`/`ToastView`/`AppBackgroundView`/`TokenCardView` 均显式 `import UIKit`；`AddTokenFlowView.swift:113`、`:201`）。预计可编译（见 §2 表）。**若首构建报 ‘cannot find UIColor in scope’ / ‘cannot find type UIColor’**：在 `AddTokenFlowView.swift:1` 后加一行 `import UIKit`（不改变任何行为）。这只是兜底，不代表当前必然失败。

### 4.3 `TokenListView.swift:66/74/81` 同一视图链上连续 3 个 `.alert(...)`
三处 `.alert` 依次挂在同一 `contentView` 链上：删除确认（`:66`）、加载警告（`:74`，getter 里用 `presentedSheet == nil` 互斥）、操作失败（`:81`）。iOS 17 支持同一视图多个 alert，代码也用 `presenting:` + 计算 Binding 做了互斥；但“同一时刻只呈现一个 alert”的优先级属于运行时行为（尤其删除确认与 `presentError` 的 400ms 延迟竞态，`:531-537`）。**非编译错误**；若真机发现删除确认/加载警告不弹，改为单一 `@State var activeAlert: Identifiable` + `.alert(item:)`。由 QA_REVIEW 跟踪即可。

### 4.4 Swift 5 + `SWIFT_STRICT_CONCURRENCY=minimal` 下的非 `Sendable` 捕获（当前只会有告警/不诊断；**不要**提高并发等级）
- `QRScannerController.swift:43-52`（`deinit` 捕获 `AVCaptureSession`）、`:96-101`、`:149-166`、`:244-249`：`sessionQueue.async` / `@Sendable` 闭包捕获非 `Sendable` 的 `self`/`session`；`metadataOutput(_:didOutput:from:)`（`:220-241`）与 `AVAudio…` 无关，但其回调队列为 `.main`。
- `AppLockController.swift:121-134`：`evaluatePolicy` 的 `@Sendable` 回调内捕获 `generation`、`error`（`Error?`）并在 `onMain` 中再捕获 `strongSelf`。`API_NOTES.md` §1.4/§8 明确：`minimal` 下不报错。
- `PhotoQRCodePicker.swift:178-189`：`withCheckedThrowingContinuation` 的 `continuation` 在 `DispatchQueue.global().async` 中 resume。
- `TokenListView.swift:520-528`、`:533-536`；`ShareTokenView.swift:583-587`：`Task { @MainActor in }` 捕获 `self`（值类型 View，含 `@State`）。
**结论**：当前配置（`project.yml:11-12` `SWIFT_VERSION: "5.0"`、`SWIFT_STRICT_CONCURRENCY: minimal`）下这些是合法/至多告警；**不要在未做并发改造前把 `SWIFT_STRICT_CONCURRENCY` 提到 `targeted`/`complete` 或切 `SWIFT_VERSION: 6.0`**，否则上述处可能升级为错误。这是唯一需要 lead 记住的“不要动”的配置红线。

### 4.5 `Info.plist` 未显式写 `CFBundleIconName` / `CFBundleIcons`
`JxxOTP/Support/Info.plist`（75 行）没有 `CFBundleIconName`；`project.yml:33` 设了 `ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon`。新版 Xcode 构建系统会把 `actool` 的 partial Info.plist（含 `CFBundleIconName`）合并进产物 Info.plist，通常无需手写。已核对 `JxxOTP/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json` 的 18 个条目与磁盘 PNG 一一对应，实际像素尺寸全部匹配（如 1024x1024、180x180、167x167、152x152、120x120、87x87、80x80、76x76、60x60、58x58、40x40、29x29、20x20），且全部为 PNG colorType=2（RGB，无 alpha 通道）→ `actool` 不会因 alpha/尺寸报错。**若**首次产物中 `CFBundleIconName` 缺失导致图标不显示，再在 Info.plist 补 `<key>CFBundleIconName</key><string>AppIcon</string>`。非编译问题。

### 4.6 `project.yml` / CI 路径核对（静态一致，需 macOS 确认）
- `project.yml`: `sources[0].path: JxxOTP` + `excludes: ["Support/Info.plist"]`（`:23-26`）、`INFOPLIST_FILE: JxxOTP/Support/Info.plist`（`:31`）、`GENERATE_INFOPLIST_FILE: NO`（`:32`）与物理文件 `JxxOTP/Support/Info.plist` 存在、且 Info.plist 未被 `INFOPLIST_FILE` 以外的逻辑引用 → 不会出现“Info.plist 既作资源又被复制”的冲突。`excludes` 的相对路径是相对 `path`（`JxxOTP`）的 `Support/Info.plist`，正确。
- `schemes.JxxOTP` 显式声明（`:39-51`），CI 用 `-scheme JxxOTP`（`.github/workflows/build-unsigned-ipa.yml:46`）— 不依赖 Xcode 自动建 scheme。
- 产物路径 `Release-iphoneos/JxxOTP.app`（workflow `:60`）与 `-configuration Release -sdk iphoneos -derivedDataPath "$DERIVED_DATA"`（`:47-50`）一致；`Payload/JxxOTP.app` + `zip -qry`（`:69-72`）与 `upload-artifact`（`:85-90`）自洽；`PlistBuddy` 读的 4 个 key 在 Info.plist 中均有（`CFBundleDisplayName` `:7-8`、`CFBundleIdentifier` `:11-12`、`CFBundleShortVersionString` `:19-20`、`CFBundleVersion` `:21-22`）。
- `macos-15` runner 的 Xcode 16 可构建 iOS 17 deployment target（`API_NOTES.md` §7.3）；`brew install xcodegen` 可行。**需首次 CI 实际确认**，本地无法验证。

### 4.7 与编译无关、但首次真机/运行时才可确认的观察（仅提示，不改代码）
- `Next` 码倒计时同源：`TOTPGenerator.snapshot`（`:55-87`）与 `TokenCardView`（`:68-74`）同用 `context.date`，无编译问题。
- `TokenListView.swift:178` `.environment(\.editMode, $editMode)` + `ForEach.onMove`（`:169-174`）：`EditMode` 激活时才显示拖动手柄，属运行时行为；`onMove` 闭包签名 `(IndexSet, Int) -> Void` 与 `moveTokens(from:to:)`（`:423`）一致。
- `AppLockController.swift:29` 新增的 `suppressAutoAuthentication` 是 `private`，全仓库仅在本文件 5 处使用（`:29/53/65/94/171`）；已 grep 确认**没有**任何 View 引用该字段，不存在“新字段跨文件访问 private”的错误。
- `PhotoQRCodePicker.swift` 未使用 `NSPhotoLibraryUsageDescription`（`Info.plist` 也没有）——`PhotosPicker` 是 PHPicker，正确，不是缺失。

---

## 5. 已核对无问题的关键点（防止 lead 重复怀疑）

### 5.1 跨文件符号/签名核对（grep 全量 + 人工比对）
- `appLock.*` 全部命中 `AppLockController` 的公开成员：`authenticate`、`authenticateIfNeeded`、`authErrorMessage`、`handleScenePhase`、`isAuthenticating`、`isEnabled`、`isLocked`、`isObscured`、`lockNow`、`setEnabled`（`AppLockController.swift:13-18`、`:48`、`:85`、`:93`、`:200`、`:221`）。
- `tokenStore.*` 全部命中 `TokenStore`：`add`（`:138`）、`update`（`:169`）、`delete(id:)`（`:188`）、`duplicateToken(issuer:account:excluding:)`（`:122`）、`move(fromOffsets:toOffset:)`（`:216`）、`sort(by:)`（`:239`）、`clearLoadWarning()`（`:115`）、`loadWarning`（`:42`）、`tokens`（`:40`）。`TokenFormView.swift:512-516` 的参数标签与 `:122` 完全一致（`issuer:account:excluding:`）。
- `controller.*`（`ScannerScreen.swift`）全部命中 `QRScannerController`：`state`（`:32`）、`session`（`:29`）、`onCode`（`:35`）、`isAwaitingRetry`（`:58-60`）、`start()`（`:64`）、`stop()`（`:95`）、`resetForNewScan()`（`:105`）。`CameraState` 的 6 个 case（`:9-16`）与 `ScannerScreen.swift:65-91` 的 `switch` 穷尽匹配；`== .ready`/`== .requesting` 依赖 `CameraState: Equatable`（`:9`）。
- `AddTokenFlowView`：`AddEntryMode`（`:6-10`）与契约一致；`init(mode: AddEntryMode = .manual, editingToken: Token? = nil)`（`:60`）与 `TokenListView.swift:326/331` 的两种调用（`mode:`、`editingToken:`）都兼容；`editingToken` 非 nil 时初始 stage 为 `.form`（`:66-68`），`TokenFormView` 的 `editingToken` 由 `AddTokenFlowView.swift:149` 透传。
- `TokenFormView`：`TokenDraft.validated()`（`TokenDraft.swift:75-101`）、`ValidatedTokenInput` 字段顺序（`TokenDraft.swift:41-48`）、`Token` 初始化器的参数顺序（`Token.swift:16-26`）与 `TokenFormView.swift:544-569` 的 `makeToken` 完全一致（`id/issuer/account/secret/algorithm/digits/period/createdAt/sortOrder`）；`editingToken` 分支保留 `secret` 用 `editingToken.secret`（`:501`、`:550`），与契约“编辑不改 Keychain”一致。
- `ShareTokenView`：`OTPAuthURI.build(for:)`（`OTPAuthURI.swift:215`）、`QRCodeService.generate(from:)`（`QRCodeService.swift:50`）、`QRCodeError`（`QRCodeService.swift:7`）、`OTPAuthURIError`（`OTPAuthURI.swift:3`）均存在；`Clipboard.copy`（`Clipboard.swift:5`）；`ShareActivityPayload` 为同文件 `private`、`ActivityView(activityItems:onComplete:)`（`ActivityView.swift:27`）标签匹配；`ShareCardBackground(cornerRadius:)`/`ShareCardBackground()`、`WarningPointRow(symbol:text:)`、`ShareBottomBarBackground()` 均为同文件 `private struct` 的成员初始化器，不存在跨文件访问。
- `ToastMessage(_:style:)`（`ToastView.swift:19`）与 `ToastView(message:)`（`:51-52`）：`TokenListView.swift:447/476/493/508` 的 `ToastMessage("…", style: .info/.warning)` 与默认 `success` 均匹配；`ToastMessage.Style` 的 `.warning`（`ToastView.swift:12`）存在。
- `AppLockController` 的 `setEnabled`/`lockNow` 在 `SettingsView.swift:104`、`:132` 使用；`LockScreenView.swift:129` 调 `authenticate()`；`RootView.swift:26/29` 调 `handleScenePhase`/`authenticateIfNeeded`；均存在。

### 5.2 SwiftUI / Swift 语法与 iOS 17 可用性
- `TokenListView.swift:60` `.searchable(text:prompt:)`、`:141`/`LockScreenView.swift:34` `.scrollBounceBehavior(.basedOnSize)`（iOS 16.4+）、`:176-178` `.listStyle(.plain)`/`.scrollContentBackground(.hidden)`/`.environment(\.editMode, $editMode)`、`:146-156` `ContentUnavailableView { Label } description: { } actions: { }`（iOS 17）、`:62` `.overlay(alignment: .bottom) { }`（iOS 15+）— 全部可用。
- `TokenListView.swift:66/74/81` `.alert(_:isPresented:presenting:actions:message:)` 的 4 个调用点签名合法（`presenting:` 的 `T` 可为 `Token`/`String`/`String`，不要求 `Identifiable`）；`isDeleteAlertPresented`/`isLoadWarningPresented`/`isErrorAlertPresented`（`:350-381`）返回 `Binding<Bool>`；`pendingDeletion == nil` 对非 `Equatable` 的 `PresentedSheet?` 用 `== nil` 合法（`Optional` 的 nil 比较重载不要求 `Equatable`）。
- `TokenListView.swift:63` `.sheet(item: $presentedSheet)`（`PresentedSheet: Identifiable`，`:11-37`）、`ShareTokenView.swift:100` `.sheet(item: $shareActivity)`（`ShareActivityPayload: Identifiable`，`:8-25`）合法；`sheetContent(for:)`（`:322-346`）`switch` 覆盖全部 4 个 `Kind`，无遗漏。
- `TokenListView.swift:86-99` `.onChange(of:)` 双参数版（iOS 17）均作用在 `Equatable` 值上：`URL?`、`String`、`Bool`；`RootView.swift:25` `ScenePhase`；`ShareTokenView.swift:106` `UUID`；`TokenFormView.swift:93/96` `TokenDraft`（`:4` 声明 `Equatable`）与 `String`；`AddTokenFlowView` 无 onChange。**没有单参数旧版 onChange**。
- `TokenFormView.swift:35-40` `private enum Field: Hashable` + `:33` `@FocusState private var focusedField: Field?`；`:154/173/239/322` `.focused($focusedField, equals:)`；`:175` `focusedField = isEditing ? nil : .secret`（目标类型 `Field?` 下 `nil`/`.secret` 推断成立）；`:100-105` `ToolbarItemGroup(placement: .keyboard)`。
- `TokenFormView.swift:261-264` `Picker(selection: $draft.algorithm)` + `ForEach(OTPAlgorithm.allCases)`（`OTPAlgorithm: Identifiable`，`OTPAlgorithm.swift:4`、id `String`，`:9`）+ `.tag(algorithm)`；`:276-279` `Picker` 绑定 `Int` + `.tag(6)`/`.tag(8)`。`TokenFormView.swift:291-301` `ViewThatFits(in: .horizontal)`（iOS 16+）两支都合法。
- `TokenFormView.swift:228-243` `Group { if isSecretVisible { TextField } else { SecureField } }` 后接 `.font/.textInputAutocapitalization/.autocorrectionDisabled/.submitLabel/.focused/.onSubmit/.accessibilityLabel`（iOS 15+ 修饰符作用于 `Group` 合法）。
- `ScannerScreen.swift:307-327`、`TokenFormView.swift:420-430`、`TokenCardView.swift:176-185`、`SettingsView.swift:280-289`、`LinkImportView.swift:211-241`、`TokenListView.swift:604-613`：`@ViewBuilder private var x: some View { if ... { } else { } }` 两分支类型不同 → `_ConditionalContent`，合法。`ScannerScreen.swift:367-369`、`:373-383` 的 `GeometryReader` 闭包内 `let side/center/hintY` 声明在 ViewBuilder 中合法（Swift 5.4+）；`.mask { }`（iOS 15+）、`.blendMode(.destinationOut)`、`.compositingGroup()`、`.position(_:)` 均合法。
- `ScannerScreen.swift:30-58`：`.safeAreaInset(edge: .bottom, spacing: 0)`（iOS 15+）、`.onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification))`（`import Combine` `:1` 已有；`UIApplication` 来自 `:3 import UIKit`）、`@Environment(\.openURL)`（`:22`）+ `openURL(url)`（`OpenURLAction` 是 `callAsFunction`，`:333` 合法）、`:332` `URL(string: UIApplication.openSettingsURLString)`。
- `ScannerScreen.swift:54-57` 的 `.onAppear/.onDisappear` 与 `controller.onCode = { code in process(rawCode: code) }`：`process` 是 `private func`（`:337`），在非逃逸/逃逸闭包中调用的 `self` 是非 mutating 方法（对 `@State` 的赋值走 `State` 的非 mutating setter）→ 合法。
- `ScannerScreen.swift:260-270` 泛型 `PhotoQRCodePicker<Label: View>`（`PhotoQRCodePicker.swift:115-131`）的尾随闭包映射到 `@ViewBuilder label:`，`ScannerActionLabel` 为 `private struct`（同文件 `ScannerScreen.swift:411`）；`PhotoQRCodePicker` 的 `.accessibilityLabel` 等修饰符作用于泛型 View 合法。
- `ShareTokenView.swift:78-109`：`NavigationStack` + `Group { if ... }` + `.navigationTitle` + `.toolbar { if hasConfirmed { ToolbarItem } }`（`buildOptional`，见 §2）+ `.presentationDragIndicator(.visible)`（iOS 16+）+ `.privacyShield()` + `.sheet(item:)` + `.onChange(of:)`；`qrSection`（`:265-300`）的 `if let qrImage / else if qrErrorMessage != nil / else` 三分支合法。
- `TokenCardView.swift:68-74` `TimelineView(.periodic(from: .now, by: 0.1)) { context in ... }`（`.now` 推断为 `Date`，iOS 15+）；`:62` `@ScaledMetric(relativeTo: .headline) private var avatarSize: CGFloat = 36`（`:197-200` 同类用法）；`:261` `.accessibilityValue(formattedCode(...))`（iOS 15 的 `StringProtocol` 重载）；`:306-315` `.trim/.stroke/.rotationEffect` + `.monospacedDigit()`（iOS 15+）；`:297-312` 函数内含 `let` 与显式 `return ZStack`（非 `@ViewBuilder` 的 `some View` 函数）合法。
- `TokenCardView.swift:203-208` `body` 内 `switch`、`:14-36` 顶层 `private func makeCodeState(for:at:)` 的 `do/catch` 精确匹配 `TOTPError` 三个 case（`TOTPGenerator.swift:17-19`）后再 `catch` 兜底，合法且穷尽。
- `PrivacyShield.swift:21-30`：`.overlay { ZStack { if appLock.isObscured { ... } }.animation(.easeInOut, value: appLock.isObscured) }`；`extension View` 内 `privacyShield() -> some View` 返回私有 `PrivacyShieldModifier` 的 opaque 类型合法；`PrivacyShieldOverlay`（`:37-75`）`@ViewBuilder background` 合法。
- `SettingsView.swift`：`Toggle("应用锁", isOn: lockBinding)`（`:67`，`Binding<Bool>` 由 `:100-107` 构造，`set` 中调 `appLock.setEnabled`）；`:95-96` `.animation(_:value:)` 的 `String?`/`Bool` 均 `Equatable`；`Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String`（`:292`）合法；`LockScreenView.swift:37` 同理。
- `PhotoQRCodePicker.swift:134-147`：`PhotosPicker(selection: $selectedItem, matching: .images) { ... }`（iOS 16+，`import PhotosUI` `:2`）；`:96-104` `UIGraphicsImageRendererFormat.default()`/`.scale`/`.opaque`/`UIGraphicsImageRenderer(size:format:)`/`renderer.image { context in ... }`（`context.cgContext`）合法；`:46-52` `CIDetector(ofType:context:options:)`（`[CIDetectorAccuracy: CIDetectorAccuracyHigh]`）、`:69-74` `detector.features(in:)` + `CIQRCodeFeature.messageString`、`:37` `UIImage(data:)` — `import CoreImage`/`UIKit` 已齐（`:1`、`:4`）。
- `QRScannerController.swift:256-291`：`CameraPreviewView: UIView` 重写 `override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }`（`:257-259`）、`previewLayer` 用 `layer as! AVCaptureVideoPreviewLayer`（`:263`）、`override func layoutSubviews()`（`:266`）；`CameraPreviewRepresentable: UIViewRepresentable` 的 `makeUIView`/`updateUIView` 返回类型与 `Context` 别名正确；`:73-74`、`:178-179` 的 `AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) ?? AVCaptureDevice.default(for: .video)` 合法。
- `ActivityView.swift:34-50`：`UIViewControllerRepresentable` 的 `makeUIViewController`/`updateUIViewController`（`Context` 参数标签）与返回 `UIActivityViewController` 正确；`:37` `completionWithItemsHandler = { _, _, _, _ in ... }` 四参数签名匹配；`:54-70` `loadViewIfNeeded()`、`popoverPresentationController`、`sourceView`、`sourceRect`、`permittedArrowDirections = []`、`modalPresentationStyle = .popover` 均为 UIKit 既有 API（`import UIKit`）。
- `QRCodeService.swift:54-58` KVC `CIFilter(name: "CIQRCodeGenerator")` + `setValue(_:forKey:)`（`"inputMessage"` / `"inputCorrectionLevel"`）；`:70-71` `CGAffineTransform(translationX:y:)`/`scaleX:y:`；`:73` `ciContext.createCGImage(_:from:)`；`:85-88` `UIGraphicsImageRendererFormat` 的 `.scale/.opaque/.preferredRange = .standard`（iOS 12+）；`:92-97` `context.cgContext`、`UIColor.white.setFill()`、`interpolationQuality = .none`、`UIImage(cgImage:).draw(in:)` — 全部合法。`import CoreImage`/`UIKit` 已齐。
- `TokenStore.swift:306-311` `URLResourceValues().isExcludedFromBackup = true` + `mutableURL.setResourceValues(...)`（`var mutableURL` 以便 `inout`/mutating 调用）合法；`:56-64` `FileManager.urls(for:in:)`/`temporaryDirectory` 合法；`:101-105`/`:245-252`/`:255-259` 排序闭包类型推断正确；`:144-145` `tokens.map { $0.sortOrder }.max()` + `?? -1` 合法。
- `TOTPGenerator.swift:46-52`/`:62-68` 的 `try` 调用顺序、`:107` `for offset in -window...window`（`window` 为 Int）、`:182-190` `UInt32` 位运算、`:198-205` `[UInt8]` 比较 — 均合法。`verify` 的 `try? generate(...)` 参数标签与 `generate`（`:39-46`）一致。
- `Base32.swift:28` `Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")`（`[Character]`）；`:37-44` `firstIndex(of:)`/`Substring.allSatisfy`/`[1,3,4,6].contains`；`:54` `alphabet.firstIndex(of: character)` → `Int?`；`:61/66/100/105` `UInt32` 移位；`:95/106` `output.append(alphabet[index])`（`String.append(Character)`）；`:32` `string.filter { !$0.isWhitespace }` — 均合法。
- `OTPAuthURI.swift:103-105` `components.percentEncodedPath`；`:175-185` `queryItems` 字典化；`:187-204` `firstIndex(of: ":")` + `rawLabel[..<separator]` + `percentDecode`；`:253-266` `URLComponents()` + `scheme/host/percentEncodedPath/queryItems` + `components.url`；`parse(_ input: String)` 与 `parse(url: URL)` 重载无歧义（`ScannerScreen.swift:345`、`LinkImportView.swift:262`、`ShareTokenView.swift:556` 均传 `String`）— 合法。
- `KeychainStore.swift:69/79/85/107/128` 的 `SecItemUpdate`/`SecItemAdd`/`SecItemCopyMatching`/`SecItemDelete` 签名与 `[String: Any] as CFDictionary` 转换合法；`:102-104` `kSecReturnData = true`、`kSecMatchLimit = kSecMatchLimitOne`；`:43-48` 的 `catch` 不吞错；`KeychainError` 的 `unexpectedStatus(OSStatus, operation: String)` 混合标签关联值合法，`:87/90/94/120/133` 的构造标签一致。
- `AppLockController.swift`：`:121` `canEvaluatePolicy(policy, error: &policyError)`（`NSErrorPointer`）、`:122` `evaluatePolicy(_:localizedReason:reply:)`、`:114-115` `localizedCancelTitle`/`localizedFallbackTitle`、`:75/213/226` `invalidate()`、`:258-269` `switch error.code`（`LAError.Code`，所有 case 均存在，`default` 兜底）、`:37` `defaults.object(forKey:) as? Bool ?? true` — 合法。类未标 `@MainActor`，`@Published` 更新经 `onMain`（`:235-241`）切主线程。
- `JxxOTPApp.swift:5-12`：`@StateObject private var tokenStore = TokenStore()`、`AppLockController()`、`.environmentObject` 注入到 `RootView`；`RootView.swift:13-19` 按 `appLock.isEnabled && appLock.isLocked` 切换 `LockScreenView` / `TokenListView(incomingURL:)` — 合法。
- `#Preview`：`AddTokenFlowView.swift:198-202`、`ScannerScreen.swift:437-448`、`TokenFormView.swift:605-618`、`LinkImportView.swift:287-298` — 均使用 `#Preview("…") { ... }`（Xcode 15+，不影响产物）；各 Preview 都补了 `.environmentObject(TokenStore())` / `AppLockController()`（`ScannerScreen`/`LinkImportView` 需要 `AppLockController` 以满足 `.privacyShield()` 的 `@EnvironmentObject`；`AddTokenFlowView` 两者都有）。
- 资源/配置：`Assets.xcassets` 的 3 个 `Contents.json` 均为合法 JSON；`AccentColor` 亮 `#3F6BFF` / 暗 `#6E9BFF` 与契约一致；`Info.plist` XML 结构完整（`CFBundleURLTypes` 注册 `otpauth`、`jxxotp`；`NSCameraUsageDescription`、`NSFaceIDUsageDescription` 存在；`UIApplicationSceneManifest`、`UILaunchScreen`、`UISupportedInterfaceOrientations(~ipad)` 合法）；`ITSAppUsesNonExemptEncryption=false` 合法。`Info.plist` 未含 `NSPhotoLibraryUsageDescription` 是正确的（PHPicker 不需要）。

### 5.3 已排除的“担忧”（明确不是编译失败）
1. `withAnimation` 的 `rethrows`（`TokenListView.swift:435-441`、`:498-504`）— 不是错误。
2. `PhotosPickerItem` 的 `Equatable`（`PhotoQRCodePicker.swift:145`）— 是 `Equatable`。
3. `.fill(.ultraThinMaterial)`（多处）— 合法。
4. `Task.sleep(nanoseconds:)`（`TokenListView.swift:521/534`、`ShareTokenView.swift:584`）— 合法，已 `try?`。
5. `ToolbarContentBuilder` 的无 `else` 条件（`ShareTokenView.swift:89`、`AddTokenFlowView.swift:102`）— `buildOptional` 存在。
6. `private @Environment/@ScaledMetric/@State` 影响成员初始化器访问级别 — 不影响；`TokenCardView(token:...)`、`TokenListView(incomingURL:)`、`ScannerScreen(onParsed:...)`、`ShareCardBackground(cornerRadius:)` 均可用。
7. `NSError as? LAError`（`AppLockController.swift:247`）— 桥接结构体，合法。
8. `AddTokenFlowView.swift:113` 的 `Color(uiColor:)` 缺 `import UIKit` — 预计可编译；仅留 §4.2 兜底。
9. `TokenListView` 使用 `presentedSheet == nil` 而 `PresentedSheet` 非 `Equatable` — 合法。
10. `TokenListView` 在 `.alert` 的 `presenting:` 传 `Token`/`String`（非 `Identifiable`）— 该重载不要求 `Identifiable`。
11. `@State private var stage: AddFlowStage` 使用 `private` 枚举类型 — 同文件、属性为 `private`，合法；`stage == .form` 依赖 `Equatable`（`AddTokenFlowView.swift:31` 已声明）。
12. `Task { @MainActor in ... }` 捕获 `self`（View 值类型）并写 `@State` — Swift 5 下合法（`TokenListView.swift:520`、`:533`；`ShareTokenView.swift:583`）。
13. `ScannerScreen.swift:67` `Color(uiColor: .systemGroupedBackground)` 等 UIKit 类型均在已 `import UIKit` 的文件中；`AddTokenFlowView` 是唯一例外（§4.2）。

---

## 6. 审查局限（如实声明）

- 本机无 Swift 编译器/Xcode，**未执行** `xcodegen generate`、`xcodebuild`、`actool`、`plutil`、`swiftc -parse`；以上结论来自逐文件静态阅读 + 与 `docs/API_NOTES.md`（苹果官方文档 JSON 核验）交叉比对 + 仓库内 grep 符号核对。
- 无法在本机确认的三类：（a）XcodeGen 版本是否接受 `developmentLanguage: zh-Hans`（§4.1）；（b）`Color(uiColor:)` 在仅 `import SwiftUI` 时能否解析（§4.2，高概率可以）；（c）actool 是否自动合并 `CFBundleIconName`（§4.5，高概率可以）。
- 本次**未修改任何源码/配置**；所有修复建议仅列在本文件，等 lead 决定。`docs/QA_COMPILE.md` 是本次唯一写入的文件。

---

## 7. lead 收尾修复（审查后，2026-12-17）

- §4.2 已处理：`JxxOTP/Views/Add/AddTokenFlowView.swift` 已补 `import UIKit`（当前第 2 行）。
- §4.5 已处理：`JxxOTP/Support/Info.plist` 已加 `CFBundleIconName = AppIcon`；并按分享图片存相册所需补 `NSPhotoLibraryAddUsageDescription`。
- M-1/M-2 及若干 Minor 的修复见 `docs/QA_REVIEW.md` 末尾“lead 收尾修复记录”。修复后仍只做了静态检查（括号配对、符号引用、plist/YAML/资源 JSON 校验），本机仍无 Swift/Xcode，**未实际编译**；首次 `xcodegen generate` + `xcodebuild` 仍是必须的验收步骤（B-1）。
- 未改变 `SWIFT_VERSION: "5.0"` / `SWIFT_STRICT_CONCURRENCY: minimal` 配置红线；`developmentLanguage: zh-Hans` 保留（XcodeGen ProjectSpec 已核验字段合法，若首跑报错按 §4.1 runbook 处理）。
