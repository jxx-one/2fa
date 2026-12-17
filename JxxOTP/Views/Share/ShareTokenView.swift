import SwiftUI
import UIKit

// MARK: - 分享面板负载

/// 交给系统分享面板的负载；每次分享都生成新的 UUID，作为 `.sheet(item:)` 的标识。
/// 同一时刻只保留一个 payload，避免同时弹出两个系统分享面板。
private struct ShareActivityPayload: Identifiable {
    enum Kind {
        case qrCodeImage(UIImage)
        case link(String)
    }

    let id = UUID()
    let kind: Kind

    var activityItems: [Any] {
        switch kind {
        case .qrCodeImage(let image):
            return [image]
        case .link(let uri):
            return [uri]
        }
    }
}

// MARK: - 分享账户

/// 账户分享 sheet。
///
/// 流程：
/// 1. 未确认（`hasConfirmed == false`）：只显示强制安全警告页；不生成、不展示、不复制、不分享 URI 或二维码。
/// 2. 用户点“我已知晓，继续分享”后：`OTPAuthURI.build` → `QRCodeService.generate` → 展示发行方/账户名、
///    白底二维码、链接文本与操作按钮。
/// 3. 分享二维码图片 / 分享链接统一走 `.sheet(item:)` 弹出 `ActivityView`，同一时刻只弹一个。
///
/// 隐私：不打印 secret / URI，不写磁盘；二维码区域与链接区域 `.privacySensitive()`；
/// 整个 sheet 根视图（包括分享面板 sheet）`.privacyShield()`。
struct ShareTokenView: View {

    // MARK: - 输入

    let token: Token

    // MARK: - 环境

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    // MARK: - 状态

    /// 是否已通过强制安全警告；确认前不生成任何分享内容。
    @State private var hasConfirmed = false
    /// 生成的 otpauth:// 链接（仅在确认后存在）。
    @State private var uri: String?
    /// 生成链接失败时的中文说明（不含 secret）。
    @State private var linkErrorMessage: String?
    /// 生成的二维码图片（仅在确认且链接生成成功后存在）。
    @State private var qrImage: UIImage?
    /// 生成二维码失败时的中文说明（不含 secret）。
    @State private var qrErrorMessage: String?
    /// 复制链接后的短暂内联反馈。
    @State private var didCopyLink = false
    /// 复制反馈自动复位任务。
    @State private var copyFeedbackTask: Task<Void, Never>?
    /// 当前系统分享面板的负载；非 nil 时弹出分享面板。
    @State private var shareActivity: ShareActivityPayload?

    // MARK: - 初始化

    init(token: Token) {
        self.token = token
    }

    // MARK: - 布局

    var body: some View {
        NavigationStack {
            Group {
                if hasConfirmed {
                    contentPage
                } else {
                    warningPage
                }
            }
            .navigationTitle(hasConfirmed ? "分享账户" : "安全提示")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if hasConfirmed {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("关闭") { dismiss() }
                            .font(.body.weight(.medium))
                            .accessibilityLabel("关闭分享")
                    }
                }
            }
        }
        .presentationDragIndicator(.visible)
        .privacyShield()
        .sheet(item: $shareActivity) { payload in
            ActivityView(activityItems: payload.activityItems) {
                shareActivity = nil
            }
            .privacyShield()
        }
        .onChange(of: token.id) { _, _ in
            // 极端情况下同一视图被复用到另一个账户：回到未确认状态，避免展示/分享到旧账户的内容。
            resetForNewToken()
        }
        .onDisappear {
            copyFeedbackTask?.cancel()
            copyFeedbackTask = nil
        }
    }

    // MARK: - 安全警告页（确认前）

    private var warningPage: some View {
        ScrollView {
            VStack(spacing: 18) {
                warningHeader
                warningCard
                Text("不确定对方是否可信？请点“取消”，不要分享。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            warningActionBar
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
    }

    private var warningHeader: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.orange.opacity(reduceTransparency ? 0.22 : 0.16))
                    .frame(width: 92, height: 92)
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(.orange)
            }
            .accessibilityHidden(true)

            Text("分享前请注意")
                .font(.title2.weight(.bold))
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)

            Text("分享这个账户，就等于分享它的密钥。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 4)
        .frame(maxWidth: .infinity)
    }

    private var warningCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            WarningPointRow(symbol: "qrcode", text: "二维码和 otpauth:// 链接中包含账户密钥（secret）。")
            WarningPointRow(symbol: "key.fill", text: "任何获得它的人都可以生成这个账户的验证码。")
            WarningPointRow(symbol: "person.2.fill", text: "请仅分享给你信任的人或可信的验证器。")
            WarningPointRow(symbol: "eye.slash.fill", text: "请勿公开发布、截图或转发到群聊。")
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ShareCardBackground(cornerRadius: 24))
    }

    private var warningActionBar: some View {
        VStack(spacing: 10) {
            Button {
                confirmAndContinue()
            } label: {
                Label("我已知晓，继续分享", systemImage: "checkmark.shield.fill")
                    .font(.body.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityHint("确认后才会生成并显示二维码与分享链接")

            Button {
                dismiss()
            } label: {
                Text("取消")
                    .font(.body.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityLabel("取消分享")
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(ShareBottomBarBackground())
    }

    // MARK: - 已确认：分享内容页

    private var contentPage: some View {
        ScrollView {
            VStack(spacing: 16) {
                tokenHeader

                if uri == nil {
                    linkErrorCard
                } else {
                    qrSection
                    securityReminder
                    actionSection
                    if let uri {
                        linkSection(uri: uri)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 28)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
    }

    private var tokenHeader: some View {
        VStack(spacing: 6) {
            Text(displayIssuer)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Text(displayAccount)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Text("\(token.algorithm.displayName) · \(token.digits) 位验证码 · \(token.period) 秒")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    // MARK: 二维码区域

    @ViewBuilder
    private var qrSection: some View {
        if let qrImage {
            VStack(spacing: 10) {
                Image(uiImage: qrImage)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 260, height: 260)
                    .accessibilityLabel("\(displayIssuer) \(displayAccount) 的 otpauth 二维码")
                    .accessibilityHint("包含账户密钥，请勿公开分享")
                    .padding(16)
                    .background(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .fill(Color.white)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(Color.black.opacity(0.06), lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.12), radius: 16, x: 0, y: 6)
                    .privacySensitive()

                Text("在验证器中扫描二维码即可添加账户")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
        } else if qrErrorMessage != nil {
            qrErrorCard
        } else {
            qrLoadingCard
        }
    }

    private var qrErrorCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(.orange)
                .accessibilityHidden(true)

            Text("二维码生成失败")
                .font(.headline)
                .multilineTextAlignment(.center)

            Text(qrErrorMessage ?? "请稍后重试，或改用链接分享。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Text("仍可复制或分享链接：在验证器中粘贴链接即可添加账户。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                retryContentGeneration()
            } label: {
                Label("重试生成二维码", systemImage: "arrow.clockwise")
                    .font(.body.weight(.medium))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(ShareCardBackground())
    }

    private var qrLoadingCard: some View {
        VStack(spacing: 10) {
            ProgressView()
            Text("正在生成二维码…")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(ShareCardBackground())
    }

    // MARK: 安全提示

    private var securityReminder: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.orange)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text("请勿公开分享此二维码/链接")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text("二维码和链接中包含账户密钥，任何获得它的人都可以生成验证码。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.orange.opacity(reduceTransparency ? 0.20 : 0.13))
        )
        .accessibilityElement(children: .combine)
    }

    // MARK: 操作按钮

    private var actionSection: some View {
        VStack(spacing: 10) {
            copyLinkButton
            if qrImage != nil {
                shareQRCodeButton
            }
            shareLinkButton
        }
    }

    private var copyLinkButton: some View {
        Button {
            copyLink()
        } label: {
            Label(copyButtonTitle, systemImage: copyButtonSymbol)
                .font(.body.weight(.semibold))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityLabel(copyButtonTitle)
        .accessibilityHint("复制包含账户密钥的 otpauth:// 链接")
    }

    private var shareQRCodeButton: some View {
        Button {
            presentQRCodeShare()
        } label: {
            Label("分享二维码图片", systemImage: "square.and.arrow.up")
                .font(.body.weight(.medium))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityLabel("分享二维码图片")
    }

    private var shareLinkButton: some View {
        Button {
            presentLinkShare()
        } label: {
            Label("分享链接", systemImage: "square.and.arrow.up")
                .font(.body.weight(.medium))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityLabel("分享 otpauth 链接")
    }

    // MARK: 链接文本

    private func linkSection(uri: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "link")
                    .accessibilityHidden(true)
                Text("otpauth:// 链接")
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)

            Text(uri)
                .font(.system(.footnote, design: .monospaced))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .privacySensitive()

            Text("长按链接可选中并复制。请勿公开粘贴。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ShareCardBackground())
    }

    // MARK: 链接生成失败占位

    private var linkErrorCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 32, weight: .semibold))
                .foregroundStyle(.orange)
                .accessibilityHidden(true)

            Text("无法生成分享链接")
                .font(.headline)
                .multilineTextAlignment(.center)

            Text(linkErrorMessage ?? "请稍后重试。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                retryContentGeneration()
            } label: {
                Label("重试", systemImage: "arrow.clockwise")
                    .font(.body.weight(.medium))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .padding(22)
        .frame(maxWidth: .infinity)
        .background(ShareCardBackground())
    }

    // MARK: - 展示用文案

    /// 复制按钮标题：复制成功后短暂变为“已复制链接”。
    private var copyButtonTitle: String {
        didCopyLink ? "已复制链接" : "复制链接"
    }

    /// 复制按钮图标：复制成功后短暂变为对勾。
    private var copyButtonSymbol: String {
        didCopyLink ? "checkmark.circle.fill" : "doc.on.doc"
    }

    private var displayIssuer: String {
        let trimmed = token.issuer.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? AppConfig.defaultIssuer : trimmed
    }

    private var displayAccount: String {
        let trimmed = token.account.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "未填写账户名" : trimmed
    }

    // MARK: - 操作

    /// 用户确认安全警告：切换页面并生成分享内容（此前绝不生成 URI / 二维码）。
    private func confirmAndContinue() {
        guard !hasConfirmed else { return }
        hasConfirmed = true
        prepareShareContent()
    }

    /// 重试生成链接与二维码（仅确认后可用）。
    private func retryContentGeneration() {
        guard hasConfirmed else { return }
        prepareShareContent()
    }

    /// 生成 URI → 二维码。URI 失败时不生成二维码；二维码失败时保留 URI，仍可复制/分享链接。
    private func prepareShareContent() {
        guard hasConfirmed else { return }

        copyFeedbackTask?.cancel()
        copyFeedbackTask = nil
        didCopyLink = false

        do {
            let builtURI = try OTPAuthURI.build(for: token)
            uri = builtURI
            linkErrorMessage = nil

            do {
                qrImage = try QRCodeService.generate(from: builtURI)
                qrErrorMessage = nil
            } catch {
                qrImage = nil
                qrErrorMessage = Self.describeQRCodeError(error)
            }
        } catch {
            uri = nil
            qrImage = nil
            qrErrorMessage = nil
            linkErrorMessage = Self.describeLinkError(error)
        }
    }

    /// 复制 otpauth:// 链接，并给出短暂的内联 + 无障碍反馈。
    private func copyLink() {
        guard let uri, !uri.isEmpty else { return }
        Clipboard.copy(uri)
        didCopyLink = true
        UIAccessibility.post(notification: .announcement, argument: "已复制链接")

        copyFeedbackTask?.cancel()
        copyFeedbackTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled else { return }
            didCopyLink = false
        }
    }

    private func presentQRCodeShare() {
        guard let qrImage else { return }
        shareActivity = ShareActivityPayload(kind: .qrCodeImage(qrImage))
    }

    private func presentLinkShare() {
        guard let uri, !uri.isEmpty else { return }
        shareActivity = ShareActivityPayload(kind: .link(uri))
    }

    /// 同一视图切换到另一个账户时回到未确认状态并清空所有已生成内容。
    private func resetForNewToken() {
        copyFeedbackTask?.cancel()
        copyFeedbackTask = nil
        shareActivity = nil
        hasConfirmed = false
        uri = nil
        linkErrorMessage = nil
        qrImage = nil
        qrErrorMessage = nil
        didCopyLink = false
    }

    // MARK: - 错误文案（保证为中文，且不包含 secret）

    /// 链接生成失败说明：只使用 `OTPAuthURIError` 自带的中文描述，不拼接系统或未知错误信息。
    private static func describeLinkError(_ error: Error) -> String {
        if let uriError = error as? OTPAuthURIError,
           let description = uriError.errorDescription,
           !description.isEmpty {
            return description
        }
        return "无法生成分享链接，请稍后重试。"
    }

    /// 二维码生成失败说明：只使用 `QRCodeError` 自带的中文描述。
    private static func describeQRCodeError(_ error: Error) -> String {
        if let qrError = error as? QRCodeError,
           let description = qrError.errorDescription,
           !description.isEmpty {
            return description
        }
        return "无法生成二维码，请稍后重试或改用链接分享。"
    }
}

// MARK: - 卡片背景

/// 分享页卡片背景：常规为 `.ultraThinMaterial`，降低透明度时改用不透明分组背景；带细描边。
private struct ShareCardBackground: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var cornerRadius: CGFloat = 22

    var body: some View {
        Group {
            if reduceTransparency {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemGroupedBackground))
            } else {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.ultraThinMaterial)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        }
    }
}

// MARK: - 警告条目

/// 安全警告页的一条说明：橙色图标 + 文案；动态字体下自动换行。
private struct WarningPointRow: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.orange)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.orange.opacity(0.14)))
                .accessibilityHidden(true)

            Text(text)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 底部操作栏背景

/// 警告页底部固定操作栏的背景：常规为系统栏材质，降低透明度时改用不透明分组背景；
/// 背景延伸至底部安全区（Home Indicator 下方），避免出现断层。
private struct ShareBottomBarBackground: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Group {
            if reduceTransparency {
                Color(uiColor: .systemGroupedBackground)
            } else {
                Rectangle()
                    .fill(.ultraThinMaterial)
            }
        }
        .ignoresSafeArea(edges: .bottom)
    }
}
