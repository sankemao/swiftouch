import AppKit

/// 轻量 AppKit 画布，取代原来的 SwiftUI Canvas。
///
/// 所有路径与坐标均使用全局 AppKit 坐标（左下角原点）；绘制时统一平移到窗口局部坐标，
/// 因此窗口随笔迹包围盒移动或放大时，无需重建已有路径。
/// 绘制只在浮层窗口的脏区域内由 CoreGraphics 完成，不涉及 SwiftUI 视图图。
final class GestureTrailCanvasView: NSView {
    struct TouchTrail {
        var path: CGPath
        var start: CGPoint
    }

    var mousePath: CGPath?
    var mouseStart: CGPoint?
    var mouseLineWidth: CGFloat = 5
    var lineWidth: CGFloat = 8
    var strokeColor: NSColor = .systemRed
    var trailEnabled = true

    var touchTrails: [TouchTrail] = []
    var hint: String?
    var hintPoint: CGPoint = .zero
    var mouseHint: String?
    var mouseHintPoint: CGPoint = .zero

    override var isOpaque: Bool { false }

    /// 不参与命中测试，浮层窗口本身也已设置 ignoresMouseEvents。
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// 抬手清空：鼠标笔迹、提示一起消失。
    func clearMouse() {
        mousePath = nil
        mouseStart = nil
        mouseHint = nil
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext,
              let window else { return }
        let origin = window.frame.origin
        ctx.saveGState()
        // 路径保存的是全局坐标，平移到窗口局部坐标后绘制。
        ctx.translateBy(x: -origin.x, y: -origin.y)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        if trailEnabled {
            let stroke = strokeColor.cgColor
            for trail in touchTrails {
                ctx.addPath(trail.path)
                ctx.setStrokeColor(stroke)
                ctx.setLineWidth(lineWidth)
                ctx.strokePath()
                drawStartCircle(ctx, at: trail.start, radius: lineWidth, color: stroke)
            }
            if let path = mousePath {
                ctx.addPath(path)
                ctx.setStrokeColor(stroke)
                ctx.setLineWidth(mouseLineWidth)
                ctx.strokePath()
                if let start = mouseStart {
                    drawStartCircle(ctx, at: start, radius: mouseLineWidth, color: stroke)
                }
            }
        }

        if let hint {
            drawHint(text: hint, at: hintPoint, fontSize: 26)
        }
        if let mouseHint {
            drawHint(text: mouseHint, at: mouseHintPoint, fontSize: 28)
        }
        ctx.restoreGState()
    }

    private func drawStartCircle(_ ctx: CGContext, at point: CGPoint, radius: CGFloat, color: CGColor) {
        ctx.setStrokeColor(color.copy(alpha: 0.75) ?? color)
        ctx.setLineWidth(2)
        ctx.strokeEllipse(in: CGRect(
            x: point.x - radius,
            y: point.y - radius,
            width: radius * 2,
            height: radius * 2
        ))
    }

    private func drawHint(text: String, at point: CGPoint, fontSize: CGFloat) {
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.5)
        shadow.shadowBlurRadius = 4
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
            .foregroundColor: strokeColor.withAlphaComponent(0.9),
            .shadow: shadow
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        // 文本中心位于手势点上方 48pt。
        let rect = CGRect(
            x: point.x - size.width / 2,
            y: point.y + 48 - size.height / 2,
            width: size.width,
            height: size.height
        )
        (text as NSString).draw(in: rect, withAttributes: attrs)
    }
}
