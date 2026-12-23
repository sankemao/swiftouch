import Foundation
import AppKit
import ApplicationServices
import OSLog

public enum ActionExecutor {
    private static let logger = Logger(subsystem: "com.swiftouch.Swiftouch2", category: "Action")

    /// 串行化投递任务，避免连续手势时焦点恢复互相覆盖。
    private static var deliveryQueue: Task<Void, Never>?

    /// `target` 与 `mode` 决定快捷键发给谁：
    /// - `.focused`：走系统输入路径，交给当前焦点程序；
    /// - `.underGesture`：目标若不是前台程序，先激活它再投递，并保持其为前台。
    ///   macOS 下后台 Cocoa 应用没有 key window，单纯 `postToPid` 会被忽略。
    public static func execute(
        _ action: GestureAction,
        target: ActionTarget,
        mode: ActionTargetMode,
        completion: (() -> Void)? = nil
    ) {
        switch action {
        case .none:
            completion?()

        case .keyShortcut(let keyCode, let modifiers):
            enqueue { @MainActor in
                await deliverKey(keyCode: keyCode, modifiers: modifiers, target: target, mode: mode)
                completion?()
            }

        case .openApplication(let bundleID):
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                let configuration = NSWorkspace.OpenConfiguration()
                NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, _ in }
            }
            completion?()

        case .openURL(let string):
            guard let url = URL(string: string), url.scheme != nil else {
                completion?()
                return
            }
            NSWorkspace.shared.open(url)
            completion?()

        case .runCommand(let command):
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-c", command]
            try? process.run()
            completion?()
        }
    }

    private static func enqueue(_ work: @escaping @MainActor () async -> Void) {
        let previous = deliveryQueue
        let task = Task { @MainActor in
            await previous?.value
            await work()
        }
        deliveryQueue = task
    }

    @MainActor
    private static func deliverKey(
        keyCode: UInt16,
        modifiers: UInt64,
        target: ActionTarget,
        mode: ActionTargetMode
    ) async {
        let original = NSWorkspace.shared.frontmostApplication
        let targetApp = target.pid.flatMap { NSRunningApplication(processIdentifier: $0) }
        let needsActivation = mode == .underGesture
            && targetApp != nil
            && targetApp?.processIdentifier != original?.processIdentifier

        if needsActivation, let targetApp {
            logger.info("投递手势快捷键到起点下方程序：\(target.bundleID ?? "未知", privacy: .public) pid=\(targetApp.processIdentifier)，激活后保持前台（原焦点 \(original?.bundleIdentifier ?? "无", privacy: .public)）")
            targetApp.activate()
            // 等待目标应用完成激活并建立 key window，再投递按键；结束后不还原焦点。
            try? await Task.sleep(nanoseconds: 90_000_000)
            postKey(keyCode: keyCode, modifiers: modifiers)
            try? await Task.sleep(nanoseconds: 120_000_000)
        } else {
            logger.info("投递手势快捷键到当前焦点：\(original?.bundleIdentifier ?? "无", privacy: .public)")
            postKey(keyCode: keyCode, modifiers: modifiers)
            try? await Task.sleep(nanoseconds: 120_000_000)
        }
    }

    private static func postKey(keyCode: UInt16, modifiers: UInt64) {
        let flags = CGEventFlags(rawValue: modifiers)
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false) else {
            return
        }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }
}
