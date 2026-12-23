import Foundation

/// 滑动方向。坐标采用触控板归一化坐标（y 向下增大）。
public enum SwipeDirection: String, Codable, Hashable, Sendable, CaseIterable {
    case left
    case right
    case up
    case down

    public var symbol: String {
        switch self {
        case .left: return "←"
        case .right: return "→"
        case .up: return "↑"
        case .down: return "↓"
        }
    }

    public var displayName: String {
        switch self {
        case .left: return "向左"
        case .right: return "向右"
        case .up: return "向上"
        case .down: return "向下"
        }
    }
}

/// 支持的手势集合。触控板不含画字母；鼠标支持按住中键/右键画轨迹。
/// 不包含 MagicMouse 专有手势。
public enum Gesture: Hashable, Codable, Sendable, Identifiable {
    case threeFingerSwipe(SwipeDirection)
    case fourFingerSwipe(SwipeDirection)
    case fiveFingerSwipe(SwipeDirection)
    case threeFingerTap
    case fourFingerTap
    case fiveFingerTap
    case pinchIn
    case pinchOut
    case mouseDrawn(MouseGestureStroke)

    /// 稳定标识，用于 JSON 字典键。
    public var id: String {
        switch self {
        case .threeFingerSwipe(let d): return "threeFingerSwipe.\(d.rawValue)"
        case .fourFingerSwipe(let d): return "fourFingerSwipe.\(d.rawValue)"
        case .fiveFingerSwipe(let d): return "fiveFingerSwipe.\(d.rawValue)"
        case .threeFingerTap: return "threeFingerTap"
        case .fourFingerTap: return "fourFingerTap"
        case .fiveFingerTap: return "fiveFingerTap"
        case .pinchIn: return "pinchIn"
        case .pinchOut: return "pinchOut"
        case .mouseDrawn(let stroke): return "mouseDrawn.\(stroke.id)"
        }
    }

    public var displayName: String {
        switch self {
        case .threeFingerSwipe(let d): return "三指滑动 \(d.symbol)"
        case .fourFingerSwipe(let d): return "四指滑动 \(d.symbol)"
        case .fiveFingerSwipe(let d): return "五指滑动 \(d.symbol)"
        case .threeFingerTap: return "三指点按"
        case .fourFingerTap: return "四指点按"
        case .fiveFingerTap: return "五指点按"
        case .pinchIn: return "双指捏合（缩小）"
        case .pinchOut: return "双指张开（放大）"
        case .mouseDrawn(let stroke): return "鼠标手势 · \(stroke.displayName)（\(stroke.hint)）"
        }
    }

    public var shortName: String {
        switch self {
        case .threeFingerSwipe(let d): return "3 \(d.symbol)"
        case .fourFingerSwipe(let d): return "4 \(d.symbol)"
        case .fiveFingerSwipe(let d): return "5 \(d.symbol)"
        case .threeFingerTap: return "3 点"
        case .fourFingerTap: return "4 点"
        case .fiveFingerTap: return "5 点"
        case .pinchIn: return "捏合"
        case .pinchOut: return "张开"
        case .mouseDrawn(let stroke): return stroke.hint
        }
    }

    /// 触控板手势列表。
    public static let trackpadGestures: [Gesture] = [
        .threeFingerSwipe(.left), .threeFingerSwipe(.right),
        .threeFingerSwipe(.up), .threeFingerSwipe(.down),
        .fourFingerSwipe(.left), .fourFingerSwipe(.right),
        .fourFingerSwipe(.up), .fourFingerSwipe(.down),
        .fiveFingerSwipe(.left), .fiveFingerSwipe(.right),
        .fiveFingerSwipe(.up), .fiveFingerSwipe(.down),
        .threeFingerTap, .fourFingerTap, .fiveFingerTap,
        .pinchIn, .pinchOut,
    ]

    /// 鼠标拖动手势列表。
    public static let mouseGestures: [Gesture] = MouseGestureStroke.allCases.map { .mouseDrawn($0) }

    public static let all: [Gesture] = trackpadGestures + mouseGestures

    public init?(id: String) {
        if id.hasPrefix("mouseDrawn.") {
            let raw = String(id.dropFirst("mouseDrawn.".count))
            guard let stroke = MouseGestureStroke(id: raw) else { return nil }
            self = .mouseDrawn(stroke)
            return
        }
        switch id {
        case "threeFingerTap": self = .threeFingerTap
        case "fourFingerTap": self = .fourFingerTap
        case "fiveFingerTap": self = .fiveFingerTap
        case "pinchIn": self = .pinchIn
        case "pinchOut": self = .pinchOut
        default:
            let parts = id.split(separator: ".", maxSplits: 1).map(String.init)
            guard parts.count == 2, let d = SwipeDirection(rawValue: parts[1]) else { return nil }
            switch parts[0] {
            case "threeFingerSwipe": self = .threeFingerSwipe(d)
            case "fourFingerSwipe": self = .fourFingerSwipe(d)
            case "fiveFingerSwipe": self = .fiveFingerSwipe(d)
            default: return nil
            }
        }
    }
}
