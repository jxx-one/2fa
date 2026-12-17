import SwiftUI
import UIKit

// MARK: - TokenFormView

/// 账户表单：手动输入、扫码识别、链接导入与编辑共用。
///
/// 负责：
/// - 校验（`TokenDraft.validated()`）与中文错误展示；
/// - 重复检查（`tokenStore.duplicateToken(issuer:account:excluding:)`）；
/// - 保存（添加走 `tokenStore.add`，编辑走 `tokenStore.update`）；
/// - 防重复提交（`isSaving`），失败时保留表单内容。
///
/// 编辑模式下 `secret` 只读且不显示（仅提示已存 Keychain），保存时保留原 secret。
struct TokenFormView: View {
    @EnvironmentObject private var tokenStore: TokenStore
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    let editingToken: Token?
    /// 顶部来源提示，例如“已从二维码识别，请核对信息”；手动输入时为 nil。
    let sourceHint: String?
    let onSaved: () -> Void

    @State private var draft: TokenDraft
    @State private var periodText: String
    @State private var isSecretVisible: Bool = false
    @State private var isSaving: Bool = false
    @State private var formError: String?
    @State private var saveErrorMessage: String = ""
    @State private var showSaveError: Bool = false
    @State private var showDuplicateConfirm: Bool = false
    @State private var pendingDuplicateToken: Token?
    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case issuer
        case account
        case secret
        case period
    }

    init(
        initialDraft: TokenDraft,
        editingToken: Token?,
        sourceHint: String?,
        onSaved: @escaping () -> Void
    ) {
        self.editingToken = editingToken
        self.sourceHint = sourceHint
        self.onSaved = onSaved
        _draft = State(initialValue: initialDraft)
        _periodText = State(initialValue: String(initialDraft.period))
    }

    private var isEditing: Bool { editingToken != nil }

    // MARK: - Body

    var body: some View {
        content
            .alert("账户已存在", isPresented: $showDuplicateConfirm) {
                Button("仍然添加") {
                    confirmDuplicateAdd()
                }
                Button("取消", role: .cancel) {
                    pendingDuplicateToken = nil
                }
            } message: {
                Text("已存在相同发行方和账户名的账户。仍然添加可能造成混淆，是否继续？")
            }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let sourceHint {
                    sourceHintPill(sourceHint)
                }
                accountSection
                secretSection
                optionsSection
                footnote
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .background(backgroundView)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            bottomBar
        }
        .onChange(of: draft) { _, _ in
            clearFormError()
        }
        .onChange(of: periodText) { _, _ in
            clearFormError()
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") {
                    focusedField = nil
                }
            }
        }
        .alert("无法保存", isPresented: $showSaveError) {
            Button("好", role: .cancel) {
                saveErrorMessage = ""
            }
        } message: {
            Text(saveErrorMessage)
        }
    }

    // MARK: - 顶部来源提示

    private func sourceHintPill(_ hint: String) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: "checkmark.seal.fill")
                .font(.footnote)
                .foregroundStyle(Color.accentColor)
            Text(hint)
                .font(.subheadline.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.accentColor.opacity(0.12))
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(0.22), lineWidth: 0.8)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - 账户信息

    private var accountSection: some View {
        section("账户信息") {
            VStack(alignment: .leading, spacing: 6) {
                Text("发行方")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("例如：GitHub", text: $draft.issuer)
                    .font(.body)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    .focused($focusedField, equals: .issuer)
                    .onSubmit {
                        focusedField = .account
                    }
                    .accessibilityLabel("发行方")
            }
            Divider()
                .padding(.vertical, 12)
            VStack(alignment: .leading, spacing: 6) {
                Text("账户名")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("例如：you@example.com", text: $draft.account)
                    .font(.body)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.emailAddress)
                    .textContentType(.username)
                    .submitLabel(.next)
                    .focused($focusedField, equals: .account)
                    .onSubmit {
                        focusedField = isEditing ? nil : .secret
                    }
                    .accessibilityLabel("账户名")
            }
        }
    }

    // MARK: - 密钥

    @ViewBuilder
    private var secretSection: some View {
        section("密钥") {
            if isEditing {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "lock.fill")
                        .font(.footnote)
                        .foregroundStyle(Color.accentColor)
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("密钥已安全存储在 Keychain，不可在此修改。")
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("如需更换密钥，请删除该账户后重新添加。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 8) {
                        Text("Base32 密钥")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Button {
                            isSecretVisible.toggle()
                        } label: {
                            Label(
                                isSecretVisible ? "隐藏" : "显示",
                                systemImage: isSecretVisible ? "eye.slash" : "eye"
                            )
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 4)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.accentColor)
                        .accessibilityLabel(isSecretVisible ? "隐藏密钥" : "显示密钥")
                    }
                    Group {
                        if isSecretVisible {
                            TextField("请输入 Base32 密钥", text: $draft.secret)
                        } else {
                            SecureField("请输入 Base32 密钥", text: $draft.secret)
                        }
                    }
                    .privacySensitive()
                    .font(.system(.body, design: .monospaced))
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .focused($focusedField, equals: .secret)
                    .onSubmit {
                        focusedField = nil
                    }
                    .accessibilityLabel("Base32 密钥")
                    Text("仅支持 A–Z、2–7，可包含空格或末尾 =，保存时会自动规范化。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - 验证码设置

    private var optionsSection: some View {
        section("验证码设置") {
            VStack(alignment: .leading, spacing: 8) {
                Text("算法")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("算法", selection: $draft.algorithm) {
                    ForEach(OTPAlgorithm.allCases) { algorithm in
                        Text(algorithm.displayName).tag(algorithm)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel("算法")
            }
            Divider()
                .padding(.vertical, 12)
            VStack(alignment: .leading, spacing: 8) {
                Text("位数")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("位数", selection: $draft.digits) {
                    Text("6 位").tag(6)
                    Text("8 位").tag(8)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel("位数")
            }
            Divider()
                .padding(.vertical, 12)
            periodRow
        }
    }

    private var periodRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 12) {
                periodLabel
                Spacer(minLength: 12)
                periodField
            }
            VStack(alignment: .leading, spacing: 8) {
                periodLabel
                periodField
            }
        }
    }

    private var periodLabel: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("周期")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("每个验证码的有效秒数，通常为 30。")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var periodField: some View {
        HStack(spacing: 6) {
            TextField("30", text: $periodText)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .font(.system(.body, design: .monospaced))
                .focused($focusedField, equals: .period)
                .padding(.vertical, 10)
                .padding(.horizontal, 12)
                .frame(minWidth: 64, minHeight: 44)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(uiColor: .tertiarySystemFill))
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8)
                }
                .accessibilityLabel("周期秒数")
            Text("秒")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - 底部说明

    private var footnote: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("密钥仅保存在本机 Keychain，不会上传或同步。", systemImage: "lock.shield")
                .fixedSize(horizontal: false, vertical: true)
            Text("发行方留空时使用“\(AppConfig.defaultIssuer)”。")
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 4)
    }

    // MARK: - 底部保存栏

    private var bottomBar: some View {
        VStack(spacing: 10) {
            if let formError {
                errorBanner(formError)
            }
            saveButton
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(bottomBarBackground)
    }

    private var saveButton: some View {
        Button(action: attemptSave) {
            HStack(spacing: 8) {
                if isSaving {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                }
                Text(saveButtonTitle)
                    .font(.headline)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(isSaving)
        .accessibilityLabel(saveButtonTitle)
    }

    private var saveButtonTitle: String {
        if isSaving {
            return "正在保存…"
        }
        return isEditing ? "保存修改" : "添加账户"
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(.red)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.red.opacity(0.12))
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.red.opacity(0.22), lineWidth: 0.8)
        }
        .accessibilityElement(children: .combine)
    }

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

    // MARK: - 卡片与背景

    @ViewBuilder
    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                cardBackground
            }
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.8)
            }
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

    // MARK: - 保存逻辑

    /// 点击“添加账户 / 保存修改”。
    private func attemptSave() {
        guard !isSaving else { return }
        focusedField = nil
        formError = nil

        // 周期用文本输入：解析失败置 0，让 validated() 抛出 .invalidPeriod。
        var candidate = draft
        candidate.period = Int(periodText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        if let editingToken {
            // 编辑模式：始终以原 Keychain 密钥校验，避免任何界面状态影响 secret。
            candidate.secret = editingToken.secret
        }

        let validated: ValidatedTokenInput
        do {
            validated = try candidate.validated()
        } catch {
            formError = AddFlowErrorText.message(for: error)
            return
        }

        let duplicate = tokenStore.duplicateToken(
            issuer: validated.issuer,
            account: validated.account,
            excluding: editingToken?.id
        )

        if duplicate != nil {
            if isEditing {
                // 编辑模式：重复直接报错并阻止保存。
                let message = "已存在相同发行方和账户名的账户，请修改名称。"
                formError = message
                saveErrorMessage = message
                showSaveError = true
            } else {
                // 添加模式：交由用户确认是否“仍然添加”。
                pendingDuplicateToken = makeToken(from: validated)
                showDuplicateConfirm = true
            }
            return
        }

        save(makeToken(from: validated))
    }

    /// 添加模式重复确认后继续保存。
    private func confirmDuplicateAdd() {
        guard let token = pendingDuplicateToken else { return }
        pendingDuplicateToken = nil
        save(token)
    }

    /// 用校验结果构造 Token。编辑时保留原 id / createdAt / sortOrder / secret。
    private func makeToken(from validated: ValidatedTokenInput) -> Token {
        if let editingToken {
            return Token(
                id: editingToken.id,
                issuer: validated.issuer,
                account: validated.account,
                secret: editingToken.secret,
                algorithm: validated.algorithm,
                digits: validated.digits,
                period: validated.period,
                createdAt: editingToken.createdAt,
                sortOrder: editingToken.sortOrder
            )
        }
        return Token(
            id: UUID(),
            issuer: validated.issuer,
            account: validated.account,
            secret: validated.secret,
            algorithm: validated.algorithm,
            digits: validated.digits,
            period: validated.period,
            createdAt: Date(),
            sortOrder: 0
        )
    }

    private func save(_ token: Token) {
        guard !isSaving else { return }
        isSaving = true
        do {
            if isEditing {
                try tokenStore.update(token)
            } else {
                try tokenStore.add(token)
            }
            isSaving = false
            formError = nil
            let feedback = UINotificationFeedbackGenerator()
            feedback.prepare()
            feedback.notificationOccurred(.success)
            onSaved()
        } catch {
            isSaving = false
            let message = AddFlowErrorText.message(for: error)
            formError = message
            saveErrorMessage = message
            showSaveError = true
        }
    }

    /// 用户修改任意字段后清除校验 / 重复提示（保存失败 alert 仍保留其自身文案）。
    private func clearFormError() {
        if formError != nil {
            formError = nil
        }
    }
}

// MARK: - Preview

#Preview("手动添加") {
    NavigationStack {
        TokenFormView(
            initialDraft: TokenDraft(),
            editingToken: nil,
            sourceHint: nil,
            onSaved: {}
        )
        .navigationTitle("添加账户")
        .navigationBarTitleDisplayMode(.inline)
    }
    .environmentObject(TokenStore())
    .environmentObject(AppLockController())
}
