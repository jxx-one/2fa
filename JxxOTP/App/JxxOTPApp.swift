import SwiftUI

@main
struct JxxOTPApp: App {
    @StateObject private var tokenStore = TokenStore()
    @StateObject private var appLock = AppLockController()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(tokenStore)
                .environmentObject(appLock)
        }
    }
}
