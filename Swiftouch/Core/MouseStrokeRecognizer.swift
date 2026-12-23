import Foundation
import CoreGraphics

/// 浏览器式鼠标手势识别：先把轨迹用 Ramer-Douglas-Peucker 拟合成折线，再逐段量化方向。
///
/// 相比按固定弧长盲目切段，折线简化能把平滑圆弧的过渡区吸收成单个拐点，
/// 不会中途插出多余斜段（例如下 → 圆弧 → 右 识别为「下右」，而非「下、右下、右」）。
/// 单段手势识别 8 个方向（含斜向）；一旦出现拐点（多段），识别空间收缩为
/// 水平 / 垂直 4 个正交方向，斜方向不参与判断。
/// 输入坐标使用数学坐标系（x 向右、y 向上），由调用方转换。
public final class MouseStrokeRecognizer {
    /// 折线拟合容差（像素）：小于该偏差的弯曲视为平滑过渡，不单独成段。
    private static let simplifyTolerance: Double = 12
    /// 随轨迹长度放大的直线容差比例：起手略偏平的斜向手势会先横走一小段再斜着走，
    /// 这段偏移若按固定 12px 拆段，会被误判成「右 → 下」这类无对应配置的拐点手势。
    /// 以首尾连线距离为准，整体偏离不超过 25% 时仍视为同一条近直线；
    /// 真正的 L 形拐点偏离约 40%~50%，仍会被正常拆段。
    private static let straightToleranceRatio: Double = 0.25
    /// 单个方向段的最小长度，过滤拐点附近的碎段与手抖。
    private static let minSegmentLength: Double = 20
    private static let maxSegments = 3
    /// 笔迹采样最小间距，减少高刷鼠标的冗余点。
    private static let sampleSpacing: Double = 3
    /// 只做上限保护，绝不裁剪起点（裁剪会让绘制的起点圆圈向后跳动）。
    private static let maxTrailPoints = 2048

    private var points: [CGPoint] = []
    private var totalLength = 0.0

    public init() {}

    /// 拖动开始。点为数学坐标。
    public func begin(_ point: CGPoint) {
        points = [point]
        totalLength = 0
    }

    /// 拖动过程中的新点。返回是否已经画出超过最小段长的轨迹。
    @discardableResult
    public func move(_ point: CGPoint) -> Bool {
        appendPoint(point)
        return totalLength >= Self.minSegmentLength
    }

    /// 拖动结束，返回 1~3 段方向序列；超过 3 段或无有效方向时返回 nil。
    public func finish(_ point: CGPoint) -> MouseGestureStroke? {
        appendPoint(point)
        let result = recognize(points)
        reset()
        return result
    }

    /// 当前笔迹（数学坐标），用于实时绘制；起点始终保留。
    public var trail: [CGPoint] { points }

    /// 已采样点数。绘制层据此只取新增点，避免每帧遍历整条轨迹。
    public var pointCount: Int { points.count }

    /// 取出从 `index` 开始的新增点。
    public func points(from index: Int) -> ArraySlice<CGPoint> {
        points[index...]
    }

    /// 实时候选提示：对已画出的轨迹做同样的折线拟合与方向量化。
    /// 开销为 O(n)（整条轨迹 RDP 简化），只应在鼠标静止后按需调用，不要每帧计算。
    public var hintCandidate: MouseGestureStroke? { recognize(points) }

    public func reset() {
        points = []
        totalLength = 0
    }

    // MARK: - 识别

    private func recognize(_ points: [CGPoint]) -> MouseGestureStroke? {
        // 近直线判定容忍与长度成比例的轻微弯曲，但真实拐点（L 形、折返）的偏移远大于该值，仍会被保留。
        var tolerance = Self.simplifyTolerance
        if let first = points.first, let last = points.last {
            let chord = hypot(last.x - first.x, last.y - first.y)
            tolerance = max(Self.simplifyTolerance, chord * Self.straightToleranceRatio)
        }
        var indices = simplify(points, tolerance: tolerance)
        // 上下 / 下上这类共线折返，RDP 的「点到首尾连线距离」接近 0，
        // 会把折返拐点误删；显式补入方向反转点。
        for index in findReversalIndices(points) where !indices.contains(index) {
            indices.append(index)
        }
        indices.sort()
        // 圆弧拐弯会被拟合成「主段 + 短斜段 + 主段」，
        // 若斜段明显短于相邻主段，合并掉它，避免识别出多余的中间斜向。
        var changed = true
        while changed && indices.count >= 4 {
            changed = false
            for i in 1..<(indices.count - 1) {
                let a = points[indices[i - 1]]
                let b = points[indices[i]]
                let c = points[indices[i + 1]]
                let prevLen = hypot(b.x - a.x, b.y - a.y)
                let nextLen = hypot(c.x - b.x, c.y - b.y)
                let prevDir = MouseStrokeDirection(angle: atan2(b.y - a.y, b.x - a.x))
                let nextDir = MouseStrokeDirection(angle: atan2(c.y - b.y, c.x - b.x))
                let prevIsDiagonal = !prevDir.isVertical && !prevDir.isHorizontal
                let nextIsDiagonal = !nextDir.isVertical && !nextDir.isHorizontal
                if nextIsDiagonal && nextLen < 0.6 * prevLen {
                    indices.remove(at: i + 1)
                    changed = true
                    break
                }
                if prevIsDiagonal && prevLen < 0.6 * nextLen {
                    indices.remove(at: i)
                    changed = true
                    break
                }
            }
        }
        guard indices.count >= 2 else { return nil }

        var directions: [MouseStrokeDirection] = []
        for i in 1..<indices.count {
            let a = points[indices[i - 1]]
            let b = points[indices[i]]
            let dx = b.x - a.x
            let dy = b.y - a.y
            guard dx * dx + dy * dy >= Self.minSegmentLength * Self.minSegmentLength else { continue }
            let direction = MouseStrokeDirection(angle: atan2(dy, dx))
            if directions.last != direction { directions.append(direction) }
        }
        guard (1...Self.maxSegments).contains(directions.count) else { return nil }

        // 出现拐点后排除斜方向：重新按 4 个正交方向量化每一段并合并同向，
        // 这样拐点手势只会产出水平 / 垂直方向，手绘略微偏斜也不会误判成斜向。
        if directions.count > 1 {
            var orthogonal: [MouseStrokeDirection] = []
            for i in 1..<indices.count {
                let a = points[indices[i - 1]]
                let b = points[indices[i]]
                let dx = b.x - a.x
                let dy = b.y - a.y
                guard dx * dx + dy * dy >= Self.minSegmentLength * Self.minSegmentLength else { continue }
                let direction = MouseStrokeDirection(orthogonalDX: dx, dy: dy)
                if orthogonal.last != direction { orthogonal.append(direction) }
            }
            guard (1...Self.maxSegments).contains(orthogonal.count) else { return nil }
            directions = orthogonal
        }
        return MouseGestureStroke(directions)
    }

    /// 检测接近 180° 的方向反转点（上下 / 下上等共线折返）。
    /// 以当前点前后各至少 minSegmentLength 的位移向量夹角判断。
    private func findReversalIndices(_ points: [CGPoint]) -> [Int] {
        guard points.count >= 3 else { return [] }
        let lookback = Self.minSegmentLength + 4
        var result: [Int] = []
        var i = 1
        while i < points.count - 1 {
            guard let prev = indexBefore(points, from: i, distance: lookback),
                  let next = indexAfter(points, from: i, distance: lookback) else {
                i += 1
                continue
            }
            let ux = points[i].x - points[prev].x
            let uy = points[i].y - points[prev].y
            let vx = points[next].x - points[i].x
            let vy = points[next].y - points[i].y
            let lu = hypot(ux, uy)
            let lv = hypot(vx, vy)
            guard lu > 0, lv > 0 else {
                i += 1
                continue
            }
            let cosine = (ux * vx + uy * vy) / (lu * lv)
            if cosine < -0.85 {
                result.append(i)
                i = max(i + 1, next - 2)
            } else {
                i += 1
            }
        }
        return result
    }

    private func indexBefore(_ points: [CGPoint], from index: Int, distance: Double) -> Int? {
        var accumulated = 0.0
        var j = index - 1
        while j >= 0 {
            accumulated += hypot(points[j + 1].x - points[j].x, points[j + 1].y - points[j].y)
            if accumulated >= distance { return j }
            j -= 1
        }
        return nil
    }

    private func indexAfter(_ points: [CGPoint], from index: Int, distance: Double) -> Int? {
        var accumulated = 0.0
        var j = index + 1
        while j < points.count {
            accumulated += hypot(points[j].x - points[j - 1].x, points[j].y - points[j - 1].y)
            if accumulated >= distance { return j }
            j += 1
        }
        return nil
    }

    /// 迭代版 RDP 折线简化，返回需要保留的点索引（含首尾）。
    private func simplify(_ points: [CGPoint], tolerance: Double) -> [Int] {
        guard points.count > 2 else { return points.indices.map { $0 } }
        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true
        var stack: [(Int, Int)] = [(0, points.count - 1)]

        while let (start, end) = stack.popLast() {
            guard end - start > 1 else { continue }
            let a = points[start]
            let b = points[end]
            let dx = b.x - a.x
            let dy = b.y - a.y
            let length = hypot(dx, dy)
            var maxDistance = 0.0
            var maxIndex = start
            for i in (start + 1)..<end {
                let p = points[i]
                let distance: Double
                if length < 1e-6 {
                    distance = hypot(p.x - a.x, p.y - a.y)
                } else {
                    distance = abs(dy * (p.x - a.x) - dx * (p.y - a.y)) / length
                }
                if distance > maxDistance {
                    maxDistance = distance
                    maxIndex = i
                }
            }
            if maxDistance > tolerance {
                keep[maxIndex] = true
                stack.append((start, maxIndex))
                stack.append((maxIndex, end))
            }
        }
        return keep.enumerated().compactMap { $0.element ? $0.offset : nil }
    }

    private func appendPoint(_ point: CGPoint) {
        guard let last = points.last else {
            points = [point]
            return
        }
        let dx = point.x - last.x
        let dy = point.y - last.y
        guard dx * dx + dy * dy >= Self.sampleSpacing * Self.sampleSpacing else { return }
        // 达到上限后停止追加，保留完整起点与已有轨迹，不做会移动起点的裁剪。
        guard points.count < Self.maxTrailPoints else { return }
        points.append(point)
        totalLength += hypot(dx, dy)
    }
}
