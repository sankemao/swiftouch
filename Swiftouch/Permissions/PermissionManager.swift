import Foundation
import AppKit
import ApplicationServices
import Combine

public final class PermissionManager: ObservableObject {
    public static let shared = PermissionManager()

    /// macOS 上辅助功能授权同时覆盖 CGEventTap 事件监听，
    /// 因此只需这一项权限，不再单独探测「输入监控」。
    @Published public var accessibilityGranted = false

    private var timer: Timer?
    private var hasPrompted = false

    public func startPolling() {
        refresh()
        guard timer == nil else { return }
        scheduleTimer()
    }

    private func scheduleTimer() {
        timer?.invalidate()
        // 未授权时 1.5 秒查一次，方便用户开启后立刻反映；已授权后降频到 15 秒，
        // 仅用于捕捉用户在系统设置里手动撤销授权的情况。
        let interval: TimeInterval = accessibilityGranted ? 15.0 : 1.5
        let newTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        newTimer.tolerance = interval * 0.2
        timer = newTimer
    }

    /// 打开 App 后主动触发一次系统授权弹窗，避免用户不知道需要开启辅助功能。
    public func requestAccessIfNeeded() {
        guard !hasPrompted else { return }
        hasPrompted = true
        if !AXIsProcessTrusted() { requestAccessibility() }
    }

    public func stopPolling() {
        timer?.invalidate()
        timer = nil
    }

    public func refresh() {
        let granted = AXIsProcessTrusted()
        if Thread.isMainThread {
            applyGranted(granted)
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.applyGranted(granted)
            }
        }
    }

    private func applyGranted(_ granted: Bool) {
        // @Published 即使赋相同值也会发出 objectWillChange，会唤醒所有订阅者重绘。
        guard granted != accessibilityGranted else { return }
        accessibilityGranted = granted
        if timer != nil { scheduleTimer() }
    }

    public func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        refresh()
    }

    public func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        NSWorkspace.shared.open(url)
    }
}
