import Foundation
import ApplicationServices
import AppKit
import CoreGraphics
import OSLog

/// 全局事件监听：触控板手势期间抑制误点击；按住中键/右键拖动时接管为鼠标手势。
///
/// 性能约定：本类的回调运行在 CGEventTap 所在的主线程 RunLoop 上。
/// 回调内禁止同步磁盘 I/O、禁止逐事件创建 Task、禁止访问 NSScreen.screens。
public final class EventTapController {
    public static let shared = EventTapController()

    private static let logger = Logger(subsystem: "com.swiftouch.Swiftouch2", category: "EventTap")

    /// CGEvent 使用左上角原点，NSScreen/SwiftUI 浮层使用左下角原点。
    /// 缓存屏幕高度，避免在高频率事件中反复查询显示配置。
    private static var mainScreenHeight: CGFloat = {
        NSScreen.main?.frame.height ?? NSScreen.screens.first?.frame.height ?? 1080
    }()

    private static func refreshScreenHeight() {
        mainScreenHeight = NSScreen.main?.frame.height ?? NSScreen.screens.first?.frame.height ?? 1080
    }

    private static func appKitPoint(fromCGEventPoint point: CGPoint) -> CGPoint {
        CGPoint(x: point.x, y: mainScreenHeight - point.y)
    }

    /// 触控板手势进行中抑制鼠标点击与滚动。
    public var suppressMouseEvents = false

    /// 鼠标手势开关与触发按键，由设置面板驱动。
    public var mouseGestureEnabled = false
    public var mouseGestureButton: MouseGestureButton = .middle

    /// 按下后需移动超过该距离（像素）才进入手势识别。
    public var activationDistance: Double = 12

    /// 识别完成：方向段序列与手势起点的全局 AppKit 坐标。
    public var onMouseGesture: ((MouseGestureStroke, CGPoint) -> Void)?
    /// 笔迹更新：全局 AppKit 坐标点列。空数组表示抬手清空。
    /// 只传递增量追加后的数组，不附带识别提示（提示改为静止后按需计算）。
    public var onMouseTrail: (([CGPoint]) -> Void)?

    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var screenObserver: NSObjectProtocol?

    private let recognizer = MouseStrokeRecognizer()
    private var recognizing = false
    private var awaitingThreshold = false
    private var gestureOrigin: CGPoint?
    private var gestureOriginAppKit: CGPoint = .zero
    private var strokeActive = false
    /// 合成单击后短暂放行事件，避免自己的 tap 再次拦截。
    private var syntheticUntil = Date.distantPast
    /// 笔迹最高刷新率。鼠标事件可达数百 Hz，60 Hz 已足够流畅。
    private let minimumTrailInterval: TimeInterval = 1.0 / 60.0
    private var lastTrailPublish: CFTimeInterval = 0
    /// 已转换到全局 AppKit 坐标的笔迹，按新增点增量追加，避免每帧 map 整条轨迹。
    private var displayTrail: [CGPoint] = []
    private var publishedPointCount = 0

    public var isRunning: Bool { port != nil }

    /// 系统禁用 tap 后由事件回调重新启用。
    public func reenableTap() {
        guard let port else { return }
        CGEvent.tapEnable(tap: port, enable: true)
    }

    public func start() {
        guard port == nil else { return }

        // 只监听按键与拖动事件。mouseMoved / scrollWheel 会让每次移动或滚动都唤醒本进程，
        // 是空闲 CPU 与系统级卡顿的主要来源；拖动事件由 rightMouseDragged / otherMouseDragged 提供。
        let mask: CGEventMask =
            (CGEventMask(1) << CGEventType.leftMouseDown.rawValue) |
            (CGEventMask(1) << CGEventType.leftMouseUp.rawValue) |
            (CGEventMask(1) << CGEventType.rightMouseDown.rawValue) |
            (CGEventMask(1) << CGEventType.rightMouseUp.rawValue) |
            (CGEventMask(1) << CGEventType.rightMouseDragged.rawValue) |
            (CGEventMask(1) << CGEventType.otherMouseDown.rawValue) |
            (CGEventMask(1) << CGEventType.otherMouseUp.rawValue) |
            (CGEventMask(1) << CGEventType.otherMouseDragged.rawValue)

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: eventTapHandler,
            userInfo: nil
        ) else {
            Self.logger.error("Event tap 创建失败：请检查辅助功能权限")
            return
        }

        port = tap
        let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        source = runLoopSource
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        Self.refreshScreenHeight()
        if screenObserver == nil {
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { _ in Self.refreshScreenHeight() }
        }
        Self.logger.info("Event tap 已创建")
    }

    public func stop() {
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        if let port {
            CFMachPortInvalidate(port)
        }
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
        source = nil
        port = nil
        screenObserver = nil
        suppressMouseEvents = false
        resetMouseGesture()
    }

    public func resetMouseGesture() {
        recognizing = false
        awaitingThreshold = false
        gestureOrigin = nil
        strokeActive = false
        lastTrailPublish = 0
        publishedPointCount = 0
        recognizer.reset()
        if !displayTrail.isEmpty {
            displayTrail = []
            onMouseTrail?([])
        }
    }

    /// 当前轨迹的候选方向（供浮层在鼠标静止 300ms 后按需查询，避免逐帧识别）。
    public var currentHintCandidate: MouseGestureStroke? {
        guard recognizing else { return nil }
        return recognizer.hintCandidate
    }

    // MARK: - 鼠标手势

    private var downType: CGEventType {
        mouseGestureButton == .middle ? .otherMouseDown : .rightMouseDown
    }

    private var upType: CGEventType {
        mouseGestureButton == .middle ? .otherMouseUp : .rightMouseUp
    }

    private var dragType: CGEventType {
        mouseGestureButton == .middle ? .otherMouseDragged : .rightMouseDragged
    }

    private func matchesGestureButton(_ event: CGEvent) -> Bool {
        let number = event.getIntegerValueField(.mouseEventButtonNumber)
        return mouseGestureButton == .middle ? number == 2 : number == 1
    }

    /// 返回 true 表示事件已被手势吞掉。
    /// 必须极快返回：此函数直接阻塞全局鼠标事件流。
    fileprivate func handleMouseGesture(_ event: CGEvent, _ type: CGEventType) -> Bool {
        guard mouseGestureEnabled, Date() > syntheticUntil else { return false }
        guard matchesGestureButton(event) else { return false }

        let location = event.location
        let point = CGPoint(x: location.x, y: -location.y)

        switch type {
        case _ where type == downType:
            // 按下时必须吞掉：macOS 在右键按下瞬间就会弹出菜单，等不到位移阈值。
            awaitingThreshold = true
            recognizing = false
            strokeActive = false
            gestureOrigin = point
            gestureOriginAppKit = Self.appKitPoint(fromCGEventPoint: location)
            recognizer.reset()
            publishedPointCount = 0
            displayTrail = []
            lastTrailPublish = 0
            return true

        case _ where type == dragType && (awaitingThreshold || recognizing):
            if awaitingThreshold {
                guard let origin = gestureOrigin else { return true }
                let dx = point.x - origin.x
                let dy = point.y - origin.y
                guard dx * dx + dy * dy >= activationDistance * activationDistance else {
                    return true
                }
                // 移动超过阈值：进入手势识别，吞掉后续拖动与抬起事件。
                awaitingThreshold = false
                recognizing = true
                recognizer.begin(origin)
            }
            if recognizer.move(point) { strokeActive = true }
            appendNewDisplayPoints()
            publishTrail(force: false)
            return true

        case _ where type == upType && (awaitingThreshold || recognizing):
            let wasRecognizing = recognizing
            let stroke = (wasRecognizing && strokeActive) ? recognizer.finish(point) : nil
            awaitingThreshold = false
            recognizing = false
            strokeActive = false
            gestureOrigin = nil
            recognizer.reset()
            // 抬手立即推空笔迹，浮层当场清空并隐藏，不做停留或渐隐。
            publishedPointCount = 0
            if !displayTrail.isEmpty {
                displayTrail = []
                onMouseTrail?([])
            }
            if let stroke {
                // 已进入手势：屏蔽右键抬起，不让系统响应右键菜单。
                onMouseGesture?(stroke, gestureOriginAppKit)
            } else if !wasRecognizing {
                // 未达到位移阈值就抬手，补发普通右键点击以保留原有菜单行为。
                synthesizeClick(at: location)
            }
            return true

        default:
            return false
        }
    }

    /// 把识别器新增的点（数学坐标，y 向上）转换成全局 AppKit 坐标并追加。
    /// 每帧只处理新增点，避免对整条轨迹做 map。
    private func appendNewDisplayPoints() {
        let count = recognizer.pointCount
        guard count > publishedPointCount else { return }
        let height = Self.mainScreenHeight
        for p in recognizer.points(from: publishedPointCount) {
            displayTrail.append(CGPoint(x: p.x, y: height + p.y))
        }
        publishedPointCount = count
    }

    /// 笔迹刷新：按时间节流到 60 Hz，避免每个鼠标事件都触发绘制。
    private func publishTrail(force: Bool) {
        if !force {
            let now = CFAbsoluteTimeGetCurrent()
            guard now - lastTrailPublish >= minimumTrailInterval else { return }
            lastTrailPublish = now
        } else {
            lastTrailPublish = CFAbsoluteTimeGetCurrent()
        }
        onMouseTrail?(displayTrail)
    }

    /// 按下被吞掉但没有形成拖动，补一次普通单击，保留原有按键行为。
    private func synthesizeClick(at point: CGPoint) {
        let middle = mouseGestureButton == .middle
        let source = CGEventSource(stateID: .hidSystemState)
        let button: CGMouseButton = middle ? .center : .right
        let buttonNumber: Int64 = middle ? 2 : 1

        guard let down = CGEvent(
            mouseEventSource: source,
            mouseType: downType,
            mouseCursorPosition: point,
            mouseButton: button
        ), let up = CGEvent(
            mouseEventSource: source,
            mouseType: upType,
            mouseCursorPosition: point,
            mouseButton: button
        ) else { return }

        down.setIntegerValueField(.mouseEventButtonNumber, value: buttonNumber)
        up.setIntegerValueField(.mouseEventButtonNumber, value: buttonNumber)
        syntheticUntil = Date().addingTimeInterval(0.15)
        down.post(tap: .cgSessionEventTap)
        up.post(tap: .cgSessionEventTap)
    }
}

private let eventTapHandler: CGEventTapCallBack = { _, type, event, _ in
    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
        EventTapController.shared.reenableTap()
        return Unmanaged.passUnretained(event)
    default:
        break
    }

    let controller = EventTapController.shared
    if controller.handleMouseGesture(event, type) { return nil }

    if controller.suppressMouseEvents {
        switch type {
        case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp:
            return nil
        default:
            break
        }
    }

    return Unmanaged.passUnretained(event)
}
