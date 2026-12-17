import SwiftUI
import UIKit

// MARK: - privacyShield

extension View {
    /// 当 `appLock.isObscured` 为 true 时，在最上层覆盖全屏遮罩（降低透明度时改用不透明背景），
    /// 防止 App 切换器/后台快照泄露验证码或二维码。根视图与所有 sheet 根视图都应使用。
    func privacyShield() -> some View {
        modifier(PrivacyShieldModifier())
    }
}

// MARK: - PrivacyShieldModifier

private struct PrivacyShieldModifier: ViewModifier {
    @EnvironmentObject private var appLock: AppLockController
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        content.overlay {
            ZStack {
                if appLock.isObscured {
                    PrivacyShieldOverlay(reduceTransparency: reduceTransparency)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.12), value: appLock.isObscured)
        }
    }
}

// MARK: - PrivacyShieldOverlay

/// 全屏遮罩：材质（或降低透明度时的不透明背景）+ 锁图标 + 产品名；阻挡一切触摸。
/// 不读取、不显示任何 secret / 验证码。
private struct PrivacyShieldOverlay: View {
    let reduceTransparency: Bool

    var body: some View {
        ZStack {
            background

            VStack(spacing: 10) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .imageScale(.large)
                Text(AppConfig.productName)
                    .font(.footnote.weight(.semibold))
                    .tracking(0.5)
            }
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .allowsHitTesting(true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("应用内容已隐藏")
    }

    /// 降低透明度：纯不透明背景；否则材质 + 一层半透明底色，避免验证码透过材质被看清。
    @ViewBuilder
    private var background: some View {
        if reduceTransparency {
            Color(uiColor: .systemBackground)
        } else {
            Rectangle()
                .fill(.thinMaterial)
                .overlay {
                    Color(uiColor: .systemBackground).opacity(0.55)
                }
        }
    }
}
