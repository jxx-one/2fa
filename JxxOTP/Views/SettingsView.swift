import Foundation
import SwiftUI
import UIKit

/// 极简设置页：应用锁、安全与隐私说明、版本号。
/// 不提供导出 / 导入 / 备份 / 主题等多余设置。
struct SettingsView: View {
    @EnvironmentObject private var appLock: AppLockController
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackgroundView()

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        appLockSection
                        securitySection
                        aboutSection
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 10)
                    .padding(.bottom, 36)
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .accessibilityLabel("关闭设置")
                }
            }
        }
        .privacyShield()
    }

    // MARK: - 应用锁

    private var appLockSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("应用锁")

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 12) {
                    iconBadge(systemName: "lock.fill")

                    VStack(alignment: .leading, spacing: 3) {
                        Text("锁定应用")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("打开应用或从后台返回时，需要验证身份")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 8)

                    Toggle("应用锁", isOn: lockBinding)
                        .labelsHidden()
                        .tint(Color.accentColor)
                        .disabled(appLock.isAuthenticating)
                        .accessibilityLabel("应用锁")
                        .accessibilityValue(appLock.isEnabled ? "已开启" : "已关闭")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                if let message = appLock.authErrorMessage, !appLock.isLocked {
                    Divider()
                        .padding(.horizontal, 16)
                    authErrorNotice(message)
                }

                if appLock.isEnabled {
                    Divider()
                        .padding(.horizontal, 16)
                    lockNowButton
                }
            }
            .background(cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.8)
            )
            .animation(.easeInOut(duration: 0.22), value: appLock.authErrorMessage)
            .animation(.easeInOut(duration: 0.22), value: appLock.isEnabled)
        }
    }

    private var lockBinding: Binding<Bool> {
        Binding(
            get: { appLock.isEnabled },
            set: { newValue in
                appLock.setEnabled(newValue)
            }
        )
    }

    private func authErrorNotice(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.orange)
                .accessibilityHidden(true)

            Text(message)
                .font(.footnote)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.orange.opacity(0.10))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("应用锁提示：\(message)")
    }

    private var lockNowButton: some View {
        Button {
            appLock.lockNow()
            dismiss()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill")
                    .font(.footnote.weight(.semibold))
                Text("立即锁定")
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
            }
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("立即锁定应用")
    }

    // MARK: - 安全与隐私

    private var securitySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("安全与隐私")

            VStack(alignment: .leading, spacing: 0) {
                infoRow(
                    icon: "key.fill",
                    title: "密钥仅保存在本机 Keychain",
                    detail: "账户密钥不会写入普通文件，也不会同步到其他设备。"
                )
                Divider().padding(.horizontal, 16)
                infoRow(
                    icon: "wifi.slash",
                    title: "完全离线运行",
                    detail: "不联网、不埋点，不上传任何账户信息或验证码。"
                )
                Divider().padding(.horizontal, 16)
                infoRow(
                    icon: "eye.slash.fill",
                    title: "后台自动遮挡",
                    detail: "进入后台或切换应用时，界面会被遮罩保护，避免被系统快照记录。"
                )
                Divider().padding(.horizontal, 16)
                infoRow(
                    icon: "icloud.slash",
                    title: "无云同步与自动备份",
                    detail: "账户数据只保存在这台设备上，不提供 iCloud 同步或自动备份。"
                )
            }
            .background(cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.8)
            )
        }
    }

    private func infoRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            iconBadge(systemName: icon)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    // MARK: - 关于

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("关于")

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    iconBadge(systemName: "info.circle")

                    Text(AppConfig.productName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)

                    Spacer(minLength: 8)

                    Text("版本 \(versionString)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .accessibilityElement(children: .combine)

                Divider().padding(.horizontal, 16)

                Text("离线生成一次性验证码。简单、私密、不联网。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
            }
            .background(cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.8)
            )
        }
    }

    // MARK: - 通用组件

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 6)
            .accessibilityAddTraits(.isHeader)
    }

    private func iconBadge(systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Color.accentColor)
            .frame(width: 32, height: 32)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.accentColor.opacity(0.13))
            )
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var cardBackground: some View {
        if reduceTransparency {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        } else {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(.ultraThinMaterial)
        }
    }

    private var versionString: String {
        let value = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "1.0" : trimmed
    }
}
