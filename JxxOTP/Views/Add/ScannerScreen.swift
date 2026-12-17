import Combine
import SwiftUI
import UIKit

// MARK: - ScannerScreen

/// 扫码页：相机预览 + 取景框 + 相册识别 + 手动输入 / 粘贴链接入口。
///
/// - 相机权限：`notDetermined` 由 `QRScannerController` 请求；`denied` / `restricted` 展示引导与“前往系统设置”；
///   无相机（模拟器）展示友好提示；以上状态都可通过底部“相册 / 手动输入 / 粘贴链接”继续。
/// - 识别结果：统一 `OTPAuthURI.parse` → `ParsedOTPAuth` 交给上层进入确认表单；
///   解析失败停留本页显示中文错误，可“重新扫描”。
/// - 相册：`PhotosPicker` 选单张图片，`CIDetector` 识别二维码（无需相册权限描述）。
/// - 根视图 `.privacyShield()`。
struct ScannerScreen: View {
    let onParsed: (ParsedOTPAuth) -> Void
    let onManualEntry: () -> Void
    let onLinkEntry: () -> Void

    @StateObject private var controller = QRScannerController()
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.openURL) private var openURL

    @State private var errorMessage: String?
    /// 防止“扫码 + 相册”或重复回调导致同一结果被交付多次。
    @State private var isDelivering: Bool = false

    // MARK: - Body

    var body: some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground)
                .ignoresSafeArea()

            stageContent

            if let errorMessage {
                errorOverlay(errorMessage)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            bottomBar
        }
        .onAppear {
            controller.onCode = { code in
                process(rawCode: code)
            }
            controller.start()
        }
        .onDisappear {
            controller.onCode = nil
            controller.stop()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            // 从系统设置返回后重新检查权限并启动相机。
            controller.start()
        }
        .privacyShield()
    }

    // MARK: - 相机状态内容

    @ViewBuilder
    private var stageContent: some View {
        switch controller.state {
        case .ready:
            cameraView
        case .idle, .requesting:
            pendingView
        case .denied:
            cameraMessageCard(
                icon: "camera.fill",
                title: "无法访问相机",
                message: "请在系统设置中允许 Jxx OTP 使用相机，或改用下方的“相册”“手动输入”“粘贴链接”。",
                showsSettingsButton: true
            )
        case .restricted:
            cameraMessageCard(
                icon: "camera.fill",
                title: "相机访问受限",
                message: "当前设备限制了相机访问。请在系统设置中检查 Jxx OTP 的相机权限，或改用下方的“相册”“手动输入”“粘贴链接”。",
                showsSettingsButton: true
            )
        case .unavailable(let message):
            cameraMessageCard(
                icon: "camera.fill",
                title: "无法使用相机",
                message: message,
                showsSettingsButton: false
            )
        }
    }

    private var cameraView: some View {
        CameraPreviewRepresentable(session: controller.session)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                ScannerFrameOverlay()
            }
            .background(Color.black)
    }

    private var pendingView: some View {
        VStack(spacing: 14) {
            ProgressView()
            Text(controller.state == .requesting ? "正在请求相机权限…" : "正在准备相机…")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func cameraMessageCard(
        icon: String,
        title: String,
        message: String,
        showsSettingsButton: Bool
    ) -> some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 14) {
                    Image(systemName: icon)
                        .font(.system(size: 42, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                    Text(title)
                        .font(.title3.weight(.semibold))
                        .multilineTextAlignment(.center)
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    if showsSettingsButton {
                        Button {
                            openSystemSettings()
                        } label: {
                            Label("前往系统设置", systemImage: "gearshape")
                                .font(.headline)
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .accessibilityLabel("前往系统设置开启相机权限")
                    }
                    VStack(spacing: 10) {
                        Button {
                            onManualEntry()
                        } label: {
                            Label("改为手动输入", systemImage: "keyboard")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .accessibilityLabel("改为手动输入")

                        Button {
                            onLinkEntry()
                        } label: {
                            Label("粘贴链接", systemImage: "link")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .accessibilityLabel("粘贴 otpauth 链接")
                    }
                    Text("也可以从下方“相册”选择二维码图片。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(24)
                .frame(maxWidth: 360)
                .background {
                    cardBackground
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.8)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .center)
            }
        }
    }

    // MARK: - 错误浮层

    private func errorOverlay(_ message: String) -> some View {
        VStack {
            Spacer(minLength: 0)
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title2)
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
                Text(message)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                // 相机已识别到内容并停止（等待重扫）时提供“重新扫描”；
                // 相机仍在扫描（例如相册图片未识别）时只需关闭提示，扫描不受影响。
                if controller.state == .ready && controller.isAwaitingRetry {
                    Button("重新扫描") {
                        retryScan()
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityLabel("重新扫描二维码")
                } else {
                    Button("知道了") {
                        errorMessage = nil
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("关闭错误提示")
                }
            }
            .padding(20)
            .frame(maxWidth: 360)
            .background {
                errorCardBackground
            }
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.8)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
        .transition(.opacity)
    }

    // MARK: - 底部操作栏

    private var bottomBar: some View {
        HStack(spacing: 10) {
            albumPickerButton
            if controller.state == .ready {
                // 相机可用时：底部同时提供“手动输入 / 粘贴链接”。
                manualEntryButton
                linkEntryButton
            }
            // 相机不可用（拒绝 / 受限 / 无相机）时，卡片内已提供“改为手动输入 / 粘贴链接”，
            // 底部只保留“相册”入口，避免重复。
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background {
            bottomBarBackground
        }
    }

    private var albumPickerButton: some View {
        PhotoQRCodePicker(
            onCode: { code in
                process(rawCode: code)
            },
            onError: { message in
                errorMessage = message
            }
        ) {
            ScannerActionLabel(title: "相册", systemImage: "photo.on.rectangle")
        }
        .accessibilityLabel("从相册选择二维码图片")
    }

    private var manualEntryButton: some View {
        Button {
            onManualEntry()
        } label: {
            ScannerActionLabel(title: "手动输入", systemImage: "keyboard")
        }
        .buttonStyle(.plain)
        .accessibilityLabel("改为手动输入")
    }

    private var linkEntryButton: some View {
        Button {
            onLinkEntry()
        } label: {
            ScannerActionLabel(title: "粘贴链接", systemImage: "link")
        }
        .buttonStyle(.plain)
        .accessibilityLabel("粘贴 otpauth 链接")
    }

    // MARK: - 背景 / 卡片

    @ViewBuilder
    private var bottomBarBackground: some View {
        if reduceTransparency {
            Color(uiColor: .systemGroupedBackground)
                .ignoresSafeArea(edges: .bottom)
        } else {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea(edges: .bottom)
        }
    }

    @ViewBuilder
    private var cardBackground: some View {
        if reduceTransparency {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        } else {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(.ultraThinMaterial)
        }
    }

    @ViewBuilder
    private var errorCardBackground: some View {
        if reduceTransparency {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        } else {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(.ultraThinMaterial)
        }
    }

    // MARK: - 行为

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }

    /// 扫码与相册识别共用的处理：解析 `otpauth://` → 进入表单；失败停留本页并显示具体原因。
    private func process(rawCode: String) {
        guard !isDelivering else { return }
        let trimmed = rawCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "二维码内容为空，请重新扫描或换一张图片。"
            return
        }
        do {
            let parsed = try OTPAuthURI.parse(trimmed)
            isDelivering = true
            errorMessage = nil
            onParsed(parsed)
        } catch {
            errorMessage = "无法识别该二维码：\(AddFlowErrorText.message(for: error))"
        }
    }

    private func retryScan() {
        errorMessage = nil
        isDelivering = false
        controller.resetForNewScan()
    }
}

// MARK: - ScannerFrameOverlay

/// 取景框 + 中文提示。使用 even-odd 遮罩在暗化层上“挖”出扫描区域。
private struct ScannerFrameOverlay: View {
    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height) * 0.68
            let center = CGPoint(x: proxy.size.width / 2, y: proxy.size.height * 0.40)
            let hintY = min(center.y + side / 2 + 40, proxy.size.height - 44)

            ZStack {
                Color.black.opacity(0.42)
                    .mask {
                        ZStack {
                            Rectangle()
                                .fill(Color.black)
                            RoundedRectangle(cornerRadius: 28, style: .continuous)
                                .frame(width: side, height: side)
                                .position(center)
                                .blendMode(.destinationOut)
                        }
                        .compositingGroup()
                    }

                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.95), lineWidth: 2.5)
                    .frame(width: side, height: side)
                    .position(center)

                VStack(spacing: 6) {
                    Text("将二维码放入框内")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("识别后需确认信息再保存")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.82))
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .position(x: proxy.size.width / 2, y: hintY)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - ScannerActionLabel

/// 扫码页底部操作项（相册 / 手动输入 / 粘贴链接）。
private struct ScannerActionLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.title3)
                .accessibilityHidden(true)
            Text(title)
                .font(.footnote.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 56)
        .foregroundStyle(Color.primary)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Preview

#Preview("扫码") {
    NavigationStack {
        ScannerScreen(
            onParsed: { _ in },
            onManualEntry: {},
            onLinkEntry: {}
        )
        .navigationTitle("扫码添加")
        .navigationBarTitleDisplayMode(.inline)
    }
    .environmentObject(AppLockController())
}
