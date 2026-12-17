# Jxx OTP · iOS API / 构建配置核对笔记

> 核对时间：2026-12-17；环境：Windows，无 Xcode，未实际编译。
> 方法：Apple 官方文档 JSON（developer.apple.com/tutorials/data/...）逐项核验签名与可用版本 + 本仓库源码静态审查 + 已知行为。
> 置信度：**高**＝官方文档或稳定公开行为可直接确认；**中**＝文档未直接抓到/依赖版本细节，需首次 macOS 构建确认；**低**＝仅经验判断，给出保守替代。
> 结论先行：**静态审查未发现会必然导致编译失败的 API 用法**；需在首次 macOS/Xcode 构建时确认的只有 XcodeGen 的 `developmentLanguage` 与 `CIFilter.qrCodeGenerator()`（当前代码未用后者）。

---

## 0. 速览

| 项 | 结论 | 置信度 |
|---|---|---|
| `canEvaluatePolicy(_:error:)` + `&policyError` | 正确，签名 `func canEvaluatePolicy(_ policy: LAPolicy, error: NSErrorPointer) -> Bool` | 高 |
| `evaluatePolicy(_:localizedReason:reply:)` | 存在；回调不保证主线程，需自行派发主线程 | 高 |
| `evaluatePolicy(_:localizedReason:) async throws -> Bool` | **存在**（iOS 17 可用）；但回调版更稳，推荐默认用回调 | 高（存在）/ 中（并发摩擦） |
| `error as? LAError` + `switch laError.code` | 推荐；`LAError.biometryDisallowed` 存在（iOS 14+） | 高 |
| `UIPasteboard.setString(_:localOnly:expirationDate:)` | **不存在** | 高 |
| `UIPasteboard.typeAutomatic` | 合法常量，iOS 10+ | 高 |
| `setItems([[type: value]], options: [.localOnly: true, .expirationDate: ...])` | 存在且可用（iOS 10+）；`.localOnly` 只表示不参与 Universal Clipboard | 高（API）/ 中高（字面量写法） |
| `UIPasteboard.general.string = value` | 可用，当前实现没问题，**推荐保留** | 高 |
| `PhotosPicker` / `PhotosPickerItem` | iOS 16+；`PhotosPickerItem` 实现 `Equatable`、`Hashable`、`Sendable`；**不需要** `NSPhotoLibraryUsageDescription` | 高 |
| `CIDetector` 二维码识别 | `init?(ofType:context:options:)` 与 `features(in: CIImage, options:)` 存在；`CIQRCodeFeature.messageString` 存在 | 高 |
| `CIFilter(name: "CIQRCodeGenerator")` 经典 KVC | 可靠；`inputMessage` 为 `Data`，`inputCorrectionLevel` 为 `"L"/"M"/"Q"/"H"` | 高 |
| `CIFilter.qrCodeGenerator()` | 可用，但需 `import CoreImage.CIFilterBuiltins`，且属性名为 `message` / `correctionLevel`；保守起见仍用 KVC | 中 |
| AVFoundation 扫码配置顺序 | `beginConfiguration → addInput → addOutput → 设 delegate → 检查 availableMetadataObjectTypes → 设 metadataObjectTypes → commit → 后台 startRunning` | 高 |
| XcodeGen `deploymentTarget` / `schemes` / `excludes` / `INFOPLIST_FILE` / `SWIFT_VERSION: "5.0"` | 现有 `project.yml` 写法均合法 | 高 |
| XcodeGen `developmentLanguage: zh-Hans` | 选项长期存在，取值是 Xcode development region；`zh-Hans` 与 Info.plist 一致；若工具报错改 `en`（不影响编译） | 中 |
| `xcodebuild ... CODE_SIGNING_ALLOWED=NO` | 可靠；产物在 `<derivedData>/Build/Products/Release-iphoneos/JxxOTP.app` | 高 |
| `macos-15` + Xcode 16 构建 deployment target 17.0 | 可用（SDK 为 iOS 18.x，deployment 17.0 合法） | 中高 |
| `.onChange(of:) { _, new in }` | iOS 17 双参数版，当前使用正确 | 高 |
| `ContentUnavailableView` / `.privacySensitive()` / `accessibilityReduceTransparency` / `dynamicTypeSize` | 分别 iOS 17 / 15+ / 13+ / 15+，可用 | 高 |

---

## 1. LocalAuthentication（iOS 17，Swift 5 模式）

### 1.1 已核验的签名（Apple 文档 JSON，2026-12-17）

- `func canEvaluatePolicy(_ policy: LAPolicy, error: NSErrorPointer) -> Bool`（iOS 8+）
- `func evaluatePolicy(_ policy: LAPolicy, localizedReason: String, reply: @escaping @Sendable (Bool, (any Error)?) -> Void)`（iOS 8+）
- 同页同时列出 `func evaluatePolicy(_ policy: LAPolicy, localizedReason: String) async throws -> Bool`

来源：
- https://developer.apple.com/documentation/localauthentication/lacontext/canevaluatepolicy(_:error:)
- https://developer.apple.com/documentation/localauthentication/lacontext/evaluatepolicy(_:localizedreason:reply:)

### 1.2 推荐写法（回调版，最稳）

```swift
import LocalAuthentication

final class Authenticator {
    private var context: LAContext?

    /// 回调不保证在主线程；调用方需自行切回主线程。
    func authenticate(reason: String, completion: @escaping (Bool, Error?) -> Void) {
        let ctx = LAContext()
        ctx.localizedCancelTitle = "取消"              // iOS 9+
        ctx.localizedFallbackTitle = "使用设备密码"     // iOS 8+，须在 evaluate 之前设置
        context = ctx                                   // 评估期间必须强持有

        let policy = LAPolicy.deviceOwnerAuthentication
        var policyError: NSError?
        guard ctx.canEvaluatePolicy(policy, error: &policyError) else {
            DispatchQueue.main.async { completion(false, policyError) }
            return
        }

        ctx.evaluatePolicy(policy, localizedReason: reason) { success, error in
            // 回调线程不保证；UI/状态统一回主线程。
            DispatchQueue.main.async { completion(success, error) }
        }
    }
}
```

要点：
- `canEvaluatePolicy` 每次认证前都要重新调用，不能缓存结果；成功返回 `true` 不代表 `evaluatePolicy` 一定成功。
- 失败解锁兜底：`canEvaluatePolicy` 为 `false`（如 `.passcodeNotSet`）时不要永久锁死，应自动解锁并提示（`AppLockController` 已这样处理）。
- 取消/进入后台：`LAContext.invalidate()` 安全，会使进行中的评估以 `.appCancel`（个别 `.invalidContext`）回调；回调可能仍到达，务必用 generation 标记丢弃旧回调；`invalidate` 后 context 不可复用，每次认证新建。

### 1.3 错误判断（最稳写法）

```swift
func message(for error: Error?) -> String {
    guard let laError = error as? LAError else { return "验证失败，请重试。" }
    switch laError.code {
    case .userCancel, .systemCancel, .appCancel:
        return "已取消验证，请点击解锁重试。"
    case .passcodeNotSet:
        return "设备尚未设置密码，无法验证身份。"
    case .biometryNotAvailable, .biometryNotEnrolled, .biometryLockout, .biometryDisallowed:
        return "无法使用 Face ID / Touch ID，请使用设备密码解锁。"
    case .authenticationFailed, .userFallback:
        return "验证失败，请重试。"
    case .notInteractive, .invalidContext:
        return "验证无法进行，请重试。"
    @unknown default:
        return "验证失败，请重试。"
    }
}
```

- `error as? LAError` 对 `evaluatePolicy` 回调的 `Error?`、对 `canEvaluatePolicy` 的 `NSError?`（`policyError as? LAError`）都可用；这是社区与 Apple 示例的常见写法。置信度：高。
- 兜底（若担心桥接）：`let ns = error as NSError; if ns.code == LAError.Code.userCancel.rawValue`；但需确认 domain，**不推荐**作为首选（`LAError.errorDomain` 未在本次核验中确认）。
- 上述 case 全部存在：`.userCancel/.systemCancel/.appCancel/.passcodeNotSet/.biometryNotAvailable/.biometryNotEnrolled/.biometryLockout/.authenticationFailed/.userFallback/.notInteractive/.invalidContext`（iOS 8+）；`.biometryDisallowed` iOS 14+。注：当前 `AppLockController.swift` 的 `failureMessage` 未单列 `.biometryDisallowed`，会合理落入 `default` 通用文案；若需更精确可加入该 case，非编译问题。置信度：高。
- 用 `default` 也能编译；`@unknown default` 更面向未来。置信度：高。

### 1.4 async 版本

```swift
func authenticateAsync(reason: String) async -> Bool {
    let ctx = LAContext()
    var error: NSError?
    guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return false }
    do {
        return try await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
    } catch {
        return false
    }
}
```

- 官方同页确有 async 声明；iOS 17 部署目标可用。置信度：高（存在）。
- 但仍**推荐回调版**作为默认：Swift 5 模式下 `LAContext` 非 `Sendable`，async 代码更容易在后续提高 `SWIFT_STRICT_CONCURRENCY` 时引入并发告警/错误；且 UI 回调统一在主线程更直观。当前 `AppLockController` 的回调 + 主线程派发写法正确。置信度：中高。

### 1.5 本仓库现状

`JxxOTP/App/AppLockController.swift`：`canEvaluatePolicy(policy, error: &policyError)`、`evaluatePolicy(policy, localizedReason:)`、`error as? LAError`、`localizedCancelTitle`、`localizedFallbackTitle`、`invalidate()` 均语法/可用性正确。**未发现编译阻断项。**

---

## 2. UIPasteboard

### 2.1 已核验的 API（Apple 文档 JSON，2026-12-17）

`UIPasteboard` 成员中**没有** `setString(...)`；与字符串写入相关的有：
- `UIPasteboard.general.string`（属性）
- `setItems(_ items: [[String: Any]], options: [UIPasteboard.OptionsKey: Any] = [:])`（iOS 10+）
- `setObjects(_:localOnly:expirationDate:)`、`setItemProviders(_:localOnly:expirationDate:)`（面向 `NSItemProvider`）

`UIPasteboard.OptionsKey` 成员：`.localOnly`、`.expirationDate`、`.concealed`。
`UIPasteboard.typeAutomatic`：iOS 10+，常与 `setItems` 配合表示“自动判定类型”。

来源：
- https://developer.apple.com/documentation/uikit/uipasteboard/setitems(_:options:)
- https://developer.apple.com/documentation/uikit/uipasteboard/optionskey
- https://developer.apple.com/documentation/uikit/uipasteboard/typeautomatic

### 2.2 结论

- **`UIPasteboard.general.setString(_:localOnly:expirationDate:)` 不存在**（高）。`setString` 也不是 `UIPasteboard` 的 API；不要写。
- `UIPasteboard.typeAutomatic` 合法（高，iOS 10+）。
- `setItems` + `[.localOnly: true, .expirationDate: ...]` 是唯一官方的“仅本机 + 过期时间”写法（高，iOS 10+）。

### 2.3 推荐写法

```swift
// 最稳、当前 Clipboard.swift 用法：保留即可
UIPasteboard.general.string = value
```

需要“不进入 Universal Clipboard / 定时失效”时：

```swift
UIPasteboard.general.setItems(
    [[UIPasteboard.typeAutomatic: value]],
    options: [
        .localOnly: true,
        .expirationDate: Date().addingTimeInterval(120)
    ]
)
```

- 如果 `typeAutomatic` 的字典字面量遇到类型推断问题，使用显式 UTI（等价且更确定）：

```swift
UIPasteboard.general.setItems(
    [["public.utf8-plain-text": value]],
    options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)]
)
```

- `localOnly` 的语义是仅本机（不走 Universal Clipboard/接力），**不是**“其他 App 读不到”；`expirationDate` 到期后条目消失。置信度：高（语义）/ 中高（`typeAutomatic` 字面量写法，建议首次构建确认；`public.utf8-plain-text` 备用）。
- 写剪贴板不触发 iOS 16+ 的粘贴授权弹窗；**读** `UIPasteboard.general.string` 才会（其他 App 写入的内容）；本 App 若以后要“粘贴链接”，优先使用系统 `UIPasteControl`/`PasteButton`（iOS 16+）或明确说明后读取。置信度：高（弹窗行为）/ 中（具体触发条件）。
- 本仓库 `JxxOTP/Core/Clipboard.swift` 使用 `UIPasteboard.general.string = value`：**正确、无需改动**；如产品要求“不跨设备同步/过期”，再按上面替换。置信度：高。

---

## 3. PhotosPicker + CIDetector（相册二维码）

### 3.1 已核验

- `PhotosPicker`：iOS 16.0+（`@MainActor struct PhotosPicker<Label>`）。 https://developer.apple.com/documentation/photosui/photospicker
- `PhotosPickerItem`：iOS 16.0+，协议一致性为 `Equatable`、`Hashable`、`Sendable`（官方文档 relationships 明确列出）。 https://developer.apple.com/documentation/photosui/photospickeritem
- `CIDetector.init?(ofType:context:options:)` iOS 5+；`features(in: CIImage, options:)` iOS 5+；`CIQRCodeFeature.messageString` iOS 8+。 https://developer.apple.com/documentation/coreimage/cidetector https://developer.apple.com/documentation/coreimage/ciqrcodefeature
- `PhotosPicker` 基于 PHPicker，运行在系统进程：**不需要 `NSPhotoLibraryUsageDescription`，也不请求相册权限**。只有直接使用 `PHPhotoLibrary` / `PHAsset` 时才需要并在 Info.plist 添加。置信度：高。

### 3.2 推荐写法

```swift
import PhotosUI
import SwiftUI
import UIKit

struct ImportByPhotoView: View {
    @State private var selectedItem: PhotosPickerItem?

    var body: some View {
        PhotosPicker(selection: $selectedItem, matching: .images) {
            Label("从相册选择二维码", systemImage: "photo.on.rectangle")
        }
        .onChange(of: selectedItem) { _, newItem in
            guard let newItem else { return }
            Task {
                // UIImage 没有实现 Transferable，不能 loadTransferable(type: UIImage.self)
                guard let data = try? await newItem.loadTransferable(type: Data.self),
                      let image = UIImage(data: data) else { return }
                let code = QRImageDecoder.decode(image)
                await MainActor.run { /* 使用 code */ }
            }
        }
    }
}
```

- `Data` 实现了 `Transferable`，`loadTransferable(type: Data.self)` 合法（`async throws -> Data?`）。**不要**写 `loadTransferable(type: UIImage.self)`（编译错误）。置信度：高。
- `PhotosPickerItem` 是 `Equatable`，因此 `.onChange(of: selectedItem)` 与 `.task(id: selectedItem)` 均合法；本仓库 `PhotoQRCodePicker.swift` 使用 `.task(id: selectedItem)`，可编译。置信度：高。

### 3.3 QR 识别

```swift
import CoreImage
import UIKit

enum QRImageDecoder {
    static func decode(_ image: UIImage) -> String? {
        guard let cgImage = image.cgImage else { return nil }
        guard let detector = CIDetector(
            ofType: CIDetectorTypeQRCode,
            context: nil,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        ) else { return nil }

        let ciImage = CIImage(cgImage: cgImage)
        let features = detector.features(in: ciImage)
        for feature in features {
            if let qr = feature as? CIQRCodeFeature,
               let message = qr.messageString,
               !message.isEmpty {
                return message
            }
        }
        return nil
    }
}
```

注意点：
- `CIDetector` 的 `init?` 与 `features(in:)` 都可失败/返回空；必须解包。
- 方向：`image.cgImage` 不含方向信息；若图片来自相册并带 EXIF 方向，先**重绘为 `.up`**（本仓库 `normalizedImage` 已处理），或传 `CIDetectorImageOrientation`（取值 1–8）与 `image.imageOrientation` 映射。置信度：高（原理）/ 中（具体旋转图成功率）。
- 大图先缩到最长边约 1600 px（本仓库已做）能显著提高成功率与速度；测试时也试原图兜底。
- 在后台队列执行（本仓库已做）；`CIDetector` 不宜跨线程共享，每次调用新建（本仓库已做）。
- 识别失败返回 `nil`；不要把 `nil` 当空二维码。
- 模拟器上 `CIDetector` 可用（不依赖相机）；扫描相机在模拟器不可用。

本仓库 `JxxOTP/Views/Add/PhotoQRCodePicker.swift`：`PhotosPicker`、`loadTransferable(type: Data.self)`、`.task(id:)`、`CIDetector`、`CIQRCodeFeature.messageString`、`UIGraphicsImageRendererFormat` 均合法。**未发现编译阻断项**。一个小语义点：原图兜底分支直接用 `image.cgImage`，未应用方向；主路径（归一化重绘）已应用方向，通常无影响。置信度：中高。

---

## 4. CIFilter CIQRCodeGenerator

### 4.1 经典 KVC 写法（推荐，最稳）

```swift
import CoreImage
import UIKit

func makeQRCode(from string: String, moduleScale: CGFloat = 10) -> UIImage? {
    guard !string.isEmpty, let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
    filter.setValue(Data(string.utf8), forKey: "inputMessage")       // Data
    filter.setValue("M", forKey: "inputCorrectionLevel")             // "L"/"M"/"Q"/"H"
    guard let output = filter.outputImage else { return nil }

    // 关键：不要直接在 CIImage 上放大后再转 CGImage（默认采样可能让边缘发虚）。
    // 先在原始像素生成 CGImage，再用整数倍最近邻重绘 + 白底 + 4 模块静区。
    let ciContext = CIContext()
    guard let baseCG = ciContext.createCGImage(output, from: output.extent) else { return nil }

    let qrSize = CGSize(width: CGFloat(baseCG.width) * moduleScale,
                        height: CGFloat(baseCG.height) * moduleScale)
    let quiet = 4 * moduleScale
    let canvas = CGSize(width: qrSize.width + quiet * 2, height: qrSize.height + quiet * 2)

    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    let renderer = UIGraphicsImageRenderer(size: canvas, format: format)
    return renderer.image { ctx in
        UIColor.white.setFill()
        ctx.cgContext.fill(CGRect(origin: .zero, size: canvas))
        ctx.cgContext.interpolationQuality = .none
        UIImage(cgImage: baseCG).draw(in: CGRect(origin: CGPoint(x: quiet, y: quiet), size: qrSize))
    }
}
```

要点：
- KVC key 必须精确：`inputMessage`、`inputCorrectionLevel`；写错会触发 `NSUnknownKeyException`（崩溃）。置信度：高。
- `"M"` 为 15% 纠错；`L=7% / M=15% / Q=25% / H=30%`。otpauth URL 建议 M 或 Q。
- CI 输出很小（约几十像素见方），展示/分享必须放大；放大倍数取整数（10 或 12），四边留 ≥4 模块白边（当前 `QRCodeService` 用 `quietZone = 4 * moduleScale`，正确）。
- 白底：统一铺白底可保证透明/深色模式下也有足够对比度，扫码更稳。置信度：高。
- 用 `CIContext` 复用即可（线程安全）；`UIGraphicsImageRenderer` 在主线程/后台都可，但生成后只在主线程碰 UIKit 展示。
- 当前 `QRCodeService.swift` 用 `output.transformed(by: scale)` 在 CI 阶段放大后 `createCGImage`：**能编译、通常也能扫**；但若追求边缘锐利，建议改为上面的“原生尺寸转 CGImage → `interpolationQuality = .none` 重绘”。置信度：中（改善效果，不是编译问题）。
- `format.preferredRange = .standard`、`format.opaque` 等当前用法合法（iOS 12+）。

### 4.2 `CIFilter.qrCodeGenerator()`（类型化 API）

```swift
import CoreImage
import CoreImage.CIFilterBuiltins

let filter = CIFilter.qrCodeGenerator()   // iOS 13+（CoreImage.CIFilterBuiltins）
filter.message = Data(string.utf8)        // Data
filter.correctionLevel = "M"              // String
let output = filter.outputImage           // CIImage?
```

- 该 API 存在，需 `import CoreImage.CIFilterBuiltins`；属性名是 `message` 与 `correctionLevel`。置信度：中（本次未能成功抓取该符号的官方 JSON；若编译报错，直接用 4.1 的 KVC 版，产物等价）。
- 本仓库 `QRCodeService.swift` 使用 KVC 经典写法，**无需改**。置信度：高。

---

## 5. AVFoundation 二维码扫描

### 5.1 正确顺序与线程模型（必须遵守）

```swift
// 权限：Info.plist 必须有 NSCameraUsageDescription，否则请求权限/访问相机时崩溃
switch AVCaptureDevice.authorizationStatus(for: .video) {
case .authorized:
    configureAndStart()
case .notDetermined:
    AVCaptureDevice.requestAccess(for: .video) { granted in
        // 回调在任意队列；切回主线程/串行队列再处理
        DispatchQueue.main.async { if granted { configureAndStart() } }
    }
default: // .denied / .restricted：展示中文引导 + 前往系统设置
    break
}

// 串行队列上配置与启停（startRunning/stopRunning 会阻塞，绝不能放主线程）
sessionQueue.async {
    session.beginConfiguration()
    if session.canSetSessionPreset(.high) { session.sessionPreset = .high }

    session.addInput(input)                       // 先加输入
    session.addOutput(metadataOutput)             // 再加输出

    metadataOutput.setMetadataObjectsDelegate(self, queue: .main) // 回调主队列
    // 必须在 addOutput 之后、且先查可用类型，否则 NSInvalidArgumentException
    guard metadataOutput.availableMetadataObjectTypes.contains(.qr) else {
        session.commitConfiguration()
        return
    }
    metadataOutput.metadataObjectTypes = [.qr]

    session.commitConfiguration()                 // 配对，且要在 startRunning 之前
    session.startRunning()
}
```

- 预览层：`AVCaptureVideoPreviewLayer` 必须在主线程创建/设置 `session` 与 frame；推荐 `UIView` 子类覆盖 `layerClass = AVCaptureVideoPreviewLayer.self`（当前 `CameraPreviewView` 已这样做），`videoGravity = .resizeAspectFill`。
- 元数据回调 `metadataOutput(_:didOutput:from:)` 在 `.main` 队列；取 `AVMetadataMachineReadableCodeObject.stringValue`；识别到第一个后**立即置标记并停止 session**，防止重复回调/重复入队（当前 `hasDeliveredCode` 已做）。
- 启停都在同一个串行队列；`stopRunning()` 在离开页面（`onDisappear`/`dismantleUIViewController`/`deinit`）调用；从后台/权限设置返回（`didBecomeActive` 或 `scenePhase == .active`）重新 `start()`。
- 权限被拒绝/无相机（模拟器）/受限：不要启动 session，直接展示中文提示与替代入口；当前 `QRScannerController.start()` 已做。
- 预览显示与 session 配置解耦：state 变为 `.ready` 后才创建 `CameraPreviewRepresentable`；`makeUIView` 里把 session 赋给 preview layer，即使 session 已在后台运行也正常。
- 方向：当前 Info.plist 的 iPhone 支持竖屏 + 左右横屏，而预览层默认方向通常按竖屏，横屏时预览可能旋转；**扫码结果不受影响**（metadata 字符串与方向无关）。如要严格，限制 iPhone 为竖屏，或按界面方向设置 `previewLayer.connection?.videoRotationAngle`（iOS 17；`videoOrientation` 已弃用仅告警）。置信度：中（体验项）。

### 5.2 常见崩溃 / 黑屏原因清单

| 现象 | 原因 | 处理 |
|---|---|---|
| 崩溃：`This app has crashed because it attempted to access privacy-sensitive data without a usage description` | Info.plist 缺 `NSCameraUsageDescription` | 已配置（当前存在） |
| 崩溃：`NSInvalidArgumentException` / `Unsupported type found` | `metadataObjectTypes` 在 `addOutput` 之前设置，或设置了设备不支持的类型 | 先查 `availableMetadataObjectTypes`，addOutput 后再设 |
| 启动卡死/主线程卡顿 | 在主线程调用 `startRunning()`/`stopRunning()` | 专用串行队列 |
| 黑屏（模拟器） | 模拟器无相机，`AVCaptureDevice.default` 为 nil | 无相机分支给提示，改用相册/手动输入 |
| 黑屏（真机） | 权限 `.denied` 未处理；session 未 commit；未 startRunning；配置 exception；输入未添加 | 按 5.1 顺序；检查状态 |
| 预览黑但扫描有回调 | 预览层未添加/未设 session/frame 为 0/被遮挡 | `layerClass` 方案、`session` 赋值、检查层级与尺寸 |
| 偶尔黑屏/卡住 | 相机被其他 App 占用或中断（电话、控制中心、锁屏） | 监听 `AVCaptureSession.wasInterruptedNotification` / `interruptionEndedNotification`，或回到 active 时重启 |
| 相册/扫码后再次进入无画面 | session 在后台队列被 stop 后未重启 | 回前台/重新进入时 `start()`（当前 `didBecomeActive` 已覆盖） |
| 多次触发同一码 | 回调重复触发；未停止/去重 | 检测到首码后立刻 stop + 标记（当前已做） |
| 后台/锁屏时仍在用相机 | 未在消失/后台停 session | `onDisappear` 停；进入后台系统会自动中断，建议显式停 |
| 首次进页面慢/无画面 | 配置耗时、权限弹窗晚于 `viewDidAppear`/`onAppear` 回调 | 权限回调后重新触发配置；当前 `start()` 幂等、可重复调用 |

### 5.3 本仓库现状

`JxxOTP/Views/Add/QRScannerController.swift` 与 `ScannerScreen.swift`：配置顺序（addInput → addOutput → delegate → 检查可用类型 → metadataObjectTypes → commit → startRunning）**正确**；串行队列 + `isConfigured` + `hasDeliveredCode` 防止重复启动/重复回调；`CameraPreviewView` 用 `layerClass`；演示器重入安全（同一 sessionQueue 串行 + isConfigured）。**未发现编译阻断项**，配置顺序与权限处理符合要求。注意事项：横屏预览方向（体验，见 5.1 最后一条）；`SWIFT_STRICT_CONCURRENCY` 若从 `minimal` 提到更高，这个类与 `AppLockController` 的非 Sendable 捕获可能产生并发诊断（当前 minimal 无碍）。

---

## 6. XcodeGen 2.4x `project.yml`

### 6.1 逐项结论

| 字段 | 结论 | 置信度 |
|---|---|---|
| `options.deploymentTarget.iOS: "17.0"` | 合法；加引号保持字符串，避免 YAML 解析成数字 | 高 |
| target `deploymentTarget: "17.0"` | 合法，覆盖项目级；与 `options` 同时写且一致无冲突 | 高 |
| `options.developmentLanguage` | XcodeGen 选项存在；值为 development region（`en`、`zh-Hans` 等）。当前 `zh-Hans` 与 `CFBundleDevelopmentRegion` 一致；若 `xcodegen` 报错就改 `en`（不影响构建） | 中 |
| 顶层 `schemes:` | 合法；`build.targets.JxxOTP: all`、`run.config`、`profile/analyze/archive.config` 均合法；生成共享 scheme，`xcodebuild -scheme JxxOTP` 可用 | 高 |
| 自动 scheme | target 下可选 `scheme:`（如 `scheme: { testTargets: [...] }`）或缺省时由 Xcode 打开工程后自动创建；**但 CI 全新 checkout 不能依赖自动创建**，显式 `schemes:` 是本项目正确选择 | 中高 |
| `sources[].excludes` | 合法；相对 `path`，当前 `Support/Info.plist` 用于防止 Info.plist 进入资源拷贝。建议保留 | 高 |
| `INFOPLIST_FILE` + 物理 Info.plist + `GENERATE_INFOPLIST_FILE: NO` | 合法可靠；此时**不要**再在 target 写 `info:`（否则 XcodeGen 会生成并覆盖同路径/产生双来源） | 高 |
| `settings.base.SWIFT_VERSION: "5.0"` | 合法（Xcode 16 仍支持 Swift 5 语言模式）；加引号 | 高 |
| `SWIFT_STRICT_CONCURRENCY: minimal` | 合法取值 `minimal`/`targeted`/`complete`；当前 minimal 适合 Swift 5 + 未全面 Sendable 的代码 | 高 |
| `GENERATE_INFOPLIST_FILE: NO` | 合法；与物理 plist 配套 | 高 |
| `TARGETED_DEVICE_FAMILY: "1,2"`、`SUPPORTS_MACCATALYST: NO`、`ASSETCATALOG_COMPILER_*` | 合法 | 高 |

### 6.2 最小可靠片段

```yaml
name: JxxOTP

options:
  deploymentTarget:
    iOS: "17.0"
  createIntermediateGroups: true
  developmentLanguage: zh-Hans      # 若 xcodegen 报错改 en

settings:
  base:
    SWIFT_VERSION: "5.0"
    SWIFT_STRICT_CONCURRENCY: minimal
    IPHONEOS_DEPLOYMENT_TARGET: "17.0"
    MARKETING_VERSION: "1.0.0"
    CURRENT_PROJECT_VERSION: "1"

targets:
  JxxOTP:
    type: application
    platform: iOS
    deploymentTarget: "17.0"
    sources:
      - path: JxxOTP
        excludes:
          - "Support/Info.plist"
    settings:
      base:
        PRODUCT_NAME: JxxOTP
        PRODUCT_BUNDLE_IDENTIFIER: com.jxx.jxxotp
        INFOPLIST_FILE: JxxOTP/Support/Info.plist
        GENERATE_INFOPLIST_FILE: NO
        TARGETED_DEVICE_FAMILY: "1,2"

schemes:
  JxxOTP:
    build:
      targets:
        JxxOTP: all
    run:
      config: Debug
    archive:
      config: Release
```

- 当前仓库 `project.yml` 与该片段等价（另含 `SUPPORTS_MACCATALYST: NO`、`SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD: NO`、`profile`/`analyze`、`ENABLE_USER_SCRIPT_SANDBOXING: YES`、`ASSETCATALOG_*`），**无需改动**。
- 若首次 `xcodegen` 报 `developmentLanguage` 相关错误：删除该行（默认 `en`）或改 `en`，然后把 Info.plist 的 `CFBundleDevelopmentRegion` 保持一致（`en` 或 `zh-Hans` 均可），不影响编译。置信度：中。
- 校验方式（macOS）：`xcodegen generate` 无报错 → `xcodebuild -list -project JxxOTP.xcodeproj` 应列出 scheme `JxxOTP`。

---

## 7. xcodebuild 无签名构建与打包

### 7.1 推荐命令（与 workflow 一致）

```bash
set -euo pipefail
DERIVED_DATA="$RUNNER_TEMP/jxxotp-build"
rm -rf "$DERIVED_DATA"

xcodebuild \
  -project JxxOTP.xcodeproj \
  -scheme JxxOTP \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$DERIVED_DATA" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build

APP="$DERIVED_DATA/Build/Products/Release-iphoneos/JxxOTP.app"
test -d "$APP"
```

- 结论：可靠。`CODE_SIGNING_ALLOWED=NO` 是关键；`CODE_SIGNING_REQUIRED=NO`、`CODE_SIGN_IDENTITY=""` 是冗余保险，不冲突。置信度：高。
- 产物路径：`<derivedDataPath>/Build/Products/Release-iphoneos/JxxOTP.app`；用 `-derivedDataPath` 固定位置，避免 `~/Library/Developer/Xcode/DerivedData/...` 哈希目录。置信度：高。
- 产物是**未签名** `.app`（`codesign -dv` 会失败，属预期）；无法直接安装到非越狱设备，需在 Windows 用 Sideloadly/AltStore 以个人 Apple ID 重签。置信度：高。
- 可选：用 `xcodebuild ... -showBuildSettings | grep -E 'TARGET_BUILD_DIR|FULL_PRODUCT_NAME'` 动态取路径；无必要。

### 7.2 打包 Payload → IPA

```bash
APP="$DERIVED_DATA/Build/Products/Release-iphoneos/JxxOTP.app"
rm -rf Payload JxxOTP-unsigned.ipa
mkdir -p Payload
cp -R "$APP" Payload/JxxOTP.app
zip -qry JxxOTP-unsigned.ipa Payload
ls -lh JxxOTP-unsigned.ipa
unzip -l JxxOTP-unsigned.ipa | head
```

- 结构必须为 `Payload/JxxOTP.app/...`；`zip -qry` 中 `-y` 保留符号链接、`-r` 递归、`-q` 静默。置信度：高。
- 备选（macOS）：`ditto -c -k --sequesterRsrc --keepParent Payload JxxOTP-unsigned.ipa`；与 zip 方案择一即可。当前 workflow 的 zip 方案可用。置信度：高。
- `APP_PATH` 与 workflow 中 `.../Release-iphoneos/JxxOTP.app` 一致；`cp -R` + `zip` 后 IPA 可被 Sideloadly/AltStore 识别为有效未签名包。置信度：中高（未在 macOS 实测）。

### 7.3 macos-15 / Xcode 16 与 iOS 17 deployment target

- `macos-15` GitHub runner 提供 Xcode 16.x，SDK 为 iOS 18.x；**deployment target 17.0 可正常构建**（Xcode 16 支持 iOS 12+ 部署目标）。`xcodebuild -version` 步骤可确认。置信度：中高。
- 若要严格用 iOS 17.5 SDK（而非 iOS 18 SDK），需 Xcode 15.4（如 `macos-14` runner 或 `maxim-lobanov/setup-xcode`/自装 Xcode）；对本项目未签名 IPA 非必需。置信度：中高。
- `macos-15` 是标准 GitHub-hosted 标签（公开仓可用）；`runs-on: macos-15` 无误。`brew install xcodegen` 可获得 2.4x；`timeout-minutes: 30` 充足。置信度：中高。
- 若 `xcodebuild -list` 无 scheme：说明 `xcodegen generate` 未生成/未运行；当前显式 `schemes` 已规避。置信度：高。

---

## 8. 其他易踩的 SwiftUI iOS 17 API

| API | 可用版本 | 结论 / 写法 | 置信度 |
|---|---|---|---|
| `.onChange(of:) { _, newValue in }` | iOS 17 | 正确（双参数闭包）；要求 `V: Equatable`，`PhotosPickerItem` 满足。单参数旧版在 17 仅弃用警告。若将来降 deployment 到 16，需改回单参数 | 高 |
| `.onChange(of:initial:_:)` | iOS 17 | `initial: true` 时首次出现也触发；可用 | 高 |
| `.contentTransition(.numericText())` | iOS 16 | 可用；`.numericText(value:)` 为 iOS 17 新重载；要配合 `.animation(_:value:)` 才会动画 | 高 |
| `ContentUnavailableView` | iOS 17 | 可用；`ContentUnavailableView("标题", systemImage: "tray", description: Text("..."))` 与 `ContentUnavailableView { Label } description: { } actions: { }` 均合法；当前 `TokenListView.swift` 用法可编译 | 高 |
| `@Environment(\.accessibilityReduceTransparency)` | iOS 13 | `Bool`，可用 | 高 |
| `.privacySensitive()` | iOS 15 | 可用（`privacySensitive(_ sensitive: Bool = true)`），仅影响截图/录屏隐私遮罩，不改变布局；当前多处使用正确 | 高 |
| `@Environment(\.dynamicTypeSize)` | iOS 15 | `DynamicTypeSize`；`.isAccessibilitySize` iOS 15+；可用 | 高 |
| `Rectangle().fill(.thinMaterial)` / `.fill(.ultraThinMaterial)` | iOS 15 | 可用；`Material` 符合 `ShapeStyle` | 高 |
| `Color(uiColor: .systemBackground)` | iOS 15 | 可用，需同时 `import UIKit`（或 SwiftUI 传递可见；当前文件已 import） | 高 |
| `.overlay { ... }` / `.background { ... }` / `.mask { ... }` | iOS 15 | 可用（ViewBuilder 闭包版） | 高 |
| `.accessibilityElement(children: .ignore)` | iOS 13 | 可用 | 高 |
| `ShareLink` / `ImageRenderer` / `Grid` / `ViewThatFits` / `LabeledContent` | iOS 16 | 可用 | 高 |
| `.scrollIndicators(.hidden)` / `.scrollDismissesKeyboard` | iOS 16 | 可用 | 高 |
| `.scrollBounceBehavior` | iOS 16.4 | 可用 | 高 |
| `.sensoryFeedback` / `.symbolEffect` / `@Observable` / `.toolbarTitleDisplayMode` / `ContentUnavailableView` | iOS 17 | 可用（`@Observable` 需 `import Observation`） | 高 |
| `.task(id:)` | iOS 15 | 可用；`id: Equatable`；`PhotosPickerItem?` 满足 | 高 |
| `withCheckedThrowingContinuation` / `Task` / `try await` | iOS 15 运行时 | 可用，Swift 5 模式无碍 | 高 |
| `.safeAreaInset` / `.controlSize` / `.buttonStyle(.borderedProminent)` / `.foregroundStyle` | iOS 15 | 可用 | 高 |
| `#Preview` | Xcode 15+ | `AddTokenFlowView.swift`、`ScannerScreen.swift`、`TokenFormView.swift`、`LinkImportView.swift` 使用；Xcode 16 可用；仅预览，不影响产物 | 高 |
| `AVCaptureVideoPreviewLayer.videoOrientation` | iOS 4–17（17 弃用） | 仅弃用警告；建议改用 `videoRotationAngle`（iOS 17） | 高 |

并发注意：`SWIFT_STRICT_CONCURRENCY: minimal` 下 `QRScannerController`、`AppLockController` 的闭包捕获不会报错；若改成 `targeted`/`complete`，非 `Sendable` 的 `self` 捕获可能升级为错误，需加 `@MainActor`/`@unchecked Sendable` 或改用 async 版本。**当前保持 `minimal` 即可。** 置信度：中高。

---

## 9. 本仓库静态审查结论（按文件）

- `JxxOTP/App/AppLockController.swift`：LocalAuthentication 写法正确；`LAError` 所有 case 存在；回调回主线程、generation 防旧回调、`invalidate` 处理合理。**无编译阻断。**
- `JxxOTP/Core/Clipboard.swift`：最初核对时使用 `UIPasteboard.general.string = value`（合法）；最终实现已升级为 `setItems([["public.utf8-plain-text": value]], options: [.localOnly: true, .expirationDate: ...])`，见 §2.3 的显式 UTI 写法（同样合法）。**无编译阻断。**
- `JxxOTP/Core/QRCodeService.swift`：KVC 经典写法、白底静区、`UIGraphicsImageRendererFormat.preferredRange = .standard` 均合法。**无编译阻断**；最终实现已采纳“先原生尺寸 `createCGImage`，再 `interpolationQuality = .none` 最近邻重绘放大”（见 4.1），避免 CI 线性采样导致边缘发虚。
- `JxxOTP/Views/Add/PhotoQRCodePicker.swift`：`PhotosPicker` + `loadTransferable(type: Data.self)` + `.task(id:)` + `CIDetector` 均合法；`PhotosPickerItem` 已确认 `Equatable`，故 `.task(id:)` 可用；无需相册权限描述（当前 Info.plist 未加，正确）。**无编译阻断。**
- `JxxOTP/Views/Add/QRScannerController.swift`：配置顺序、线程、权限、防重入均正确；`CameraPreviewView.layerClass` 用法正确；`AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) ?? AVCaptureDevice.default(for: .video)` 合法。**无编译阻断。** 体验注意：横屏预览方向（见 5.1）。
- `JxxOTP/Views/Add/ScannerScreen.swift`：`Color(uiColor:)`、`.fill(.ultraThinMaterial)`、`.mask`、`.onReceive`、`PhotoQRCodePicker` 泛型、`#Preview` 均合法。**无编译阻断。**
- `JxxOTP/Support/Info.plist`：`NSCameraUsageDescription`、`NSFaceIDUsageDescription` 已存在；`NSPhotoLibraryUsageDescription` 对 PhotosPicker **不必要**（仅在改用 `PHPhotoLibrary`/`PHAsset` 时添加）；`CFBundleDevelopmentRegion = zh-Hans` 与 `developmentLanguage` 一致；`UISupportedInterfaceOrientations`（iPhone 含横屏）与预览方向相关，非编译问题。**无需修改。**
- `project.yml`：语法、scheme、excludes、INFOPLIST_FILE、SWIFT_VERSION 均合法；`developmentLanguage: zh-Hans` 置信度中（不通过则改 `en`）。**无必须改动。**
- `.github/workflows/build-unsigned-ipa.yml`：xcodebuild 参数、产物路径、打包命令互相一致。**无必须改动。** 首次运行如需验证：`xcodegen generate` → `xcodebuild -list` → build → `test -d` 已覆盖。

### 仍需在 macOS 上确认的事项（非阻塞）

1. `xcodegen generate` 是否接受 `developmentLanguage: zh-Hans`（若报错改 `en`）。
2. `xcodebuild -scheme JxxOTP` 能找到共享 scheme（`xcodebuild -list`）。
3. 真机首次构建的弃用告警（`videoOrientation` 未用；`AVCaptureDevice.default(for:)` 正常）。
4. 最终 IPA 的 `Payload/JxxOTP.app` 结构与未签名状态（`unzip -l`、`codesign -dv` 预期失败）。
5. 真机扫码：预览方向、权限拒绝/恢复、后台返回、Face ID 弹窗后相机恢复；模拟器无法测相机，用相册/手动输入路径验证其余 UI。

---

## 10. 主要来源

- LocalAuthentication：<https://developer.apple.com/documentation/localauthentication/lacontext/canevaluatepolicy(_:error:)>、<https://developer.apple.com/documentation/localauthentication/lacontext/evaluatepolicy(_:localizedreason:reply:)>
- UIPasteboard：<https://developer.apple.com/documentation/uikit/uipasteboard/setitems(_:options:)>、<https://developer.apple.com/documentation/uikit/uipasteboard/optionskey>、<https://developer.apple.com/documentation/uikit/uipasteboard/typeautomatic>
- PhotosUI：<https://developer.apple.com/documentation/photosui/photospicker>、<https://developer.apple.com/documentation/photosui/photospickeritem>
- CoreImage：<https://developer.apple.com/documentation/coreimage/cidetector>、<https://developer.apple.com/documentation/coreimage/ciqrcodefeature>、<https://developer.apple.com/documentation/coreimage/cifilter>
- AVFoundation：<https://developer.apple.com/documentation/avfoundation/avcapturesession>、<https://developer.apple.com/documentation/avfoundation/avcapturemetadataoutput>、<https://developer.apple.com/documentation/avfoundation/avcapturedevice/requestaccess(for:completionhandler:)>
- SwiftUI：<https://developer.apple.com/documentation/swiftui/view/onchange(of:initial:_:)>、<https://developer.apple.com/documentation/swiftui/contentunavailableview>、<https://developer.apple.com/documentation/swiftui/view/contenttransition(_:)>、<https://developer.apple.com/documentation/swiftui/view/privacysensitive(_:)>、<https://developer.apple.com/documentation/swiftui/environmentvalues/accessibilityreducetransparency>、<https://developer.apple.com/documentation/swiftui/environmentvalues/dynamictypesize>
- XcodeGen：<https://github.com/yonaskolb/XcodeGen/blob/master/Docs/ProjectSpec.md>（本次网络抓取超时；字段结论来自已知 spec，标中置信度处建议首次生成时验证）
- GitHub runners：<https://github.com/actions/runner-images>
