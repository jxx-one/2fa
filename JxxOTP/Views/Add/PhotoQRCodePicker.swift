import CoreImage
import PhotosUI
import SwiftUI
import UIKit

// MARK: - PhotoQRCodeError

/// 相册二维码识别错误。文案均为中文，不包含图片内容或密钥。
enum PhotoQRCodeError: LocalizedError, Equatable {
    case invalidImage
    case loadFailed
    case noQRCode
    case detectorUnavailable

    var errorDescription: String? {
        switch self {
        case .invalidImage:
            return "无法读取所选图片，请重新选择。"
        case .loadFailed:
            return "无法加载所选图片，请重试或换一张图片。"
        case .noQRCode:
            return "未在图片中找到二维码，请换一张更清晰的二维码图片。"
        case .detectorUnavailable:
            return "当前设备无法识别图片中的二维码，请改用扫码、粘贴链接或手动输入。"
        }
    }
}

// MARK: - PhotoQRCodeRecognizer

/// 从单张图片中识别二维码（`CIDetector` + `CIQRCodeFeature`）。
/// 纯同步、线程安全，适合在后台队列调用；不依赖相册权限。
enum PhotoQRCodeRecognizer {

    /// 从图片数据识别二维码字符串。未识别或图片无效时抛出 `PhotoQRCodeError`。
    static func recognize(imageData: Data) throws -> String {
        guard let image = UIImage(data: imageData) else {
            throw PhotoQRCodeError.invalidImage
        }
        return try recognize(image: image)
    }

    /// 从 `UIImage` 识别二维码字符串。先按最长边 1600 归一化（同时应用方向、白底），
    /// 失败后再尝试原图，兼顾大图与小图。
    static func recognize(image: UIImage) throws -> String {
        guard let detector = CIDetector(
            ofType: CIDetectorTypeQRCode,
            context: nil,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        ) else {
            throw PhotoQRCodeError.detectorUnavailable
        }

        if let normalized = normalizedImage(from: image, maxDimension: 1600),
           let code = detectQRCode(in: normalized, detector: detector) {
            return code
        }
        if let code = detectQRCode(in: image, detector: detector) {
            return code
        }
        throw PhotoQRCodeError.noQRCode
    }

    // MARK: - 识别

    private static func detectQRCode(in image: UIImage, detector: CIDetector) -> String? {
        guard let cgImage = image.cgImage else { return nil }
        let ciImage = CIImage(cgImage: cgImage)
        let features = detector.features(in: ciImage)
        for feature in features {
            if let qrFeature = feature as? CIQRCodeFeature,
               let message = qrFeature.messageString,
               !message.isEmpty {
                return message
            }
        }
        return nil
    }

    // MARK: - 归一化

    /// 把图片重绘为方向向上、白底、最长边不超过 `maxDimension` 的位图。
    /// 大图先缩放可显著提高 `CIDetector` 的识别成功率，也避免一次解码占用过多内存。
    private static func normalizedImage(from image: UIImage, maxDimension: CGFloat) -> UIImage? {
        let pixelWidth = image.size.width * image.scale
        let pixelHeight = image.size.height * image.scale
        guard pixelWidth >= 1, pixelHeight >= 1 else { return nil }

        let longestSide = max(pixelWidth, pixelHeight)
        let ratio = min(1, maxDimension / longestSide)
        let targetSize = CGSize(
            width: max(1, (pixelWidth * ratio).rounded()),
            height: max(1, (pixelHeight * ratio).rounded())
        )

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { context in
            UIColor.white.setFill()
            context.cgContext.fill(CGRect(origin: .zero, size: targetSize))
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
}

// MARK: - PhotoQRCodePicker

/// 相册二维码选择器：`PhotosPicker` 选单张图片 → 后台加载并识别 → 回调二维码字符串。
///
/// - 使用 `PhotosPicker`（PHPicker），**不需要** `NSPhotoLibraryUsageDescription`，也不请求相册权限；
/// - 识别成功回调 `onCode`，加载失败 / 未识别回调 `onError`（中文文案）；
/// - 处理中禁用按钮并显示进度，完成后自动清空选择，便于重复选择同一张图片。
struct PhotoQRCodePicker<Label: View>: View {
    let onCode: (String) -> Void
    let onError: (String) -> Void
    private let label: () -> Label

    @State private var selectedItem: PhotosPickerItem?
    @State private var isProcessing: Bool = false

    init(
        onCode: @escaping (String) -> Void,
        onError: @escaping (String) -> Void,
        @ViewBuilder label: @escaping () -> Label
    ) {
        self.onCode = onCode
        self.onError = onError
        self.label = label
    }

    var body: some View {
        PhotosPicker(selection: $selectedItem, matching: .images) {
            label()
                .opacity(isProcessing ? 0.55 : 1)
                .overlay {
                    if isProcessing {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
        }
        .disabled(isProcessing)
        .task(id: selectedItem) {
            await handleSelection()
        }
    }

    // MARK: - 选择与识别

    @MainActor
    private func handleSelection() async {
        guard let item = selectedItem else { return }
        isProcessing = true
        defer {
            isProcessing = false
            // 清空选择，确保下次可以再次选择同一张图片。
            selectedItem = nil
        }

        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                throw PhotoQRCodeError.loadFailed
            }
            let code = try await recognizeQRCode(from: data)
            onCode(code)
        } catch is CancellationError {
            // 视图已消失或选择了新图片，忽略本次结果。
        } catch let error as PhotoQRCodeError {
            onError(error.errorDescription ?? "识别图片失败，请重试。")
        } catch {
            onError("无法加载所选图片，请重试或换一张图片。")
        }
    }

    /// 把图片解码与 `CIDetector` 识别放到后台队列，避免阻塞主线程。
    private func recognizeQRCode(from data: Data) async throws -> String {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let code = try PhotoQRCodeRecognizer.recognize(imageData: data)
                    continuation.resume(returning: code)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
