import AVFoundation
import Combine
import SwiftUI
import UIKit

// MARK: - CameraState

/// 扫码页相机状态。`.unavailable` 携带面向用户的中文说明。
enum CameraState: Equatable {
    case idle
    case requesting
    case ready
    case denied
    case restricted
    case unavailable(String)
}

// MARK: - QRScannerController

/// AVFoundation 扫码控制器。
///
/// 线程约定：
/// - `AVCaptureSession` 的配置与 `startRunning` / `stopRunning` 全部在专用后台队列 `sessionQueue`；
/// - `@Published state`、`onCode`、`hasDeliveredCode` 只在主线程读写；
/// - 元数据回调队列为主队列，识别到第一个 QR 后立即停止 session 并回调一次（防重复）。
final class QRScannerController: NSObject, ObservableObject, AVCaptureMetadataOutputObjectsDelegate {

    /// 预览层与控制器共用的 session。
    let session = AVCaptureSession()

    /// 相机权限与运行状态。
    @Published private(set) var state: CameraState = .idle

    /// 识别到二维码字符串时在主线程回调；每个扫描周期只回调一次。
    var onCode: ((String) -> Void)?

    private let sessionQueue = DispatchQueue(label: "com.jxx.jxxotp.camera.session")
    private let metadataOutput = AVCaptureMetadataOutput()
    private var isConfigured = false
    /// 仅主线程访问：本轮扫描是否已经回调过识别结果。
    private var hasDeliveredCode = false

    deinit {
        // 视图销毁时兜底停止 session（不阻塞调用线程）。
        let session = self.session
        let queue = sessionQueue
        queue.async {
            if session.isRunning {
                session.stopRunning()
            }
        }
    }

    // MARK: - 启动 / 停止

    /// 本轮扫描是否已识别到二维码并停止 session（等待“重新扫描”）。
    /// 仅主线程读取。
    var isAwaitingRetry: Bool {
        hasDeliveredCode
    }

    /// 进入扫码页时调用：检查权限，必要时请求，然后配置并启动 session。
    /// 可重复调用（例如从系统设置返回后）。
    func start() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in
                self?.start()
            }
            return
        }

        // 模拟器 / 无相机设备：直接给出友好提示，不触发无意义的权限弹窗。
        let hasCameraDevice = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil
            || AVCaptureDevice.default(for: .video) != nil
        guard hasCameraDevice else {
            publishState(.unavailable("当前设备没有可用相机，请改用相册、粘贴链接或手动输入。"))
            return
        }

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureAndStartIfNeeded()
        case .notDetermined:
            requestAccessIfNeeded()
        case .denied:
            publishState(.denied)
        case .restricted:
            publishState(.restricted)
        @unknown default:
            publishState(.denied)
        }
    }

    /// 离开扫码页时调用：在后台队列停止 session。
    func stop() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    /// 解析失败后“重新扫描”：清除已识别标记并重新启动 session。
    func resetForNewScan() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in
                self?.resetForNewScan()
            }
            return
        }
        hasDeliveredCode = false
        start()
    }

    // MARK: - 权限

    private func requestAccessIfNeeded() {
        guard state != .requesting else { return }
        publishState(.requesting)
        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if granted {
                    self.configureAndStartIfNeeded()
                } else {
                    self.publishState(.denied)
                }
            }
        }
    }

    private func publishState(_ newState: CameraState) {
        if Thread.isMainThread {
            state = newState
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.state = newState
            }
        }
    }

    // MARK: - 配置与启动

    private func configureAndStartIfNeeded() {
        // 仅主线程调用。
        guard !hasDeliveredCode else { return }

        sessionQueue.async { [weak self] in
            guard let self = self else { return }

            if !self.isConfigured {
                guard self.configureSession() else { return }
                self.isConfigured = true
            }

            if !self.session.isRunning {
                self.session.startRunning()
            }

            if self.session.isRunning {
                self.publishState(.ready)
            } else {
                self.publishState(.unavailable("无法启动相机，请重试或改用相册、粘贴链接、手动输入。"))
            }
        }
    }

    /// 在 `sessionQueue` 上配置 session。失败时通过 `publishState` 给出中文原因。
    private func configureSession() -> Bool {
        session.beginConfiguration()
        defer { session.commitConfiguration() }

        if session.canSetSessionPreset(.high) {
            session.sessionPreset = .high
        }

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
            ?? AVCaptureDevice.default(for: .video) else {
            publishState(.unavailable("当前设备没有可用相机，请改用相册、粘贴链接或手动输入。"))
            return false
        }

        let input: AVCaptureDeviceInput
        do {
            input = try AVCaptureDeviceInput(device: device)
        } catch {
            publishState(.unavailable("无法初始化相机，请改用相册、粘贴链接或手动输入。"))
            return false
        }

        guard session.canAddInput(input) else {
            publishState(.unavailable("无法初始化相机，请改用相册、粘贴链接或手动输入。"))
            return false
        }
        session.addInput(input)

        guard session.canAddOutput(metadataOutput) else {
            session.removeInput(input)
            publishState(.unavailable("无法初始化二维码识别，请改用相册、粘贴链接或手动输入。"))
            return false
        }
        session.addOutput(metadataOutput)

        // 必须在 addOutput 之后设置，并先检查设备支持的类型。
        guard metadataOutput.availableMetadataObjectTypes.contains(.qr) else {
            session.removeOutput(metadataOutput)
            session.removeInput(input)
            publishState(.unavailable("当前设备不支持二维码扫描，请改用相册、粘贴链接或手动输入。"))
            return false
        }
        metadataOutput.metadataObjectTypes = [.qr]
        metadataOutput.setMetadataObjectsDelegate(self, queue: .main)

        return true
    }

    // MARK: - AVCaptureMetadataOutputObjectsDelegate

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        // 回调队列为主队列。
        guard !hasDeliveredCode else { return }

        for object in metadataObjects {
            guard let readable = object as? AVMetadataMachineReadableCodeObject,
                  readable.type == .qr,
                  let value = readable.stringValue,
                  !value.isEmpty else {
                continue
            }

            hasDeliveredCode = true
            stopSessionAfterDetection()
            onCode?(value)
            return
        }
    }

    private func stopSessionAfterDetection() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }
}

// MARK: - CameraPreviewView

/// 以 `AVCaptureVideoPreviewLayer` 作为 backing layer 的 UIView，随视图尺寸自动布局。
final class CameraPreviewView: UIView {
    override class var layerClass: AnyClass {
        AVCaptureVideoPreviewLayer.self
    }

    var previewLayer: AVCaptureVideoPreviewLayer {
        // layerClass 已固定为 AVCaptureVideoPreviewLayer。
        layer as! AVCaptureVideoPreviewLayer
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        previewLayer.frame = bounds
    }
}

// MARK: - CameraPreviewRepresentable

/// 把 `CameraPreviewView` 包进 SwiftUI。预览层使用 `.resizeAspectFill` 铺满容器。
struct CameraPreviewRepresentable: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> CameraPreviewView {
        let view = CameraPreviewView()
        view.backgroundColor = .black
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: CameraPreviewView, context: Context) {
        if uiView.previewLayer.session !== session {
            uiView.previewLayer.session = session
        }
        uiView.previewLayer.videoGravity = .resizeAspectFill
    }
}
