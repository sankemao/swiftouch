import AppKit
import SwiftUI

public extension Color {
    init(hex: String) {
        self.init(nsColor: NSColor(hex: hex) ?? .systemRed)
    }
}

public extension NSColor {
    /// 解析 "#RRGGBB" 十六进制颜色；非法或缺失时返回 nil。
    convenience init?(hex: String) {
        let cleaned = hex
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let value = Int(cleaned, radix: 16) else { return nil }
        self.init(
            calibratedRed: CGFloat((value >> 16) & 0xFF) / 255.0,
            green: CGFloat((value >> 8) & 0xFF) / 255.0,
            blue: CGFloat(value & 0xFF) / 255.0,
            alpha: 1
        )
    }
}
