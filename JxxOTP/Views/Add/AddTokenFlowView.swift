import SwiftUI
import UIKit

// MARK: - AddEntryMode

/// 添加入口。由主界面（`TokenListView`）在展示 `AddTokenFlowView` 时传入。
enum AddEntryMode: Equatable {
    case scanner
    case link(prefill: String?)
    case manual
}

// MARK: - AddFlowErrorText

/// 把任意 `Error` 转成面向用户的中文文案。
/// 只读取 `LocalizedError.errorDescription` / `localizedDescription`，不会拼接 secret 原文。
enum AddFlowErrorText {
    static func message(for error: Error) -> String {
        if let localized = error as? LocalizedError,
           let description = localized.errorDescription?.trimmingCharacters(in: .whitespacesAndNewlines),
           !description.isEmpty {
            return description
        }
        let fallback = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        return fallback.isEmpty ? "操作失败，请重试。" : fallback
    }
}

// MARK: - AddFlowStage

/// 添加流程内部阶段：扫码 / 粘贴链接 / 确认表单。
private enum AddFlowStage: Equatable {
    case scanner
    case link
    case form
}

// MARK: - AddTokenFlowView

/// 添加 / 编辑账户的统一入口。
///
/// 流程：`.scanner` / `.link` / `.manual` → 解析成功（或手动输入）→ `TokenFormView` 确认 → 保存。
/// - 添加：`tokenStore.add`，成功后触觉反馈并关闭 sheet。
/// - 编辑：直接进入表单，secret 只读且不显示，保存走 `tokenStore.update`。
/// - 任何解析 / 校验 / 保存失败都停留在当前界面并给出中文提示，不崩溃。
struct AddTokenFlowView: View {
    @EnvironmentObject private var tokenStore: TokenStore
    @Environment(\.dismiss) private var dismiss

    let mode: AddEntryMode
    /// 编辑模式：传 token 时 secret 只读、表单预填；保存走 `tokenStore.update`。
    let editingToken: Token?

    @State private var stage: AddFlowStage
    @State private var linkPrefill: String?
    @State private var linkReturnToScanner: Bool = false
    @State private var pendingDraft: TokenDraft
    @State private var sourceHint: String?
    @State private var formID: UUID = UUID()

    init(mode: AddEntryMode = .manual, editingToken: Token? = nil) {
        self.mode = mode
        self.editingToken = editingToken

        let initialStage: AddFlowStage
        var initialPrefill: String?
        if editingToken != nil {
            initialStage = .form
        } else {
            switch mode {
            case .scanner:
                initialStage = .scanner
            case .link(let prefill):
                initialStage = .link
                initialPrefill = prefill
            case .manual:
                initialStage = .form
            }
        }
        _stage = State(initialValue: initialStage)
        _linkPrefill = State(initialValue: initialPrefill)
        _pendingDraft = State(initialValue: editingToken.map { TokenDraft(token: $0) } ?? TokenDraft())
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(navigationTitle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(leadingButtonTitle) {
                            if showsBackToScanner {
                                stage = .scanner
                            } else {
                                dismiss()
                            }
                        }
                        .accessibilityLabel(showsBackToScanner ? "返回扫码" : "取消")
                    }
                    if showsBackToScanner {
                        // 从扫码页进入链接页时，左侧是“返回”，右侧仍提供“取消”关闭整个流程。
                        ToolbarItem(placement: .confirmationAction) {
                            Button("取消") {
                                dismiss()
                            }
                            .accessibilityLabel("取消并关闭")
                        }
                    }
                }
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .privacyShield()
    }

    // MARK: - 阶段内容

    @ViewBuilder
    private var content: some View {
        switch stage {
        case .scanner:
            ScannerScreen(
                onParsed: { parsed in
                    showForm(draft: parsed.draft, hint: "已从二维码识别，请核对信息")
                },
                onManualEntry: {
                    showForm(draft: TokenDraft(), hint: nil)
                },
                onLinkEntry: {
                    linkPrefill = nil
                    linkReturnToScanner = true
                    stage = .link
                }
            )
        case .link:
            LinkImportView(
                prefill: linkPrefill,
                onParsed: { parsed in
                    showForm(draft: parsed.draft, hint: "已从链接识别，请核对信息")
                },
                onManualEntry: {
                    showForm(draft: TokenDraft(), hint: nil)
                }
            )
        case .form:
            TokenFormView(
                initialDraft: pendingDraft,
                editingToken: editingToken,
                sourceHint: sourceHint,
                onSaved: {
                    dismiss()
                }
            )
            .id(formID)
        }
    }

    // MARK: - 导航栏

    private var navigationTitle: String {
        if editingToken != nil {
            return "编辑账户"
        }
        switch stage {
        case .scanner:
            return "扫码添加"
        case .link:
            return "粘贴链接"
        case .form:
            return "添加账户"
        }
    }

    /// 从扫码页进入链接页时，左上角显示“返回”回到扫码；其余情况均为“取消”（关闭整个流程）。
    private var showsBackToScanner: Bool {
        stage == .link && linkReturnToScanner
    }

    private var leadingButtonTitle: String {
        showsBackToScanner ? "返回" : "取消"
    }

    // MARK: - 状态流转

    /// 进入确认表单。已处于表单时不覆盖用户正在编辑的内容。
    private func showForm(draft: TokenDraft, hint: String?) {
        guard stage != .form else { return }
        pendingDraft = draft
        sourceHint = hint
        formID = UUID()
        stage = .form
    }
}

// MARK: - Preview

#Preview("添加账户") {
    AddTokenFlowView(mode: .manual)
        .environmentObject(TokenStore())
        .environmentObject(AppLockController())
}
