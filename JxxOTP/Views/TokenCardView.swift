import Foundation
import SwiftUI
import UIKit

// MARK: - 验证码快照状态

/// 卡片主体每次时间线刷新时的计算结果：成功快照或失败说明。
private enum TokenCodeState {
    case success(TOTPSnapshot)
    case failure(String)
}

/// 计算某一时刻的快照；失败时转换为面向用户的简短中文说明（不含密钥原文）。
private func makeCodeState(for token: Token, at date: Date) -> TokenCodeState {
    do {
        let snapshot = try TOTPGenerator.snapshot(
            secret: token.secret,
            algorithm: token.algorithm,
            digits: token.digits,
            period: token.period,
            date: date
        )
        return .success(snapshot)
    } catch let error as TOTPError {
        switch error {
        case .invalidSecret(let reason):
            return .failure(reason)
        case .invalidDigits:
            return .failure("验证码位数设置无效，请编辑账户后重试。")
        case .invalidPeriod:
            return .failure("周期设置无效，请编辑账户后重试。")
        }
    } catch {
        return .failure(error.localizedDescription)
    }
}

/// 6 位显示为 `123 456`，8 位显示为 `1234 5678`；其他长度原样返回。
private func formattedCode(_ code: String) -> String {
    switch code.count {
    case 6:
        return "\(code.prefix(3)) \(code.dropFirst(3))"
    case 8:
        return "\(code.prefix(4)) \(code.dropFirst(4))"
    default:
        return code
    }
}

// MARK: - 账户卡片

/// 单个账户卡片：当前验证码、下一个验证码、倒计时环与卡片菜单。
/// 复制回调传出的是未分组的原始验证码。
struct TokenCardView: View {
    let token: Token
    let onCopy: (String) -> Void
    let onEdit: () -> Void
    let onShare: () -> Void
    let onDelete: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ScaledMetric(relativeTo: .headline) private var avatarSize: CGFloat = 36

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            TimelineView(.periodic(from: .now, by: 0.1)) { context in
                TokenCodeBody(
                    token: token,
                    state: makeCodeState(for: token, at: context.date),
                    onCopy: onCopy
                )
            }
        }
        .padding(16)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.8)
        )
        .shadow(color: Color.black.opacity(0.07), radius: 16, x: 0, y: 6)
        .privacySensitive()
    }

    // MARK: - 顶部

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            avatar

            VStack(alignment: .leading, spacing: 2) {
                Text(token.issuer)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("发行方 \(token.issuer)")

                Text(token.account)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .accessibilityLabel("账户 \(token.account)")
            }

            Spacer(minLength: 8)

            menuButton
        }
    }

    private var avatar: some View {
        Text(avatarInitial)
            .font(.headline.weight(.semibold))
            .foregroundStyle(Color.accentColor)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(width: avatarDiameter, height: avatarDiameter)
            .background(Circle().fill(Color.accentColor.opacity(0.13)))
            .accessibilityHidden(true)
    }

    private var avatarDiameter: CGFloat {
        min(avatarSize, 56)
    }

    private var avatarInitial: String {
        let issuer = token.issuer.trimmingCharacters(in: .whitespacesAndNewlines)
        if let first = issuer.first {
            return String(first).uppercased()
        }
        let account = token.account.trimmingCharacters(in: .whitespacesAndNewlines)
        if let first = account.first {
            return String(first).uppercased()
        }
        return "?"
    }

    private var menuButton: some View {
        Menu {
            Button {
                onEdit()
            } label: {
                Label("编辑", systemImage: "pencil")
            }

            Button {
                onShare()
            } label: {
                Label("分享", systemImage: "square.and.arrow.up")
            }

            Divider()

            Button(role: .destructive) {
                onDelete()
            } label: {
                Label("删除", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 44, height: 44, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("更多操作")
        .accessibilityHint("编辑、分享或删除此账户")
    }

    // MARK: - 卡片背景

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
}

// MARK: - 验证码主体

/// 只负责验证码 / 倒计时部分，独立于卡片头部，避免每 0.1 秒重排整个卡片。
private struct TokenCodeBody: View {
    let token: Token
    let state: TokenCodeState
    let onCopy: (String) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .largeTitle) private var codeFontSize: CGFloat = 36
    @ScaledMetric(relativeTo: .footnote) private var nextCodeFontSize: CGFloat = 15
    @ScaledMetric(relativeTo: .body) private var ringDiameter: CGFloat = 42
    @ScaledMetric(relativeTo: .footnote) private var ringTextSize: CGFloat = 13

    var body: some View {
        switch state {
        case .success(let snapshot):
            successContent(snapshot)
        case .failure(let message):
            failureContent(message)
        }
    }

    // MARK: 成功态

    @ViewBuilder
    private func successContent(_ snapshot: TOTPSnapshot) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            // 无障碍大字号：码在上，下一码 + 倒计时环在下，避免横向挤压。
            VStack(alignment: .leading, spacing: 12) {
                currentCodeButton(snapshot)
                HStack(alignment: .center, spacing: 12) {
                    nextCodeLabel(snapshot)
                    Spacer(minLength: 8)
                    countdownRing(snapshot)
                }
            }
        } else {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    currentCodeButton(snapshot)
                    nextCodeLabel(snapshot)
                }
                Spacer(minLength: 8)
                countdownRing(snapshot)
            }
        }
    }

    private func currentCodeButton(_ snapshot: TOTPSnapshot) -> some View {
        Button {
            onCopy(snapshot.currentCode)
        } label: {
            HStack(spacing: 8) {
                Text(formattedCode(snapshot.currentCode))
                    .font(.system(size: codeFontSize, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.45)
                    .privacySensitive()

                Image(systemName: "doc.on.doc")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .padding(7)
                    .background(Circle().fill(Color.accentColor.opacity(0.12)))
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .privacySensitive()
        .accessibilityLabel("复制当前验证码")
        .accessibilityValue(formattedCode(snapshot.currentCode))
        .accessibilityHint("将当前验证码复制到剪贴板")
    }

    private func nextCodeLabel(_ snapshot: TOTPSnapshot) -> some View {
        HStack(spacing: 6) {
            Text("下一个")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )

            Text(formattedCode(snapshot.nextCode))
                .font(.system(size: nextCodeFontSize, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .privacySensitive()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("下一个验证码")
        .accessibilityValue(formattedCode(snapshot.nextCode))
        .privacySensitive()
    }

    private func countdownRing(_ snapshot: TOTPSnapshot) -> some View {
        let progress = CGFloat(min(1, max(0, snapshot.progress)))
        let isUrgent = snapshot.remainingSeconds <= 5
        let tint: Color = isUrgent ? .red : .accentColor
        let lineWidth: CGFloat = 4

        return ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.08), lineWidth: lineWidth)

            Circle()
                .trim(from: 0, to: progress)
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))

            Text("\(snapshot.remainingSeconds)")
                .font(.system(size: min(ringTextSize, 20), weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(isUrgent ? Color.red : Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(width: min(ringDiameter, 60), height: min(ringDiameter, 60))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("剩余 \(snapshot.remainingSeconds) 秒")
    }

    // MARK: 失败态

    private func failureContent(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.subheadline)
                .foregroundStyle(.red)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text("无法生成验证码")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("无法生成验证码。\(message)")
    }
}
