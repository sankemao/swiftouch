import AppKit
import CoreGraphics

/// 手势动作的事件投递目标。
public enum ActionTargetMode: String, Codable, CaseIterable, Sendable {
    case focused
    case underGesture

    public var displayName: String {
        switch self {
        case .focused: return "当前焦点"
        case .underGesture: return "手势起点正下方"
        }
    }

    public var detail: String {
        switch self {
        case .focused: return "快捷键发送给当前获得焦点的程序"
        case .underGesture: return "快捷键发送给手势起点位置下方的程序，并切换到该程序"
        }
    }
}

public struct ActionTarget {
    public let pid: pid_t?
    public let bundleID: String?

    public init(pid: pid_t?, bundleID: String?) {
        self.pid = pid
        self.bundleID = bundleID
    }
}

/// 根据设置模式解析动作应投递到的目标进程。
public enum ActionTargetResolver {
    /// `gesturePoint` 为 AppKit 全局坐标（原点左下）。
    public static func resolve(mode: ActionTargetMode, gesturePoint: CGPoint?) -> ActionTarget {
        switch mode {
        case .focused:
            return focusedTarget()
        case .underGesture:
            if let point = gesturePoint, let target = windowUnder(point) {
                return target
            }
            // 起点下方没有普通窗口时退回焦点，避免动作丢失。
            return focusedTarget()
        }
    }

    private static func focusedTarget() -> ActionTarget {
        let app = NSWorkspace.shared.frontmostApplication
        return ActionTarget(pid: app?.processIdentifier, bundleID: app?.bundleIdentifier)
    }

    /// 查找 AppKit 全局坐标处最上层的普通窗口（layer 0）所属进程。
    private static func windowUnder(_ appKitPoint: CGPoint) -> ActionTarget? {
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
        ) as? [[String: Any]] else { return nil }

        // CGWindowBounds 使用 Quartz 坐标（原点左上，y 向下）。
        let primaryHeight = NSScreen.main?.frame.height
            ?? NSScreen.screens.first?.frame.height ?? 0
        let quartzPoint = CGPoint(x: appKitPoint.x, y: primaryHeight - appKitPoint.y)
        let selfPID = ProcessInfo.processInfo.processIdentifier

        // 数组按 z 序从顶层到底层排列，首个包含该点且可见的普通窗口即目标。
        for entry in list {
            guard let layer = (entry[kCGWindowLayer as String] as? NSNumber)?.intValue, layer == 0,
                  let rawPID = (entry[kCGWindowOwnerPID as String] as? NSNumber)?.intValue,
                  let pid = pid_t(exactly: rawPID), pid != selfPID,
                  let alpha = (entry[kCGWindowAlpha as String] as? NSNumber)?.doubleValue,
                  alpha > 0.01,
                  let boundsDict = entry[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  bounds.contains(quartzPoint)
            else { continue }
            let app = NSRunningApplication(processIdentifier: pid)
            return ActionTarget(pid: pid, bundleID: app?.bundleIdentifier)
        }
        return nil
    }
}
