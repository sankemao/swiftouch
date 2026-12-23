import Foundation
import CoreGraphics
import Darwin

public struct RecognizedGesture {
    public let gesture: Gesture
    public let centroid: CGPoint   // 归一化坐标
    public let timestamp: Double
}

public struct Trail {
    public let identifier: Int32
    public let points: [CGPoint]   // 归一化坐标
}

private struct FingerState {
    var start: CGPoint
    var current: CGPoint
    var startTime: Double
    var lastTime: Double
    var isDown: Bool
    var trail: [CGPoint]
    var traveled: Double
}

/// 多指触控状态机。只识别触控板手势，不含字符识别与鼠标手势。
public final class GestureRecognizer {
    public var onRecognize: ((RecognizedGesture) -> Void)?
    public var onTrailsChange: (([Trail]) -> Void)?

    /// 判定为滑动所需的质心位移（归一化坐标）。
    public var movementThreshold: Double = 0.10
    /// 判定为点按的最长持续时间（秒）。
    public var tapDurationThreshold: Double = 0.35
    /// 判定为点按的最大手指移动距离（归一化坐标）。
    public var tapMovementThreshold: Double = 0.045

    private var fingers: [Int32: FingerState] = [:]
    private var sessionStart: Double?
    private var maxConcurrent = 0
    private var fired = false
    private var pinchBaseline: Double?
    private var pinchFired = false

    public init() {}

    public func reset() {
        fingers.removeAll()
        sessionStart = nil
        maxConcurrent = 0
        fired = false
        pinchBaseline = nil
        pinchFired = false
        onTrailsChange?([])
    }

    public func process(_ frame: TouchFrame) {
        for point in frame.points {
            switch point.phase {
            case .began:
                let p = CGPoint(x: point.x, y: point.y)
                if var state = fingers[point.identifier], !state.isDown {
                    state.start = p
                    state.current = p
                    state.startTime = frame.timestamp
                    state.lastTime = frame.timestamp
                    state.isDown = true
                    state.trail = [p]
                    state.traveled = 0
                    fingers[point.identifier] = state
                } else if fingers[point.identifier] == nil {
                    fingers[point.identifier] = FingerState(
                        start: p, current: p,
                        startTime: frame.timestamp, lastTime: frame.timestamp,
                        isDown: true, trail: [p], traveled: 0
                    )
                }

            case .moved:
                let p = CGPoint(x: point.x, y: point.y)
                guard var state = fingers[point.identifier] else {
                    fingers[point.identifier] = FingerState(
                        start: p, current: p,
                        startTime: frame.timestamp, lastTime: frame.timestamp,
                        isDown: true, trail: [p], traveled: 0
                    )
                    continue
                }
                state.traveled += distance(p, state.current)
                state.current = p
                state.lastTime = frame.timestamp
                state.isDown = true
                append(p, to: &state.trail)
                fingers[point.identifier] = state

            case .ended:
                let p = CGPoint(x: point.x, y: point.y)
                guard var state = fingers[point.identifier] else { continue }
                state.traveled += distance(p, state.current)
                state.current = p
                state.lastTime = frame.timestamp
                state.isDown = false
                append(p, to: &state.trail)
                fingers[point.identifier] = state
            }
        }

        let down = fingers.values.filter { $0.isDown }
        let concurrent = down.count

        if concurrent > 0 {
            if sessionStart == nil {
                sessionStart = frame.timestamp
                maxConcurrent = 0
                fired = false
                pinchFired = false
                pinchBaseline = nil
            }
            maxConcurrent = max(maxConcurrent, concurrent)
            evaluatePinch(down, timestamp: frame.timestamp)
        }

        // 只在有活动手指时发布轨迹；空闲帧不触发绘制层刷新。
        if concurrent > 0 {
            publishTrails()
        }

        if concurrent == 0 && sessionStart != nil {
            finalize(timestamp: frame.timestamp)
        }
    }

    // MARK: - 内部

    private func evaluatePinch(_ down: [FingerState], timestamp: Double) {
        if down.count >= 3 {
            // 三指以上的手势不参与捏合判定。
            pinchBaseline = nil
            pinchFired = true
            return
        }
        guard down.count == 2 else { return }

        let center = centroid(down.map { $0.current })
        let d = distance(down[0].current, down[1].current)
        if pinchBaseline == nil {
            pinchBaseline = d
            return
        }
        guard let base = pinchBaseline, base > 0.02 else { return }

        let ratio = d / base
        if !pinchFired && ratio > 1.45 {
            fire(.pinchOut, at: center, timestamp: timestamp)
            pinchFired = true
        } else if !pinchFired && ratio < 0.68 {
            fire(.pinchIn, at: center, timestamp: timestamp)
            pinchFired = true
        }
    }

    private func finalize(timestamp: Double) {
        guard let start = sessionStart else { return }
        let duration = timestamp - start
        let states = Array(fingers.values)
        let peak = maxConcurrent
        let maxTravel = states.map { $0.traveled }.max() ?? 0
        let startCenter = centroid(states.map { $0.start })
        let endCenter = centroid(states.map { $0.current })
        let dx = endCenter.x - startCenter.x
        let dy = endCenter.y - startCenter.y
        let displacement = hypot(dx, dy)

        if !fired && peak >= 3 && peak <= 5 {
            if duration <= tapDurationThreshold && maxTravel <= tapMovementThreshold {
                fire(tapGesture(fingers: peak), at: endCenter, timestamp: timestamp)
            } else if displacement >= movementThreshold {
                let direction: SwipeDirection
                if abs(dx) >= abs(dy) {
                    direction = dx > 0 ? .right : .left
                } else {
                    direction = dy > 0 ? .down : .up
                }
                fire(swipeGesture(fingers: peak, direction: direction), at: endCenter, timestamp: timestamp)
            }
        }

        fingers.removeAll()
        sessionStart = nil
        maxConcurrent = 0
        fired = false
        pinchBaseline = nil
        pinchFired = false
        onTrailsChange?([])
    }

    private func fire(_ gesture: Gesture, at point: CGPoint, timestamp: Double) {
        guard !fired else { return }
        fired = true
        onRecognize?(RecognizedGesture(gesture: gesture, centroid: point, timestamp: timestamp))
    }

    private func tapGesture(fingers count: Int) -> Gesture {
        switch count {
        case 3: return .threeFingerTap
        case 4: return .fourFingerTap
        default: return .fiveFingerTap
        }
    }

    private func swipeGesture(fingers count: Int, direction: SwipeDirection) -> Gesture {
        switch count {
        case 3: return .threeFingerSwipe(direction)
        case 4: return .fourFingerSwipe(direction)
        default: return .fiveFingerSwipe(direction)
        }
    }

    private func publishTrails() {
        let trails = fingers
            .filter { $0.value.trail.count > 1 }
            .map { Trail(identifier: $0.key, points: $0.value.trail) }
            .sorted { $0.identifier < $1.identifier }
        onTrailsChange?(trails)
    }

    private func append(_ point: CGPoint, to trail: inout [CGPoint]) {
        trail.append(point)
        if trail.count > 160 {
            trail.removeFirst(trail.count - 160)
        }
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> Double {
        hypot(a.x - b.x, a.y - b.y)
    }

    private func centroid(_ points: [CGPoint]) -> CGPoint {
        guard !points.isEmpty else { return .zero }
        let x = points.reduce(0) { $0 + $1.x } / Double(points.count)
        let y = points.reduce(0) { $0 + $1.y } / Double(points.count)
        return CGPoint(x: x, y: y)
    }
}
