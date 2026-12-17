import CoreImage
import UIKit

// MARK: - 错误

/// 二维码生成错误。错误描述均为中文，且不包含任何密钥或 URI 原文。
enum QRCodeError: LocalizedError {
    case generationFailed

    var errorDescription: String? {
        switch self {
        case .generationFailed:
            return "无法生成二维码，请稍后重试或改用链接分享。"
        }
    }
}

// MARK: - 二维码服务

/// 使用 CoreImage 经典 `CIQRCodeGenerator` 生成可扫描的二维码图片。
///
/// 实现要点：
/// - 通过 KVC（`CIFilter(name:)` + `inputMessage` / `inputCorrectionLevel`）调用，iPhone / iPad 通用，不依赖
///   `CIFilter.qrCodeGenerator()` 这类类型化封装。
/// - 纠错级别固定 `"M"`；输入为 UTF-8 `Data`。
/// - 输出先平移到原点（CI 输出的 extent 原点可能非零），再按整数倍最近邻放大，避免边缘发虚。
/// - 用 `UIGraphicsImageRenderer` 绘制到固定白底画布：四边静区 ≥ 4 个模块，`format.scale = 1`，不透明。
/// - 失败统一 `throw QRCodeError.generationFailed`，不打印任何输入内容，不写磁盘。
enum QRCodeService {

    // MARK: 常量

    /// 每个二维码模块的整数放大倍数。10 倍可让常见长度 URI 的二维码达到数百像素，同时保持边缘锐利。
    private static let moduleScale: CGFloat = 10

    /// 四边静区（quiet zone）：至少 4 个模块，保证扫码器可靠识别。
    /// 10 pt / 模块时为 4 × 10 = 40 pt（显示到约 260 pt 的二维码卡片上时约合 14–15 pt）。
    private static let quietZone: CGFloat = 4 * moduleScale

    /// 复用 CIContext（线程安全），避免每次生成都创建渲染上下文。
    private static let ciContext = CIContext()

    // MARK: 生成

    /// 生成黑码白底、带静区、整数放大后的二维码图片。
    ///
    /// - Parameter string: 待编码的文本，例如 `otpauth://totp/...` 链接。
    /// - Returns: 固定白底、不透明、`scale == 1` 的 `UIImage`；像素尺寸随内容长度变化（常见约 500–800 px）。
    /// - Throws: `QRCodeError.generationFailed`（输入为空、过滤器不可用、输出无效或超出二维码容量等）。
    static func generate(from string: String) throws -> UIImage {
        let message = Data(string.utf8)
        guard !message.isEmpty else { throw QRCodeError.generationFailed }

        guard let filter = CIFilter(name: "CIQRCodeGenerator") else {
            throw QRCodeError.generationFailed
        }
        filter.setValue(message, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")

        guard let output = filter.outputImage else {
            throw QRCodeError.generationFailed
        }

        // CI 输出的 extent 原点可能非零：先平移到原点，并生成原生尺寸（每模块约 1 像素）的位图。
        let extent = output.extent
        guard !extent.isNull, !extent.isInfinite,
              extent.width >= 1, extent.height >= 1 else {
            throw QRCodeError.generationFailed
        }
        let normalized = output.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))

        guard let nativeCGImage = ciContext.createCGImage(normalized, from: normalized.extent) else {
            throw QRCodeError.generationFailed
        }
        guard nativeCGImage.width > 0, nativeCGImage.height > 0 else {
            throw QRCodeError.generationFailed
        }

        // 用 UIKit 位图上下文按整数倍、最近邻（interpolationQuality = .none）放大：
        // 比在 CI 阶段做仿射放大更能保持二维码模块边缘锐利，避免线性采样造成的发虚。
        let integerScale = max(1, Int(moduleScale))
        let qrSize = CGSize(
            width: CGFloat(nativeCGImage.width * integerScale),
            height: CGFloat(nativeCGImage.height * integerScale)
        )
        let canvasSize = CGSize(width: qrSize.width + quietZone * 2, height: qrSize.height + quietZone * 2)

        // scale = 1：1 像素 = 1 点，避免生成超大位图；opaque = true：固定白底、无透明通道。
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard

        let renderer = UIGraphicsImageRenderer(size: canvasSize, format: format)
        let image = renderer.image { context in
            let cgContext = context.cgContext
            UIColor.white.setFill()
            cgContext.fill(CGRect(origin: .zero, size: canvasSize))
            cgContext.interpolationQuality = .none
            // 用 UIImage.draw 在 UIKit 坐标系中按整数倍像素放大绘制，方向正确，不做平滑。
            UIImage(cgImage: nativeCGImage).draw(in: CGRect(origin: CGPoint(x: quietZone, y: quietZone), size: qrSize))
        }
        return image
    }
}
