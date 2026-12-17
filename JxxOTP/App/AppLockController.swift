import Foundation
import LocalAuthentication
import SwiftUI

// MARK: - AppLockController

/// 应用锁状态机：Face ID / Touch ID / 设备密码（`.deviceOwnerAuthentication`）。
/// - 默认启用（`AppConfig.appLockEnabledKey` 未设置时为 true），启动即锁定；
/// - 进入 App 切换器/后台时用 `isObscured` 触发遮罩并锁定，回到前台自动重新认证；
/// - 设备未设置密码/生物识别而无法评估策略时自动解锁并给出中文说明，绝不把用户永久锁在门外；
/// - 所有 `@Published` 更新都保证在主线程；类本身不使用 `@MainActor`（Swift 5 模式）。
final class AppLockController: ObservableObject {
    @Published private(set) var isEnabled: Bool
    @Published private(set) var isLocked: Bool
    @Published private(set) var isAuthenticating: Bool
    @Published private(set) var isObscured: Bool
    /// 认证失败/取消/不可用时的中文提示；成功时清空。
    @Published private(set) var authErrorMessage: String?

    private static let unlockReason = "解锁 Jxx OTP 以查看你的验证码"
    private static let cancelTitle = "取消"
    private static let fallbackTitle = "使用设备密码"

    private let defaults: UserDefaults
    /// 是否处于真实后台。inactive（Face ID 弹窗、控制中心、权限弹窗）不算后台，避免误判。
    private var isInBackground = false
    /// 上一次认证被用户取消/失败后置为 true：此时不再由 scenePhase 的 .active 自动重弹系统验证，
    /// 避免“取消 → 弹窗关闭触发 .active → 立刻再次弹窗”的循环；用户点“解锁”或回到后台再回来会清除。
    private var suppressAutoAuthentication = false
    /// 每次认证的代号；禁用应用锁/立即锁定/后台取消后递增，用于丢弃过期回调。
    private var authGeneration = 0
    /// 持有进行中的 LAContext，保证评估期间上下文存活，并可在取消时主动失效。
    private var activeContext: LAContext?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let enabled = defaults.object(forKey: AppConfig.appLockEnabledKey) as? Bool ?? true
        self.isEnabled = enabled
        self.isLocked = enabled
        self.isAuthenticating = false
        self.isObscured = false
        self.authErrorMessage = nil
    }

    // MARK: - 前后台

    /// RootView 在 scenePhase 变化时调用。
    func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .active:
            isInBackground = false
            isObscured = false
            if isEnabled && isLocked && !isAuthenticating && !suppressAutoAuthentication {
                authenticate()
            }

        case .inactive:
            // 仅为系统弹窗/App 切换器过渡：先遮罩，不锁定，避免相机、Face ID 等系统 UI 导致意外锁定。
            isObscured = true

        case .background:
            isInBackground = true
            isObscured = true
            // 回到前台时应该重新触发认证（即使上一次是用户取消）。
            suppressAutoAuthentication = false
            if isEnabled {
                isLocked = true
                authErrorMessage = nil
            }
            // 认证进行中进入后台：让本次认证失效，回到前台后重新认证；
            // 之后即使系统回调成功也不会在后台把 App 解锁。
            if isAuthenticating {
                authGeneration += 1
                isAuthenticating = false
                activeContext?.invalidate()
                activeContext = nil
            }

        @unknown default:
            break
        }
    }

    /// 启动/回到前台时调用；仅在 isEnabled && isLocked && !isAuthenticating 时触发认证。
    func authenticateIfNeeded() {
        guard isEnabled, isLocked, !isAuthenticating else { return }
        authenticate()
    }

    // MARK: - 认证

    /// 触发 Face ID / Touch ID / 设备密码认证（.deviceOwnerAuthentication）。
    func authenticate() {
        suppressAutoAuthentication = false
        guard isEnabled else {
            isLocked = false
            isAuthenticating = false
            authErrorMessage = nil
            return
        }
        guard !isAuthenticating else { return }
        // 后台不弹系统认证界面；回到前台时由 handleScenePhase(.active) 重新触发。
        guard !isInBackground else {
            isLocked = true
            return
        }

        isAuthenticating = true
        authErrorMessage = nil
        authGeneration += 1
        let generation = authGeneration

        let context = LAContext()
        context.localizedCancelTitle = Self.cancelTitle
        context.localizedFallbackTitle = Self.fallbackTitle
        activeContext = context

        var policyError: NSError?
        let policy = LAPolicy.deviceOwnerAuthentication

        if context.canEvaluatePolicy(policy, error: &policyError) {
            context.evaluatePolicy(policy, localizedReason: Self.unlockReason) { [weak self] success, error in
                guard let strongSelf = self else { return }
                strongSelf.onMain {
                    strongSelf.finishAuthentication(generation: generation, success: success, error: error)
                }
            }
        } else {
            // 无法评估策略（例如未设置设备密码、没有生物识别）：不能把用户永久锁在门外，自动解锁并说明原因。
            let message = Self.unavailableMessage(for: policyError)
            onMain { [weak self] in
                self?.finishUnavailablePolicy(generation: generation, message: message)
            }
        }
    }

    /// 认证成功回调。generation 不匹配说明已被禁用/重新锁定等新操作取代，直接忽略。
    private func finishAuthentication(generation: Int, success: Bool, error: Error?) {
        guard generation == authGeneration else { return }
        isAuthenticating = false
        activeContext = nil

        if success {
            if isInBackground {
                // 认证在后台完成：保持锁定，回到前台后再认证。
                isLocked = true
                authErrorMessage = nil
                return
            }
            isLocked = false
            authErrorMessage = nil
            return
        }

        if isInBackground {
            // 后台取消/失败不打扰用户，也不提示；回到前台会重新认证。
            isLocked = true
            authErrorMessage = nil
            return
        }

        guard isEnabled else {
            isLocked = false
            authErrorMessage = nil
            return
        }

        isLocked = true
        authErrorMessage = Self.failureMessage(for: error)
        // 取消/失败后先停住，等用户点“解锁”重试；避免系统弹窗关闭触发的 .active 立刻再次弹窗。
        suppressAutoAuthentication = true
    }

    /// `canEvaluatePolicy` 失败：自动解锁，避免锁死；用中文说明如何在系统设置中恢复。
    private func finishUnavailablePolicy(generation: Int, message: String) {
        guard generation == authGeneration else { return }
        isAuthenticating = false
        activeContext = nil

        guard isEnabled else {
            isLocked = false
            authErrorMessage = nil
            return
        }

        if isInBackground {
            // 后台不自动解锁；回到前台重试时仍不可用，届时会解锁并给出提示。
            isLocked = true
            authErrorMessage = nil
            return
        }

        isLocked = false
        authErrorMessage = message
    }

    // MARK: - 开关与手动锁定

    /// 设置页开关：关闭则立即解锁；开启则立即触发认证。持久化到 `AppConfig.appLockEnabledKey`。
    func setEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: AppConfig.appLockEnabledKey)
        isEnabled = enabled

        if enabled {
            // 开启后立即要求认证；若暂时无法认证，authenticate() 会自动解锁并给出说明。
            isLocked = true
            authErrorMessage = nil
            authenticateIfNeeded()
        } else {
            // 关闭后立即解锁，并使进行中的认证回调失效。
            authGeneration += 1
            isAuthenticating = false
            activeContext?.invalidate()
            activeContext = nil
            isLocked = false
            authErrorMessage = nil
        }
    }

    /// 若已启用则立即锁定（供“立即锁定”按钮/测试）。
    func lockNow() {
        guard isEnabled else { return }
        // 使进行中的认证回调失效，避免刚锁定又被旧回调解锁。
        authGeneration += 1
        isAuthenticating = false
        activeContext?.invalidate()
        activeContext = nil
        isLocked = true
        authErrorMessage = nil
    }

    /// 用户在“应用锁当前无法生效”提示条上点“知道了”后清除提示；仅在已解锁时允许（锁定时由锁屏负责提示）。
    func dismissUnavailableWarning() {
        guard !isLocked else { return }
        authErrorMessage = nil
    }

    // MARK: - 线程辅助

    /// 保证状态更新在主线程；已在主线程时同步执行（便于状态即时生效）。
    private func onMain(_ block: @escaping () -> Void) {
        if Thread.isMainThread {
            block()
        } else {
            DispatchQueue.main.async(execute: block)
        }
    }

    // MARK: - 文案

    private static func unavailableMessage(for error: NSError?) -> String {
        // 设备未设置密码时给出更具体的指引；无法识别错误码时退回通用说明。
        if let error = error, let laError = error as? LAError, laError.code == .passcodeNotSet {
            return "设备尚未设置密码，应用锁无法使用，已为你自动解锁。请在系统设置的“面容 ID 与密码”中设置设备密码后，重新开启应用锁。"
        }
        return "无法使用 Face ID / Touch ID 或设备密码，应用锁暂时不可用，已为你自动解锁。请在系统设置中为设备设置密码或生物识别后，重新开启应用锁。"
    }

    private static func failureMessage(for error: Error?) -> String {
        guard let error = error as? LAError else {
            return "验证失败，请重试。"
        }
        switch error.code {
        case .userCancel, .appCancel, .systemCancel:
            return "已取消验证，请点击解锁重试。"
        case .authenticationFailed, .userFallback:
            return "验证失败，请重试。"
        case .biometryNotAvailable, .biometryNotEnrolled:
            return "无法使用 Face ID / Touch ID，请使用设备密码解锁，或在系统设置中设置生物识别。"
        case .biometryLockout:
            return "生物识别已多次失败并被锁定，请使用设备密码解锁。"
        case .passcodeNotSet:
            return "设备尚未设置密码，无法验证身份。请在系统设置中设置设备密码后重试。"
        default:
            return "验证失败，请重试。"
        }
    }
}
