import Foundation
import SwiftUI

/// 根视图：根据应用锁状态在锁定页与账户列表之间切换，
/// 负责 scenePhase 转交、深链接收与隐私遮罩。
struct RootView: View {
    @EnvironmentObject private var appLock: AppLockController
    @Environment(\.scenePhase) private var scenePhase

    @State private var incomingURL: URL?

    var body: some View {
        ZStack {
            if appLock.isEnabled && appLock.isLocked {
                LockScreenView()
            } else {
                TokenListView(incomingURL: $incomingURL)
            }
        }
        // 根视图遮罩：进入后台 / 切换应用时立即盖住验证码；各 sheet 根视图另有遮罩。
        .privacyShield()
        .onOpenURL { url in
            incomingURL = url
        }
        .onChange(of: scenePhase) { _, newPhase in
            appLock.handleScenePhase(newPhase)
        }
        .task {
            appLock.authenticateIfNeeded()
        }
    }
}
