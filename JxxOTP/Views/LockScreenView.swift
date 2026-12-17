import SwiftUI
import UIKit

/// 锁定界面：只展示锁标识与解锁入口，绝不展示任何账户信息或验证码。
/// 遮罩由 RootView 的 `.privacyShield()` 统一提供。
struct LockScreenView: View {
    @EnvironmentObject private var appLock: AppLockController
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ScaledMetric(relativeTo: .largeTitle) private var badgeSize: CGFloat = 92
    @ScaledMetric(relativeTo: .largeTitle) private var badgeIconSize: CGFloat = 38

    var body: some View {
        ZStack {
            AppBackgroundView()

            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: 22) {
                        badge
                        titleBlock
                        if let message = appLock.authErrorMessage {
                            errorNotice(message)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                        unlockButton
                        footer
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 36)
                    .frame(maxWidth: 460)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .center)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: appLock.authErrorMessage)
    }

    // MARK: - 锁标识

    private var badge: some View {
        ZStack {
            badgeBackground
                .frame(width: badgeDiameter, height: badgeDiameter)
                .overlay(
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8)
                )
                .shadow(color: Color.black.opacity(0.10), radius: 18, x: 0, y: 8)

            Image(systemName: "lock.fill")
                .font(.system(size: badgeIconDiameter, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
        }
        // 下方标题已读出“应用已锁定”，锁标识仅作装饰，避免重复朗读。
        .accessibilityHidden(true)
    }

    private var badgeDiameter: CGFloat {
        min(badgeSize, 132)
    }

    private var badgeIconDiameter: CGFloat {
        min(badgeIconSize, 56)
    }

    @ViewBuilder
    private var badgeBackground: some View {
        if reduceTransparency {
            Circle().fill(Color(uiColor: .secondarySystemGroupedBackground))
        } else {
            Circle().fill(.ultraThinMaterial)
        }
    }

    // MARK: - 文案

    private var titleBlock: some View {
        VStack(spacing: 8) {
            Text(AppConfig.productName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)

            Text("应用已锁定")
                .font(.largeTitle.bold())
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Text("使用 Face ID / Touch ID 或设备密码解锁")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func errorNotice(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.orange)
                .accessibilityHidden(true)

            Text(message)
                .font(.footnote)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.orange.opacity(0.12))
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("解锁提示：\(message)")
    }

    // MARK: - 解锁按钮

    private var unlockButton: some View {
        Button {
            appLock.authenticate()
        } label: {
            HStack(spacing: 8) {
                if appLock.isAuthenticating {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                    Text("验证中…")
                } else {
                    Image(systemName: "faceid")
                        .font(.system(size: 17, weight: .semibold))
                        .accessibilityHidden(true)
                    Text("解锁")
                }
            }
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.accentColor.opacity(appLock.isAuthenticating ? 0.72 : 1))
            )
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(appLock.isAuthenticating)
        .accessibilityLabel(appLock.isAuthenticating ? "正在验证" : "解锁 Jxx OTP")
        .accessibilityHint(appLock.isAuthenticating ? "" : "使用 Face ID、Touch ID 或设备密码")
    }

    // MARK: - 页脚

    private var footer: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.shield")
                .font(.caption)
                .accessibilityHidden(true)
            Text("密钥仅保存在本机，解锁后查看验证码")
                .font(.caption)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }
}
