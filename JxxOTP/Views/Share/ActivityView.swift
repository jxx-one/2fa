import SwiftUI
import UIKit

/// 系统分享面板（`UIActivityViewController`）的 SwiftUI 包装。
///
/// 使用方式：由 `.sheet(item:)` 管理分享 payload，分享结束（完成或取消）时通过 `onComplete`
/// 把 item 置回 `nil`，从而关闭分享面板；同一时刻只应存在一个 payload。
///
/// iPad 安全处理：
/// - `makeUIViewController` / `updateUIViewController` 中都会调用 `loadViewIfNeeded()` 后再配置
///   `popoverPresentationController` 的 `sourceView` / `sourceRect`，避免在 iPad 上因缺少 popover 锚点
///   触发 `UIPopoverPresentationController should have a non-nil sourceView or barButtonItem` 崩溃。
/// - 若 iPad 上系统尚未提供 popover 控制器，则显式指定 `.popover` 呈现方式后再配置；箭头方向置空，
///   锚点取宿主视图中心。
struct ActivityView: UIViewControllerRepresentable {

    // MARK: - 属性

    /// 要分享的内容（`UIImage`、`String` 等）。
    let activityItems: [Any]

    /// 分享面板结束（完成或取消）时在主线程回调；默认 `nil`。
    var onComplete: (() -> Void)?

    // MARK: - 初始化

    init(activityItems: [Any], onComplete: (() -> Void)? = nil) {
        self.activityItems = activityItems
        self.onComplete = onComplete
    }

    // MARK: - UIViewControllerRepresentable

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
        let completion = onComplete
        controller.completionWithItemsHandler = { _, _, _, _ in
            // 统一回主线程，避免在 UIKit 关闭动画中同步改动 SwiftUI 状态。
            DispatchQueue.main.async {
                completion?()
            }
        }
        configurePopover(for: controller)
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {
        // 复用控制器或布局变化时再兜底配置一次，确保 iPad 上 popover 始终有有效锚点。
        configurePopover(for: uiViewController)
    }

    // MARK: - iPad popover 兜底

    private func configurePopover(for controller: UIActivityViewController) {
        // 先加载视图，保证 sourceView 的 bounds 有效。
        controller.loadViewIfNeeded()

        // iPad 上 UIActivityViewController 以 popover 呈现；若系统尚未提供 popover 控制器，
        // 显式指定 .popover，确保能够配置锚点（缺省锚点时系统会在呈现阶段崩溃）。
        if UIDevice.current.userInterfaceIdiom == .pad,
           controller.popoverPresentationController == nil {
            controller.modalPresentationStyle = .popover
        }

        guard let popover = controller.popoverPresentationController else { return }
        popover.sourceView = controller.view
        let bounds = controller.view.bounds
        popover.sourceRect = CGRect(x: bounds.midX, y: bounds.midY, width: 0, height: 0)
        popover.permittedArrowDirections = []
    }
}
