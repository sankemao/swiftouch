import Foundation

/// 与 CGEventFlags 的 rawValue 保持一致，避免模型层依赖 ApplicationServices。
public enum ModifierFlag {
    public static let shift: UInt64 = 1 << 17
    public static let control: UInt64 = 1 << 18
    public static let option: UInt64 = 1 << 19
    public static let command: UInt64 = 1 << 20
}

/// 手势触发后执行的动作。
public enum GestureAction: Hashable, Codable, Sendable {
    case none
    case keyShortcut(keyCode: UInt16, modifiers: UInt64)
    case openApplication(bundleID: String)
    case openURL(String)
    case runCommand(String)

    public var displayName: String {
        switch self {
        case .none:
            return "未设置"
        case .keyShortcut(let keyCode, let modifiers):
            var parts: [String] = []
            if modifiers & ModifierFlag.control != 0 { parts.append("⌃") }
            if modifiers & ModifierFlag.option != 0 { parts.append("⌥") }
            if modifiers & ModifierFlag.shift != 0 { parts.append("⇧") }
            if modifiers & ModifierFlag.command != 0 { parts.append("⌘") }
            parts.append(KeyCode.name(for: keyCode))
            return parts.joined()
        case .openApplication(let bundleID):
            return "打开 \(bundleID)"
        case .openURL(let url):
            return "打开链接 \(url)"
        case .runCommand(let command):
            return "运行命令：\(command)"
        }
    }

    public var isConfigured: Bool {
        if case .none = self { return false }
        return true
    }
}

/// 常见虚拟键码（macOS KeyboardViewer / Carbon 约定）。
public enum KeyCode {
    public static let leftArrow: UInt16 = 123
    public static let rightArrow: UInt16 = 124
    public static let downArrow: UInt16 = 125
    public static let upArrow: UInt16 = 126
    public static let escape: UInt16 = 53
    public static let space: UInt16 = 49
    public static let returnKey: UInt16 = 36
    public static let tab: UInt16 = 48
    public static let delete: UInt16 = 51

    private static let names: [UInt16: String] = [
        123: "←", 124: "→", 125: "↓", 126: "↑", 53: "Esc", 49: "Space",
        36: "Return", 48: "Tab", 51: "Delete", 0: "A", 1: "S", 2: "D", 3: "F",
        4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V", 11: "B", 12: "Q",
        13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2",
        20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7",
        27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[",
        34: "I", 35: "P", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";",
        42: "\\", 43: ",", 44: "/", 45: "N", 46: "M", 47: ".",
    ]

    public static func name(for keyCode: UInt16) -> String {
        names[keyCode] ?? "键码 \(keyCode)"
    }
}
