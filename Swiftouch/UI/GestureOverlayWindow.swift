import AppKit

/// 轨迹浮层：显示鼠标与触控板手势轨迹，不拦截任何鼠标事件。
///
/// 性能约定：
/// - 不再使用常驻的 SwiftUI 全屏透明窗口。浮层窗口尺寸始终限制在当前笔迹包围盒
///   + 内边距内，避免全屏 2x 透明图层带来的数十 MB 内存与整屏逐帧合成开销。
/// - 空闲时销毁窗口（orderOut 并释放 contentView），下次绘制时按需重建。
/// - 鼠标轨迹增量追加到缓存的 CGPath，每帧只重绘同一路径，不重新计算 SwiftUI 视图图。
@MainActor
public final class GestureOverlayWindow {
    private var window: NSWindow?
    private let canvas = GestureTrailCanvasView()
    private var fadeTimer: Timer?
    private var hintTimer: Timer?

    /// 所有屏幕的并集（全局 AppKit 坐标），用于把归一化触控板坐标还原到屏幕。
    private var screenUnion: CGRect = .zero

    private var mousePath: CGMutablePath?
    private var mousePointCount = 0
    private var mouseBounds: CGRect?
    private var mouseLastPoint: CGPoint = .zero
    private var touchBounds: CGRect?

    /// 鼠标静止后按需获取当前候选方向，避免每一帧都做整条轨迹的 RDP 识别。
    public var hintProvider: (() -> MouseGestureStroke?)?

    public var lineWidth: CGFloat = 8 {
        didSet { canvas.lineWidth = lineWidth; refreshIfVisible() }
    }

    public var colorHex: String = "#FF3B30" {
        didSet {
            canvas.strokeColor = NSColor(hex: colorHex) ?? .systemRed
            refreshIfVisible()
        }
    }

    public var trailEnabled: Bool = true {
        didSet { canvas.trailEnabled = trailEnabled; refreshIfVisible() }
    }

    public var mouseLineWidth: CGFloat = 5 {
        didSet { canvas.mouseLineWidth = mouseLineWidth; refreshIfVisible() }
    }

    public init() {
        canvas.lineWidth = lineWidth
        canvas.mouseLineWidth = mouseLineWidth
        canvas.strokeColor = NSColor(hex: colorHex) ?? .systemRed
        canvas.trailEnabled = trailEnabled
    }

    /// 引擎启动时调用：只记录屏幕范围，不创建常驻窗口。
    public func show() {
        guard window == nil else { return }
        var union = CGRect.null
        for screen in NSScreen.screens {
            union = union.union(screen.frame)
        }
        screenUnion = union.isNull ? CGRect(x: 0, y: 0, width: 1920, height: 1080) : union
    }

    /// 引擎停止时调用：销毁窗口并清空全部状态。
    public func hide() {
        invalidateTimers()
        window?.orderOut(nil)
        window?.contentView = nil
        window = nil
        resetState()
    }

    private func resetState() {
        mousePath = nil
        mousePointCount = 0
        mouseBounds = nil
        touchBounds = nil
        canvas.mousePath = nil
        canvas.mouseStart = nil
        canvas.mouseHint = nil
        canvas.touchTrails = []
        canvas.hint = nil
    }

    private func invalidateTimers() {
        fadeTimer?.invalidate()
        fadeTimer = nil
        hintTimer?.invalidate()
        hintTimer = nil
    }

    private func refreshIfVisible() {
        guard window != nil else { return }
        canvas.needsDisplay = true
    }

    // MARK: - 触控板轨迹

    public func update(trails: [Trail]) {
        fadeTimer?.invalidate()
        fadeTimer = nil
        if canvas.hint != nil { canvas.hint = nil }

        guard !trails.isEmpty else {
            canvas.touchTrails = []
            touchBounds = nil
            refreshIfVisible()
            hideIfIdle()
            return
        }

        if screenUnion.isEmpty { show() }
        let frame = screenUnion
        var bounds = CGRect.null
        var built: [GestureTrailCanvasView.TouchTrail] = []
        built.reserveCapacity(trails.count)
        for trail in trails where trail.points.count > 1 {
            let path = CGMutablePath()
            var start = CGPoint.zero
            for (index, point) in trail.points.enumerated() {
                // 归一化坐标（原点左上）→ 全局 AppKit 坐标（原点左下）。
                let p = CGPoint(
                    x: frame.minX + point.x * frame.width,
                    y: frame.maxY - point.y * frame.height
                )
                if index == 0 {
                    start = p
                    path.move(to: p)
                } else {
                    path.addLine(to: p)
                }
                bounds = bounds.union(CGRect(origin: p, size: .zero))
            }
            built.append(.init(path: path, start: start))
        }

        canvas.touchTrails = built
        touchBounds = bounds.isNull ? nil : bounds
        if var required = touchBounds {
            if let hintPoint = canvas.hint != nil ? canvas.hintPoint : nil {
                required = required.union(hintArea(around: hintPoint))
            }
            ensureWindow(for: required)
        }
        canvas.needsDisplay = true
    }

    /// 触控板手势识别后的文字提示（显示 0.7 秒后消失）。
    public func flash(_ gesture: Gesture, at point: CGPoint) {
        if screenUnion.isEmpty { show() }
        let frame = screenUnion
        let p = CGPoint(
            x: frame.minX + point.x * frame.width,
            y: frame.maxY - point.y * frame.height
        )
        canvas.hint = gesture.displayName
        canvas.hintPoint = p
        ensureWindow(for: hintArea(around: p))
        canvas.needsDisplay = true

        fadeTimer?.invalidate()
        let timer = Timer(timeInterval: 0.7, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.endFlash() }
        }
        fadeTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func endFlash() {
        fadeTimer = nil
        canvas.hint = nil
        canvas.touchTrails = []
        touchBounds = nil
        canvas.needsDisplay = true
        hideIfIdle()
    }

    // MARK: - 鼠标手势轨迹

    /// 鼠标笔迹实时更新；传空数组表示抬手清空。
    public func updateMouseTrail(_ points: [CGPoint]) {
        fadeTimer?.invalidate()
        fadeTimer = nil
        if canvas.hint != nil { canvas.hint = nil }

        guard !points.isEmpty else {
            clearMouseStroke()
            return
        }

        if mousePath == nil || points.count < mousePointCount {
            // 新的一笔：完整重建路径（通常只有 2 个点）。
            let path = CGMutablePath()
            path.move(to: points[0])
            var bounds = CGRect(origin: points[0], size: .zero)
            for point in points.dropFirst() {
                path.addLine(to: point)
                bounds = bounds.union(CGRect(origin: point, size: .zero))
            }
            mousePath = path
            mouseBounds = bounds
            mousePointCount = points.count
            if hintTimer != nil {
                hintTimer?.invalidate()
                hintTimer = nil
            }
            if canvas.mouseHint != nil { canvas.mouseHint = nil }
        } else if points.count > mousePointCount {
            // 只追加新增点，不遍历、不重算已有轨迹。
            guard let path = mousePath else { return }
            var bounds = mouseBounds ?? .zero
            for index in mousePointCount..<points.count {
                let point = points[index]
                path.addLine(to: point)
                bounds = bounds.union(CGRect(origin: point, size: .zero))
            }
            mouseBounds = bounds
            mousePointCount = points.count
        } else {
            return
        }

        mouseLastPoint = points[points.count - 1]
        canvas.mousePath = mousePath
        canvas.mouseStart = points[0]

        var required = mouseBounds ?? .zero
        if canvas.mouseHint != nil {
            required = required.union(hintArea(around: canvas.mouseHintPoint))
        }
        ensureWindow(for: required)
        canvas.needsDisplay = true

        // 每次新点都重置 300ms 静止计时；静止后按需计算候选方向。
        scheduleIdleHint()
    }

    /// 抬手即刻清空鼠标笔迹与提示并销毁浮层窗口；识别提示也不再驻留。
    public func clearMouseStroke() {
        hintTimer?.invalidate()
        hintTimer = nil
        mousePath = nil
        mousePointCount = 0
        mouseBounds = nil
        canvas.clearMouse()
        hideIfIdle()
    }

    private func scheduleIdleHint() {
        if let hintTimer {
            hintTimer.fireDate = Date().addingTimeInterval(0.3)
            return
        }
        let timer = Timer(timeInterval: 0.3, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.showIdleHintIfNeeded() }
        }
        hintTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func showIdleHintIfNeeded() {
        hintTimer = nil
        guard mousePath != nil, let stroke = hintProvider?() else {
            if canvas.mouseHint != nil {
                canvas.mouseHint = nil
                canvas.needsDisplay = true
            }
            return
        }
        let hint = stroke.hint
        guard canvas.mouseHint != hint else { return }
        canvas.mouseHint = hint
        canvas.mouseHintPoint = mouseLastPoint
        let required = (mouseBounds ?? .zero).union(hintArea(around: mouseLastPoint))
        ensureWindow(for: required)
        canvas.needsDisplay = true
    }

    // MARK: - 窗口

    private func hintArea(around point: CGPoint) -> CGRect {
        CGRect(origin: point, size: .zero).insetBy(dx: -120, dy: -90)
    }

    /// 按需创建或放大浮层窗口：窗口只覆盖笔迹包围盒 + 内边距，不再覆盖整块屏幕。
    private func ensureWindow(for content: CGRect) {
        let padding = max(48, mouseLineWidth * 4 + 20)
        let required = content.insetBy(dx: -padding, dy: -padding)

        if let window {
            // 内容超出当前窗口时才放大；一次多留一段余量，减少长轨迹拖动期间的窗口缩放次数。
            if !window.frame.contains(required) {
                let grow: CGFloat = 80
                let expanded = required.insetBy(dx: -grow, dy: -grow)
                window.setFrame(window.frame.union(expanded), display: false)
            }
            return
        }

        let window = NSWindow(
            contentRect: required,
            styleMask: [],
            backing: .buffered,
            defer: false
        )
        window.level = NSWindow.Level(Int(CGWindowLevelForKey(.maximumWindow)))
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.animationBehavior = .none
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        canvas.frame = NSRect(origin: .zero, size: required.size)
        canvas.autoresizingMask = [.width, .height]
        window.contentView = canvas
        window.orderFrontRegardless()
        self.window = window
    }

    /// 鼠标笔迹、触控板轨迹与文字提示都清空后才销毁窗口，防止某一路清空误关另一路。
    private func hideIfIdle() {
        guard mousePath == nil, canvas.touchTrails.isEmpty,
              canvas.hint == nil, canvas.mouseHint == nil else { return }
        guard let window else { return }
        window.orderOut(nil)
        window.contentView = nil
        self.window = nil
        canvas.mousePath = nil
        canvas.mouseStart = nil
        canvas.mouseHint = nil
        canvas.touchTrails = []
        canvas.hint = nil
        touchBounds = nil
    }
}
