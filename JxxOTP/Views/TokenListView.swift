import Foundation
import SwiftUI
import UIKit

/// 内容列最大宽度：iPad 上避免卡片被拉得过宽。
private let listContentMaxWidth: CGFloat = 640

// MARK: - 弹出内容描述

/// 当前展示的 sheet。每次展示生成新的 id，避免把深链内容（可能含密钥）放进标识符。
private struct PresentedSheet: Identifiable {
    enum Kind {
        case add(AddEntryMode)
        case edit(Token)
        case share(Token)
        case settings
    }

    let id = UUID()
    let kind: Kind

    static func add(_ mode: AddEntryMode) -> PresentedSheet {
        PresentedSheet(kind: .add(mode))
    }

    static func edit(_ token: Token) -> PresentedSheet {
        PresentedSheet(kind: .edit(token))
    }

    static func share(_ token: Token) -> PresentedSheet {
        PresentedSheet(kind: .share(token))
    }

    static var settings: PresentedSheet {
        PresentedSheet(kind: .settings)
    }
}

// MARK: - 账户列表主界面

/// 主界面：账户列表、搜索、排序、添加 / 编辑 / 分享 / 设置入口与深链处理。
struct TokenListView: View {
    @EnvironmentObject private var tokenStore: TokenStore
    @EnvironmentObject private var appLock: AppLockController

    @Binding var incomingURL: URL?

    @State private var searchText = ""
    @State private var editMode: EditMode = .inactive
    @State private var presentedSheet: PresentedSheet?
    @State private var pendingDeletion: Token?
    @State private var errorMessage: String?
    @State private var toast: ToastMessage?
    @State private var toastTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            contentView
                .navigationTitle(AppConfig.productName)
                .navigationBarTitleDisplayMode(.large)
                .searchable(text: $searchText, prompt: "搜索发行方或账户")
                .toolbar { toolbarContent }
                .overlay(alignment: .bottom) { toastOverlay }
                .sheet(item: $presentedSheet) { sheet in
                    sheetContent(for: sheet)
                }
                .alert("删除账户？", isPresented: isDeleteAlertPresented, presenting: pendingDeletion) { token in
                    Button("取消", role: .cancel) { }
                    Button("删除", role: .destructive) {
                        deleteToken(token)
                    }
                } message: { token in
                    Text("将删除“\(token.issuer)”（\(token.account)）。该账户的密钥会从 Keychain 中移除，且无法恢复。")
                }
                .alert("部分数据未能加载", isPresented: isLoadWarningPresented, presenting: tokenStore.loadWarning) { _ in
                    Button("知道了", role: .cancel) {
                        tokenStore.clearLoadWarning()
                    }
                } message: { warning in
                    Text(warning)
                }
                .alert("操作失败", isPresented: isErrorAlertPresented, presenting: errorMessage) { _ in
                    Button("知道了", role: .cancel) { }
                } message: { message in
                    Text(message)
                }
                .onChange(of: incomingURL) { _, _ in
                    handleIncomingURLIfNeeded()
                }
                .onChange(of: searchText) { _, newValue in
                    // 搜索时禁用拖动排序：退出编辑态，避免过滤后的索引与数据错位。
                    if !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        exitEditMode()
                    }
                }
                .onChange(of: tokenStore.tokens.isEmpty) { _, isEmpty in
                    if isEmpty {
                        exitEditMode()
                    }
                }
                .task {
                    handleIncomingURLIfNeeded()
                }
                .onDisappear {
                    toastTask?.cancel()
                    toastTask = nil
                    toast = nil
                }
        }
    }

    // MARK: - 内容切换

    @ViewBuilder
    private var contentView: some View {
        ZStack {
            AppBackgroundView()

            if tokenStore.tokens.isEmpty {
                emptyStateView
            } else if visibleTokens.isEmpty {
                searchEmptyView
            } else {
                tokenList
            }
        }
        // 应用锁无法评估（例如设备未设置密码）时，RootView 会自动解锁放行；
        // 此时必须在主界面持续提示“应用锁未生效”，避免用户误以为仍受保护。
        .safeAreaInset(edge: .top, spacing: 0) {
            appLockUnavailableBanner
        }
    }

    private var appLockUnavailableMessage: String? {
        guard appLock.isEnabled, !appLock.isLocked,
              let message = appLock.authErrorMessage,
              !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return message
    }

    @ViewBuilder
    private var appLockUnavailableBanner: some View {
        if let message = appLockUnavailableMessage {
            AppLockUnavailableBanner(
                message: message,
                onOpenSettings: { presentedSheet = .settings },
                onDismiss: { appLock.dismissUnavailableWarning() }
            )
            .padding(.horizontal, 18)
            .padding(.top, 6)
            .padding(.bottom, 4)
        }
    }

    private var emptyStateView: some View {
        GeometryReader { proxy in
            ScrollView {
                TokenListEmptyStateView(
                    onScan: { openAdd(.scanner) },
                    onPasteLink: { openAdd(.link(prefill: nil)) },
                    onManual: { openAdd(.manual) }
                )
                .padding(.horizontal, 18)
                .padding(.vertical, 24)
                .frame(maxWidth: listContentMaxWidth)
                .frame(maxWidth: .infinity, minHeight: max(proxy.size.height - 48, 0), alignment: .center)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var searchEmptyView: some View {
        ContentUnavailableView {
            Label("未找到匹配的账户", systemImage: "magnifyingglass")
        } description: {
            Text("没有与“\(trimmedSearchText)”匹配的发行方或账户。")
        } actions: {
            Button("清除搜索") {
                searchText = ""
            }
            .buttonStyle(.borderedProminent)
            .accessibilityLabel("清除搜索")
        }
        .frame(maxWidth: listContentMaxWidth)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 列表

    private var tokenList: some View {
        List {
            if isEditing {
                editHintRow
            }

            ForEach(visibleTokens) { token in
                cardRow(for: token)
            }
            .onMove { source, destination in
                moveTokens(from: source, to: destination)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.editMode, $editMode)
        .frame(maxWidth: listContentMaxWidth)
    }

    private var editHintRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "hand.draw")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text("按住右侧手柄拖动，可调整账户顺序")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .listRowInsets(EdgeInsets(top: 2, leading: 18, bottom: 6, trailing: 18))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .accessibilityElement(children: .combine)
    }

    private func cardRow(for token: Token) -> some View {
        TokenCardView(
            token: token,
            onCopy: { code in
                copyCode(code)
            },
            onEdit: {
                presentedSheet = .edit(token)
            },
            onShare: {
                presentedSheet = .share(token)
            },
            onDelete: {
                pendingDeletion = token
            }
        )
        .listRowInsets(EdgeInsets(top: 6, leading: 18, bottom: 6, trailing: 18))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    // MARK: - 工具栏

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button {
                presentedSheet = .settings
            } label: {
                Image(systemName: "gearshape")
            }
            .accessibilityLabel("设置")
        }

        ToolbarItemGroup(placement: .topBarTrailing) {
            if isEditing {
                Button("完成") {
                    exitEditMode()
                }
                .fontWeight(.semibold)
                .accessibilityLabel("完成排序")
            } else {
                if !tokenStore.tokens.isEmpty && !isSearching {
                    sortMenu
                }
                addMenu
            }
        }
    }

    private var addMenu: some View {
        Menu {
            Button {
                openAdd(.scanner)
            } label: {
                Label("扫码添加", systemImage: "qrcode.viewfinder")
            }

            Button {
                openAdd(.link(prefill: nil))
            } label: {
                Label("粘贴链接导入", systemImage: "link")
            }

            Button {
                openAdd(.manual)
            } label: {
                Label("手动输入", systemImage: "keyboard")
            }
        } label: {
            Image(systemName: "plus")
                .fontWeight(.semibold)
        }
        .accessibilityLabel("添加账户")
        .accessibilityHint("扫码添加、粘贴链接导入或手动输入")
    }

    private var sortMenu: some View {
        Menu {
            Button {
                enterEditMode()
            } label: {
                Label("手动排序（拖动）", systemImage: "hand.draw")
            }

            Divider()

            Button {
                sortTokens(by: .issuer)
            } label: {
                Label("按发行方排序", systemImage: "textformat")
            }

            Button {
                sortTokens(by: .createdAt)
            } label: {
                Label("按添加时间排序", systemImage: "clock")
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down")
        }
        .accessibilityLabel("排序")
        .accessibilityHint("手动拖动排序，或按发行方、添加时间排序")
    }

    // MARK: - Toast

    @ViewBuilder
    private var toastOverlay: some View {
        if let toast {
            ToastView(message: toast)
                .id(toast.id)
                .padding(.horizontal, 24)
                .padding(.bottom, 18)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .allowsHitTesting(false)
        }
    }

    // MARK: - Sheet

    @ViewBuilder
    private func sheetContent(for sheet: PresentedSheet) -> some View {
        switch sheet.kind {
        case .add(let mode):
            AddTokenFlowView(mode: mode)
                .privacyShield()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        case .edit(let token):
            AddTokenFlowView(editingToken: token)
                .privacyShield()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        case .share(let token):
            ShareTokenView(token: token)
                .privacyShield()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        case .settings:
            SettingsView()
                .privacyShield()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Alert 绑定

    private var isDeleteAlertPresented: Binding<Bool> {
        Binding(
            get: { pendingDeletion != nil },
            set: { isPresented in
                if !isPresented {
                    pendingDeletion = nil
                }
            }
        )
    }

    private var isLoadWarningPresented: Binding<Bool> {
        Binding(
            get: { tokenStore.loadWarning != nil && presentedSheet == nil },
            set: { isPresented in
                if !isPresented {
                    tokenStore.clearLoadWarning()
                }
            }
        )
    }

    private var isErrorAlertPresented: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    errorMessage = nil
                }
            }
        )
    }

    // MARK: - 搜索与排序状态

    private var trimmedSearchText: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearching: Bool {
        !trimmedSearchText.isEmpty
    }

    private var isEditing: Bool {
        editMode == .active
    }

    /// 仅按发行方 / 账户名过滤，大小写不敏感；不搜索密钥。
    private var visibleTokens: [Token] {
        let query = trimmedSearchText
        guard !query.isEmpty else { return tokenStore.tokens }
        return tokenStore.tokens.filter { token in
            token.issuer.localizedCaseInsensitiveContains(query)
                || token.account.localizedCaseInsensitiveContains(query)
        }
    }

    // MARK: - 编辑 / 排序

    private func enterEditMode() {
        guard !isSearching else { return }
        withAnimation(.easeInOut(duration: 0.22)) {
            editMode = .active
        }
    }

    private func exitEditMode() {
        guard editMode != .inactive else { return }
        withAnimation(.easeInOut(duration: 0.22)) {
            editMode = .inactive
        }
    }

    private func moveTokens(from source: IndexSet, to destination: Int) {
        // 搜索状态下过滤后的索引与 store 索引不一致，直接拒绝移动。
        guard !isSearching else { return }
        do {
            try tokenStore.move(fromOffsets: source, toOffset: destination)
        } catch {
            presentError("排序失败：\(error.localizedDescription)")
        }
    }

    private func sortTokens(by option: TokenSortOption) {
        var failure: Error?
        withAnimation(.easeInOut(duration: 0.25)) {
            do {
                try tokenStore.sort(by: option)
            } catch {
                failure = error
            }
        }
        if let failure {
            presentError("排序失败：\(failure.localizedDescription)")
            return
        }
        let text = option == .issuer ? "已按发行方排序" : "已按添加时间排序"
        showToast(ToastMessage(text, style: .info))
    }

    // MARK: - 添加 / 深链

    private func openAdd(_ mode: AddEntryMode) {
        exitEditMode()
        if !searchText.isEmpty {
            searchText = ""
        }
        presentedSheet = .add(mode)
    }

    private func handleIncomingURLIfNeeded() {
        guard let url = incomingURL else { return }
        // 处理完立即清空 binding，避免重复触发。
        incomingURL = nil
        routeIncoming(url)
    }

    private func routeIncoming(_ url: URL) {
        switch url.scheme?.lowercased() {
        case "otpauth":
            // 不静默保存：交给添加流程的链接导入页解析并让用户确认。
            openAdd(.link(prefill: url.absoluteString))
        case "jxxotp":
            guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  components.host?.lowercased() == "import",
                  let uri = components.queryItems?.first(where: { $0.name.lowercased() == "uri" })?.value,
                  !uri.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                showToast(ToastMessage("导入链接无效：请使用 jxxotp://import?uri=...", style: .warning))
                return
            }
            openAdd(.link(prefill: uri))
        default:
            // 其他 scheme 直接忽略。
            break
        }
    }

    // MARK: - 复制 / 删除

    private func copyCode(_ code: String) {
        // 仅复制当前验证码（原始未分组），不复制下一个码。
        Clipboard.copy(code)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        UIAccessibility.post(notification: .announcement, argument: "已复制验证码")
        showToast(ToastMessage("已复制验证码"))
    }

    private func deleteToken(_ token: Token) {
        var failure: Error?
        withAnimation(.easeInOut(duration: 0.22)) {
            do {
                try tokenStore.delete(id: token.id)
            } catch {
                failure = error
            }
        }
        if let failure {
            presentError("删除失败：\(failure.localizedDescription)")
        } else {
            showToast(ToastMessage("已删除“\(token.issuer)”"))
        }
    }

    // MARK: - 提示

    private func showToast(_ message: ToastMessage) {
        toastTask?.cancel()
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
            toast = message
        }
        let duration: UInt64 = message.style == .warning ? 2_600_000_000 : 1_600_000_000
        toastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: duration)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                if toast?.id == message.id {
                    toast = nil
                }
            }
        }
    }

    private func presentError(_ message: String) {
        // 稍作延迟，避免与正在关闭的删除确认 alert 同时呈现而丢失。
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            errorMessage = message
        }
    }
}

// MARK: - 应用锁未生效警告条

/// 设备未设置密码 / 生物识别导致应用锁不可用时，主列表顶部的常驻提示。
/// 仅在已解锁状态下由 TokenListView 展示；锁定时由 LockScreenView 显示错误。
private struct AppLockUnavailableBanner: View {
    let message: String
    let onOpenSettings: () -> Void
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.orange)
                .padding(.top, 1)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 6) {
                Text("应用锁当前未生效")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)

                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 14) {
                    Button("去设置") {
                        onOpenSettings()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .accessibilityLabel("打开设置检查应用锁")

                    Button("知道了") {
                        onDismiss()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("关闭应用锁未生效提示")
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background {
            if reduceTransparency {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemGroupedBackground))
            } else {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(.ultraThinMaterial)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.35), lineWidth: 0.8)
        }
        .accessibilityElement(children: .contain)
    }
}

// MARK: - 空状态

/// 空列表引导：一个主入口 + 两个次入口，均进入添加流程。
private struct TokenListEmptyStateView: View {
    let onScan: () -> Void
    let onPasteLink: () -> Void
    let onManual: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(Color.accentColor.opacity(0.12))
                    .frame(width: 84, height: 84)
                Image(systemName: "key.fill")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }
            .accessibilityHidden(true)

            VStack(spacing: 6) {
                Text("还没有账户")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                Text("添加第一个账户，开始离线生成验证码")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 10) {
                actionButton(title: "扫码添加", systemImage: "qrcode.viewfinder", isPrimary: true, action: onScan)

                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: 10) {
                        actionButton(title: "粘贴链接", systemImage: "link", isPrimary: false, action: onPasteLink)
                        actionButton(title: "手动输入", systemImage: "keyboard", isPrimary: false, action: onManual)
                    }
                } else {
                    HStack(spacing: 10) {
                        actionButton(title: "粘贴链接", systemImage: "link", isPrimary: false, action: onPasteLink)
                        actionButton(title: "手动输入", systemImage: "keyboard", isPrimary: false, action: onManual)
                    }
                }
            }
            .frame(maxWidth: 380)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 28)
        .frame(maxWidth: .infinity)
        .background(background)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.8)
        )
        .shadow(color: Color.black.opacity(0.06), radius: 18, x: 0, y: 8)
    }

    @ViewBuilder
    private var background: some View {
        if reduceTransparency {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        } else {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(.ultraThinMaterial)
        }
    }

    private func actionButton(
        title: String,
        systemImage: String,
        isPrimary: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .semibold))
                    .accessibilityHidden(true)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isPrimary ? Color.white : Color.primary)
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 12)
            .background(
                Capsule(style: .continuous)
                    .fill(isPrimary ? Color.accentColor : Color.primary.opacity(0.07))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(isPrimary ? Color.clear : Color.primary.opacity(0.08), lineWidth: 0.8)
            )
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}
