import Foundation

/// 鼠标手势的 8 个基本方向（数学坐标系，y 向上）。
public enum MouseStrokeDirection: String, Codable, Hashable, Sendable, CaseIterable {
    case up, down, left, right
    case upLeft, upRight, downLeft, downRight

    public var symbol: String {
        switch self {
        case .up: return "↑"
        case .down: return "↓"
        case .left: return "←"
        case .right: return "→"
        case .upLeft: return "↖"
        case .upRight: return "↗"
        case .downLeft: return "↙"
        case .downRight: return "↘"
        }
    }

    public var displayName: String {
        switch self {
        case .up: return "上"
        case .down: return "下"
        case .left: return "左"
        case .right: return "右"
        case .upLeft: return "左上"
        case .upRight: return "右上"
        case .downLeft: return "左下"
        case .downRight: return "右下"
        }
    }

    /// 把数学坐标中的方向角（弧度，y 向上）量化到最近的 45° 扇区。
    public init(angle radians: Double) {
        var a = radians.truncatingRemainder(dividingBy: 2 * .pi)
        if a < 0 { a += 2 * .pi }
        let sector = Int((a + .pi / 8) / (.pi / 4)) % 8
        switch sector {
        case 0: self = .right
        case 1: self = .upRight
        case 2: self = .up
        case 3: self = .upLeft
        case 4: self = .left
        case 5: self = .downLeft
        case 6: self = .down
        default: self = .downRight
        }
    }

    public var isVertical: Bool { self == .up || self == .down }
    public var isHorizontal: Bool { self == .left || self == .right }
    public var isDiagonal: Bool { !isVertical && !isHorizontal }

    /// 相反方向（用于上下 / 左右折返组合）。
    public var opposite: MouseStrokeDirection {
        switch self {
        case .up: return .down
        case .down: return .up
        case .left: return .right
        case .right: return .left
        case .upLeft: return .downRight
        case .upRight: return .downLeft
        case .downLeft: return .upRight
        case .downRight: return .upLeft
        }
    }

    /// 按主轴分量把任意位移量化到 4 个正交方向（水平 / 垂直），用于有拐点的手势。
    public init(orthogonalDX dx: Double, dy: Double) {
        if abs(dy) >= abs(dx) {
            self = dy >= 0 ? .up : .down
        } else {
            self = dx >= 0 ? .right : .left
        }
    }

    /// 数学坐标系（y 向上）中的单位方向向量。
    public var unitVector: (dx: Double, dy: Double) {
        let s = 0.7071067811865476
        switch self {
        case .right: return (1, 0)
        case .up: return (0, 1)
        case .left: return (-1, 0)
        case .down: return (0, -1)
        case .upRight: return (s, s)
        case .upLeft: return (-s, s)
        case .downLeft: return (-s, -s)
        case .downRight: return (s, -s)
        }
    }
}

/// 鼠标手势：由 1~3 个方向段组成（类似浏览器鼠标手势），取代字母模板识别。
public struct MouseGestureStroke: Codable, Hashable, Sendable, Identifiable {
    public let directions: [MouseStrokeDirection]

    public init(_ directions: [MouseStrokeDirection]) {
        self.directions = Array(directions.prefix(3))
    }

    public var id: String { directions.map(\.rawValue).joined(separator: "-") }
    public var displayName: String { directions.map(\.displayName).joined(separator: " → ") }
    public var hint: String { directions.map(\.symbol).joined() }

    /// 出现拐点（多段）的手势只允许水平与垂直方向；单段允许 8 方向（含斜向）。
    public var isValid: Bool {
        guard (1...3).contains(directions.count) else { return false }
        return directions.count == 1 || directions.allSatisfy { !$0.isDiagonal }
    }

    public init?(id: String) {
        let parts = id.split(separator: "-").map(String.init)
        guard (1...3).contains(parts.count) else { return nil }
        let dirs = parts.compactMap(MouseStrokeDirection.init(rawValue:))
        guard dirs.count == parts.count else { return nil }
        let stroke = MouseGestureStroke(dirs)
        guard stroke.isValid else { return nil }
        self.directions = stroke.directions
    }

    public static let left = MouseGestureStroke([.left])
    public static let right = MouseGestureStroke([.right])
    public static let up = MouseGestureStroke([.up])
    public static let down = MouseGestureStroke([.down])

    /// 设置面板展示的手势集合：
    /// - 8 个单方向（含 4 个斜向）；
    /// - 12 个两段正交组合：垂直→水平、水平→垂直、以及上下 / 左右折返；
    /// - 36 个三段正交组合：相邻两段方向不同，与识别器可能输出的拐点手势一一对应。
    /// 共 56 个，保证任何被识别出的手势都有对应的配置项，不会出现「已识别但无处映射」。
    /// 有拐点的手势一律只由水平 / 垂直方向组成。
    public static let allCases: [MouseGestureStroke] = {
        let vertical: [MouseStrokeDirection] = [.down, .up]
        let horizontal: [MouseStrokeDirection] = [.right, .left]
        var result: [MouseGestureStroke] = MouseStrokeDirection.allCases.map { MouseGestureStroke([$0]) }

        // 两段：垂直 → 水平、水平 → 垂直、同轴折返。
        for v in vertical {
            for h in horizontal { result.append(MouseGestureStroke([v, h])) }
        }
        for h in horizontal {
            for v in vertical { result.append(MouseGestureStroke([h, v])) }
        }
        for v in vertical { result.append(MouseGestureStroke([v, v.opposite])) }
        for h in horizontal { result.append(MouseGestureStroke([h, h.opposite])) }

        // 三段：与识别器输出的全部正交序列一一对应（4 × 3 × 3 = 36 种）。
        for v in vertical {
            for h in horizontal {
                for v2 in vertical { result.append(MouseGestureStroke([v, h, v2])) }
            }
        }
        for h in horizontal {
            for v in vertical {
                for h2 in horizontal { result.append(MouseGestureStroke([h, v, h2])) }
            }
        }
        for v in vertical { result.append(MouseGestureStroke([v, v.opposite, v])) }
        for h in horizontal { result.append(MouseGestureStroke([h, h.opposite, h])) }
        for v in vertical {
            for h in horizontal {
                result.append(MouseGestureStroke([v, v.opposite, h]))
                result.append(MouseGestureStroke([v, h, h.opposite]))
                result.append(MouseGestureStroke([h, h.opposite, v]))
                result.append(MouseGestureStroke([h, v, v.opposite]))
            }
        }
        return result
    }()
}

/// 触发鼠标手势所用的按键。
public enum MouseGestureButton: String, Codable, Sendable, CaseIterable {
    case right
    case middle

    public var displayName: String {
        switch self {
        case .right: return "鼠标右键"
        case .middle: return "鼠标中键"
        }
    }
}
