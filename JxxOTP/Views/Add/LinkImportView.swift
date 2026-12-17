import SwiftUI
import UIKit

// MARK: - LinkImportView

/// 粘贴 `otpauth://` 链接导入。
///
/// - 文本输入（多行）+ 用户主动触发的“粘贴”按钮（读取 `UIPasteboard.general.string`）+ “解析并继续”；
/// - `prefill` 非空时进入即自动尝试解析；失败时保留文本与错误提示，便于修改；
/// - 解析成功统一走 `OTPAuthURI.parse` → `ParsedOTPAuth.draft` → 表单；
/// - 提供“改为手动输入”；不打印 / 不记录链接与 secret。
struct LinkImportView: View {
    let prefill: String?
    let onParsed: (ParsedOTPAuth) -> Void
    let onManualEntry: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var text: String
    @State private var errorMessage: String?
    @State private var didAttemptAutoParse: Bool = false
    @FocusState private var isEditorFocused: Bool

    init(
        prefill: String?,
        onParsed: @escaping (ParsedOTPAuth) -> Void,
        onManualEntry: @escaping () -> Void
    ) {
        self.prefill = prefill
        self.onParsed = onParsed
        self.onManualEntry = onManualEntry
        _text = State(initialValue: prefill ?? "")
    }

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                inputCard
                if let errorMessage {
                    errorCard(errorMessage)
                }
                actionButtons
                footnote
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .background(backgroundView)
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            attemptAutoParseIfNeeded()
        }
        .privacyShield()
    }

    // MARK: - 头部说明

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "link.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                Text("粘贴 otpauth:// 链接")
                    .font(.headline)
            }
            Text("粘贴或输入以 otpauth:// 开头的链接，解析后可核对并保存账户。链接中的密钥只在本机解析，不会上传或记录。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
    }

    // MARK: - 输入卡片

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                Text("链接内容")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Button {
                    pasteFromClipboard()
                } label: {
                    Label("粘贴", systemImage: "doc.on.clipboard")
                        .font(.footnote.weight(.medium))
                        .padding(.horizontal, 6)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
                .accessibilityLabel("粘贴剪贴板中的链接")
            }
            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text("otpauth://totp/...")
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .padding(.top, 8)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                TextEditor(text: $text)
                    .privacySensitive()
                    .font(.system(.body, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .frame(minHeight: 132)
                    .focused($isEditorFocused)
                    .accessibilityLabel("otpauth 链接")
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(uiColor: .tertiarySystemFill))
            )
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8)
            }
        }
        .padding(16)
        .background {
            cardBackground
        }
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.8)
        }
    }

    // MARK: - 错误卡片

    private func errorCard(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(.red)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 4) {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                Text("请确认链接以 otpauth://totp/ 开头，并包含有效的 secret 参数。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.red.opacity(0.10))
        )
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.red.opacity(0.22), lineWidth: 0.8)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - 操作按钮

    private var actionButtons: some View {
        VStack(spacing: 12) {
            Button {
                isEditorFocused = false
                parseAndContinue()
            } label: {
                Label("解析并继续", systemImage: "arrow.right.circle")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibilityLabel("解析链接并继续")

            Button {
                isEditorFocused = false
                onManualEntry()
            } label: {
                Label("改为手动输入", systemImage: "keyboard")
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityLabel("改为手动输入")
        }
    }

    private var footnote: some View {
        Label("只会解析你主动粘贴或输入的链接，不会自动读取剪贴板。", systemImage: "hand.raised")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
    }

    // MARK: - 背景

    @ViewBuilder
    private var backgroundView: some View {
        if reduceTransparency {
            Color(uiColor: .systemGroupedBackground)
                .ignoresSafeArea()
        } else {
            ZStack {
                Color(uiColor: .systemGroupedBackground)
                LinearGradient(
                    colors: [
                        Color.accentColor.opacity(0.10),
                        Color.accentColor.opacity(0.0)
                    ],
                    startPoint: .top,
                    endPoint: .center
                )
            }
            .ignoresSafeArea()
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

    // MARK: - 解析与粘贴

    /// 进入页面时，若 `prefill` 非空则自动尝试解析一次。
    private func attemptAutoParseIfNeeded() {
        guard !didAttemptAutoParse else { return }
        didAttemptAutoParse = true
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        parseAndContinue()
    }

    /// 解析当前文本；成功交给上层进入表单，失败在页面内显示具体原因并保留文本。
    private func parseAndContinue() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "请先粘贴或输入 otpauth:// 链接。"
            return
        }
        do {
            let parsed = try OTPAuthURI.parse(trimmed)
            errorMessage = nil
            isEditorFocused = false
            onParsed(parsed)
        } catch {
            errorMessage = AddFlowErrorText.message(for: error)
        }
    }

    /// 用户主动点击“粘贴”后读取剪贴板；读取到内容后立即尝试解析。
    private func pasteFromClipboard() {
        let pasted = (UIPasteboard.general.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pasted.isEmpty else {
            errorMessage = "剪贴板中没有可粘贴的文本。"
            return
        }
        text = pasted
        errorMessage = nil
        isEditorFocused = false
        parseAndContinue()
    }
}

// MARK: - Preview

#Preview("粘贴链接") {
    NavigationStack {
        LinkImportView(
            prefill: nil,
            onParsed: { _ in },
            onManualEntry: {}
        )
        .navigationTitle("粘贴链接")
        .navigationBarTitleDisplayMode(.inline)
    }
    .environmentObject(AppLockController())
}
