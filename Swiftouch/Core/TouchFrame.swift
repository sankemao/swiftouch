import Foundation

public enum TouchPhase: Int32, Sendable {
    /// MTTouchStateMakeTouch
    case began = 1
    /// MTTouchStateTouching
    case moved = 2
    /// MTTouchStateBreakTouch
    case ended = 3
}

public struct TouchPoint: Sendable {
    public let x: Double
    public let y: Double
    public let identifier: Int32
    public let phase: TouchPhase

    public init(x: Double, y: Double, identifier: Int32, phase: TouchPhase) {
        self.x = x
        self.y = y
        self.identifier = identifier
        self.phase = phase
    }
}

public struct TouchFrame: Sendable {
    public let points: [TouchPoint]
    public let timestamp: Double

    public init(points: [TouchPoint], timestamp: Double) {
        self.points = points
        self.timestamp = timestamp
    }
}
