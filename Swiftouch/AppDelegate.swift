import AppKit
import SwiftUI

public final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    public static var shared: AppDelegate?

    private var settingsWindow: NSWindow?
    private var statusItem: NSStatusItem?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        NSApp.setActivationPolicy(.accessory)
        enforceSingleInstance()
        setupStatusItem()
        let permissions = PermissionManager.shared
        permissions.startPolling()
        Task { @MainActor in
            permissions.requestAccessIfNeeded()
            GestureEngine.shared.start()
            // 权限未就绪时直接把设置面板带到前台，让引导入口可见。
            try? await Task.sleep(nanoseconds: 600_000_000)
            if !permissions.accessibilityGranted { self.openSettings() }
        }
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        PermissionManager.shared.stopPolling()
        Task { @MainActor in
            GestureEngine.shared.stop()
        }
        return .terminateNow
    }

    // MARK: - 菜单栏

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "hand.draw", accessibilityDescription: "Swiftouch")
            button.image?.isTemplate = true
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseDown, .rightMouseDown])
        }
        statusItem = item
    }

    @MainActor private func makeStatusMenu() -> NSMenu {
        let menu = NSMenu()
        let engine = GestureEngine.shared

        let toggle = NSMenuItem(title: "手势监听", action: #selector(toggleGestureListening), keyEquivalent: "")
        toggle.target = self
        toggle.state = engine.isRunning ? .on : .off
        menu.addItem(toggle)

        menu.addItem(.separator())

        let settings = NSMenuItem(title: "设置…", action: #selector(openSettings), keyEquivalent: "")
        settings.target = self
        menu.addItem(settings)

        menu.addItem(.separator())

        let status = NSMenuItem(title: engine.statusMessage, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "退出 Swiftouch", action: #selector(quitApp), keyEquivalent: "")
        quit.target = self
        menu.addItem(quit)
        return menu
    }

    @MainActor @objc private func statusItemClicked(_ sender: Any?) {
        guard let event = NSApp.currentEvent, event.type == .rightMouseDown else {
            openSettings()
            return
        }
        statusItem?.popUpMenu(makeStatusMenu())
    }

    @MainActor @objc private func toggleGestureListening() {
        GestureEngine.shared.toggle()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - 设置窗口

    @objc public func openSettings() {
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 980, height: 660),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            window.title = "Swiftouch 设置"
            window.center()
            window.isReleasedWhenClosed = false
            window.minSize = NSSize(width: 880, height: 580)
            window.delegate = self
            window.contentView = NSHostingView(rootView: SettingsView())
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    public func windowDidClose(_ notification: Notification) {
        // 设置面板完全关闭后销毁窗口与 SwiftUI 宿主视图，切断 @ObservedObject 订阅，
        // 避免隐藏窗口在后台随状态变化持续重绘。下次打开时重建。
        guard notification.object as? NSWindow === settingsWindow else { return }
        settingsWindow = nil
    }

    private func enforceSingleInstance() {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.swiftouch.Swiftouch2"
        let others = NSRunningApplication
            .runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        if !others.isEmpty {
            NSApp.terminate(nil)
        }
    }
}
