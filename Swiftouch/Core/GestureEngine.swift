import Foundation
import AppKit
import Combine
import OSLog

@MainActor
public final class GestureEngine: ObservableObject {
    public static let shared = GestureEngine()
    private static let logger = Logger(subsystem: "com.swiftouch.Swiftouch2", category: "GestureEngine")

    @Published public private(set) var isRunning = false
    @Published public private(set) var lastGesture: Gesture?
    @Published public private(set) var statusMessage = "未启动"
    @Published public private(set) var eventTapActive = false

    private let recognizer = GestureRecognizer()
    private let overlay = GestureOverlayWindow()
    private var settingsCancellable: AnyCancellable?
    private var permissionCancellable: AnyCancellable?

    public func start() {
        guard !isRunning else { return }

        applySettings()

        // 所有输入回调都已在主线程投递，直接用 MainActor.assumeIsolated 消费，
        // 避免每个触点帧/鼠标事件都额外创建一个 Task。
        MultitouchManager.shared.onFrame = { [weak self] frame in
            MainActor.assumeIsolated { self?.recognizer.process(frame) }
        }
        recognizer.onRecognize = { [weak self] result in
            MainActor.assumeIsolated { self?.handle(result) }
        }
        recognizer.onTrailsChange = { [weak self] trails in
            MainActor.assumeIsolated { self?.overlay.update(trails: trails) }
        }
        EventTapController.shared.onMouseTrail = { [weak self] points in
            MainActor.assumeIsolated { self?.overlay.updateMouseTrail(points) }
        }
        overlay.hintProvider = { EventTapController.shared.currentHintCandidate }
        EventTapController.shared.onMouseGesture = { [weak self] token, origin in
            MainActor.assumeIsolated { self?.handleMouseGesture(token, at: origin) }
        }

        MultitouchManager.shared.start()
        retryEventTap()
        overlay.show()

        isRunning = true
        refreshStatus()

        settingsCancellable = AppSettings.shared.$document
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.applySettings() }
            }
        permissionCancellable = PermissionManager.shared.$accessibilityGranted
            .dropFirst()
            .sink { [weak self] granted in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if granted { self.retryEventTap() }
                    self.refreshStatus()
                }
            }
    }

    public func stop() {
        settingsCancellable?.cancel()
        settingsCancellable = nil
        permissionCancellable?.cancel()
        permissionCancellable = nil
        MultitouchManager.shared.stop()
        EventTapController.shared.stop()
        overlay.hide()
        recognizer.reset()
        isRunning = false
        eventTapActive = false
        statusMessage = "已停止"
    }

    public func toggle() {
        if isRunning { stop() } else { start() }
    }

    /// 权限变化或用户点击“重试”后重新建立事件监听。
    public func retryEventTap() {
        EventTapController.shared.start()
        eventTapActive = EventTapController.shared.isRunning
        refreshStatus()
    }

    private func refreshStatus() {
        guard isRunning else { return }
        let status: String
        if !eventTapActive {
            status = "事件监听未就绪：请授权辅助功能后重试"
        } else {
            let hasTrackpad = MultitouchManager.shared.isAvailable
            let mouseEnabled = AppSettings.shared.document.mouseGestureEnabled
            if hasTrackpad && mouseEnabled {
                status = "正在监听触控板与鼠标手势"
            } else if hasTrackpad {
                status = "正在监听触控板手势"
            } else if mouseEnabled {
                status = "未检测到触控板，鼠标手势仍可用"
            } else {
                status = "未检测到可用输入设备，请检查系统权限或硬件"
            }
        }
        if statusMessage != status { statusMessage = status }
    }

    // MARK: - 内部

    private func applySettings() {
        let document = AppSettings.shared.document
        recognizer.movementThreshold = AppSettings.shared.movementThreshold
        recognizer.tapDurationThreshold = AppSettings.shared.durationThreshold
        overlay.lineWidth = CGFloat(document.trailWidth)
        overlay.mouseLineWidth = max(3, CGFloat(document.trailWidth) * 0.7)
        overlay.colorHex = document.trailColorHex
        overlay.trailEnabled = document.showGestureTrail
        EventTapController.shared.mouseGestureEnabled = document.mouseGestureEnabled
        EventTapController.shared.mouseGestureButton = document.mouseGestureButton
        if !document.mouseGestureEnabled { EventTapController.shared.resetMouseGesture() }
        refreshStatus()
    }

    private func handleMouseGesture(_ token: MouseGestureStroke, at origin: CGPoint) {
        // 鼠标手势抬手即清空笔迹与提示，不再显示方向提示也不驻留窗口。
        overlay.clearMouseStroke()
        handle(
            RecognizedGesture(
                gesture: .mouseDrawn(token),
                centroid: .zero,
                timestamp: Date().timeIntervalSinceReferenceDate
            ),
            gesturePoint: origin
        )
    }

    /// 把触控板手势的归一化质心还原为 AppKit 全局坐标。
    private func screenPoint(fromNormalized point: CGPoint) -> CGPoint {
        let frames = NSScreen.screens.map(\.frame)
        let minX = frames.map(\.minX).min() ?? 0
        let minY = frames.map(\.minY).min() ?? 0
        let maxX = frames.map(\.maxX).max() ?? 1
        let maxY = frames.map(\.maxY).max() ?? 1
        return CGPoint(
            x: minX + point.x * (maxX - minX),
            y: maxY - point.y * (maxY - minY)
        )
    }

    private func handle(_ result: RecognizedGesture, gesturePoint: CGPoint? = nil) {
        lastGesture = result.gesture
        // 鼠标手势抬手即清空浮层，不再显示触控板式的驻留提示。
        if case .mouseDrawn = result.gesture {
        } else {
            overlay.flash(result.gesture, at: result.centroid)
        }

        let document = AppSettings.shared.document
        guard document.gestureEnabled else { return }

        let mode = document.eventTargetMode
        let point: CGPoint? = mode == .underGesture
            ? (gesturePoint ?? screenPoint(fromNormalized: result.centroid))
            : nil
        let target = ActionTargetResolver.resolve(mode: mode, gesturePoint: point)
        let action = AppSettings.shared.action(for: result.gesture, bundleID: target.bundleID)

        if mode == .underGesture {
            Self.logger.info("手势目标解析：point=\(String(describing: point), privacy: .public) pid=\(target.pid ?? -1) bundle=\(target.bundleID ?? "无", privacy: .public)")
        }

        EventTapController.shared.suppressMouseEvents = true
        ActionExecutor.execute(action, target: target, mode: mode) {
            MainActor.assumeIsolated {
                EventTapController.shared.suppressMouseEvents = false
            }
        }
    }
}
