import Foundation
import SwiftUI
import UIKit

// MARK: - Toast 模型

/// 底部轻提示内容。只承载展示文案与语义样式，不包含任何敏感信息。
struct ToastMessage: Equatable, Identifiable {
    enum Style: Equatable {
        case success
        case info
        case warning
    }

    let id: UUID
    let text: String
    let style: Style

    init(_ text: String, style: Style = .success) {
        self.id = UUID()
        self.text = text
        self.style = style
    }

    var systemImage: String {
        switch style {
        case .success:
            return "checkmark.circle.fill"
        case .info:
            return "info.circle.fill"
        case .warning:
            return "exclamationmark.triangle.fill"
        }
    }

    var iconColor: Color {
        switch style {
        case .success:
            return .green
        case .info:
            return .accentColor
        case .warning:
            return .orange
        }
    }
}

// MARK: - Toast 视图

/// 胶囊形轻提示：材质背景，降低透明度时退化为不透明背景；不阻塞交互由调用方控制。
struct ToastView: View {
    let message: ToastMessage

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: message.systemImage)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(message.iconColor)
                .accessibilityHidden(true)

            Text(message.text)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(background)
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.6)
        )
        .shadow(color: Color.black.opacity(0.14), radius: 14, x: 0, y: 6)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(message.text)
    }

    @ViewBuilder
    private var background: some View {
        if reduceTransparency {
            Capsule(style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        } else {
            Capsule(style: .continuous)
                .fill(.ultraThinMaterial)
        }
    }
}
