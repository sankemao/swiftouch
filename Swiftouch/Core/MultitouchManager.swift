import Foundation

/// C 回调无法捕获 Swift 上下文，使用全局函数指针转交到主线程。
private let sfFrameHandler: SFTouchFrameCallback = { frame, _ in
    guard let frame = frame else { return }
    let raw = frame.pointee
    var points: [TouchPoint] = []
    points.reserveCapacity(Int(raw.count))

    if let touches = raw.touches {
        for i in 0..<Int(raw.count) {
            let touch = touches[i]
            guard let phase = TouchPhase(rawValue: touch.phase) else { continue }
            points.append(TouchPoint(
                x: touch.x,
                y: touch.y,
                identifier: touch.identifier,
                phase: phase
            ))
        }
    }

    let touchFrame = TouchFrame(points: points, timestamp: raw.timestamp)
    DispatchQueue.main.async {
        MultitouchManager.shared.onFrame?(touchFrame)
    }
}

/// 私有触控输入的 Swift 门面。所有回调都投递到主线程。
public final class MultitouchManager {
    public static let shared = MultitouchManager()

    public var onFrame: ((TouchFrame) -> Void)?

    private var isStarted = false
    private var lastDeviceCount: Int32 = 0
    private var cachedAvailable = false
    private var refreshTimer: Timer?

    /// 缓存设备可用性，避免查询状态时反复调用 IOKit 枚举设备。
    public var isAvailable: Bool { cachedAvailable }

    public func start() {
        guard !isStarted else { return }
        SFMultitouchStart(sfFrameHandler, nil)
        isStarted = true
        refreshDeviceState()

        refreshTimer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: true) { [weak self] _ in
            self?.checkForDeviceChanges()
        }
        refreshTimer?.tolerance = 1.0
    }

    public func stop() {
        refreshTimer?.invalidate()
        refreshTimer = nil
        SFMultitouchStop()
        isStarted = false
        cachedAvailable = false
    }

    private func refreshDeviceState() {
        let count = SFMultitouchDeviceCount()
        lastDeviceCount = count
        cachedAvailable = count > 0
    }

    private func checkForDeviceChanges() {
        let count = SFMultitouchDeviceCount()
        guard count != lastDeviceCount else { return }
        lastDeviceCount = count
        cachedAvailable = count > 0
        SFMultitouchRefresh()
    }
}
