import Foundation
import Combine

public struct SettingsDocument: Codable {
    public var globalMappings: [String: GestureAction] = [:]
    public var appMappings: [String: [String: GestureAction]] = [:]
    public var gestureEnabled: Bool = true
    public var showGestureTrail: Bool = true
    public var trailColorHex: String = "#FF3B30"
    public var trailWidth: Double = 8
    public var sensitivity: Double = 0.5
    public var startAtLogin: Bool = false
    public var mouseGestureEnabled: Bool = true
    public var mouseGestureButton: MouseGestureButton = .right
    public var eventTargetMode: ActionTargetMode = .focused

    public init() {}

    /// 旧版配置没有鼠标手势字段，逐项解码以避免整个设置文件被丢弃。
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        globalMappings = (try? container.decode([String: GestureAction].self, forKey: .globalMappings)) ?? [:]
        appMappings = (try? container.decode([String: [String: GestureAction]].self, forKey: .appMappings)) ?? [:]
        gestureEnabled = (try? container.decode(Bool.self, forKey: .gestureEnabled)) ?? true
        showGestureTrail = (try? container.decode(Bool.self, forKey: .showGestureTrail)) ?? true
        trailColorHex = (try? container.decode(String.self, forKey: .trailColorHex)) ?? "#FF3B30"
        trailWidth = (try? container.decode(Double.self, forKey: .trailWidth)) ?? 8
        sensitivity = (try? container.decode(Double.self, forKey: .sensitivity)) ?? 0.5
        startAtLogin = (try? container.decode(Bool.self, forKey: .startAtLogin)) ?? false
        mouseGestureEnabled = (try? container.decode(Bool.self, forKey: .mouseGestureEnabled)) ?? true
        mouseGestureButton = (try? container.decode(MouseGestureButton.self, forKey: .mouseGestureButton)) ?? .right
        eventTargetMode = (try? container.decode(ActionTargetMode.self, forKey: .eventTargetMode)) ?? .focused
    }
}

public final class AppSettings: ObservableObject {
    public static let shared = AppSettings()

    @Published public var document: SettingsDocument {
        didSet { scheduleSave() }
    }

    private let fileURL: URL
    private var saveWorkItem: DispatchWorkItem?

    private init() {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")
        let dir = base.appendingPathComponent("Swiftouch", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("settings.json")

        var loaded = SettingsDocument()
        if let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(SettingsDocument.self, from: data) {
            loaded = decoded
        }
        // 清理旧版字母手势映射（已改为方向段手势），避免残留无效配置。
        loaded.globalMappings = loaded.globalMappings.filter { Gesture(id: $0.key) != nil }
        loaded.appMappings = loaded.appMappings.mapValues { $0.filter { Gesture(id: $0.key) != nil } }
        if loaded.globalMappings.isEmpty && loaded.appMappings.isEmpty {
            loaded.globalMappings = Self.defaultMappings()
        } else {
            // 老配置没有新版鼠标手势映射，补齐默认项方便直接上手。
            for (id, action) in Self.defaultMouseMappings() where loaded.globalMappings[id] == nil {
                loaded.globalMappings[id] = action
            }
        }

        self.fileURL = url
        self.document = loaded
    }

    // MARK: - 动作映射

    public func action(for gesture: Gesture, bundleID: String?) -> GestureAction {
        if let bundleID,
           let perApp = document.appMappings[bundleID],
           let action = perApp[gesture.id] {
            return action
        }
        return document.globalMappings[gesture.id] ?? .none
    }

    public func setAction(_ action: GestureAction, for gesture: Gesture, bundleID: String?) {
        if let bundleID {
            var perApp = document.appMappings[bundleID] ?? [:]
            if action == .none {
                perApp.removeValue(forKey: gesture.id)
            } else {
                perApp[gesture.id] = action
            }
            if perApp.isEmpty {
                document.appMappings.removeValue(forKey: bundleID)
            } else {
                document.appMappings[bundleID] = perApp
            }
        } else {
            if action == .none {
                document.globalMappings.removeValue(forKey: gesture.id)
            } else {
                document.globalMappings[gesture.id] = action
            }
        }
    }

    public var registeredApplications: [String] {
        document.appMappings.keys.sorted()
    }

    public func registerApplication(_ bundleID: String) {
        if document.appMappings[bundleID] == nil {
            document.appMappings[bundleID] = [:]
        }
    }

    public func unregisterApplication(_ bundleID: String) {
        document.appMappings.removeValue(forKey: bundleID)
    }

    // MARK: - 阈值

    /// 返回 0.2 ... 1.0 的识别严格度系数，越大越容易触发。
    public var movementThreshold: Double {
        0.16 - 0.11 * min(max(document.sensitivity, 0), 1)
    }

    public var durationThreshold: Double {
        0.28 + 0.24 * min(max(document.sensitivity, 0), 1)
    }

    // MARK: - 持久化

    public func saveNow() {
        saveWorkItem?.cancel()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(document) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    private func scheduleSave() {
        saveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.saveNow()
        }
        saveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: item)
    }

    private static func defaultMappings() -> [String: GestureAction] {
        var mappings: [String: GestureAction] = [
            Gesture.fourFingerSwipe(.left).id:  .keyShortcut(keyCode: KeyCode.leftArrow, modifiers: cmd),
            Gesture.fourFingerSwipe(.right).id: .keyShortcut(keyCode: KeyCode.rightArrow, modifiers: cmd),
            Gesture.fourFingerSwipe(.up).id:    .keyShortcut(keyCode: KeyCode.upArrow, modifiers: cmd),
            Gesture.fourFingerSwipe(.down).id:  .keyShortcut(keyCode: KeyCode.downArrow, modifiers: cmd),
            Gesture.threeFingerSwipe(.left).id:  .keyShortcut(keyCode: KeyCode.leftArrow, modifiers: cmdShift),
            Gesture.threeFingerSwipe(.right).id: .keyShortcut(keyCode: KeyCode.rightArrow, modifiers: cmdShift),
            Gesture.threeFingerTap.id: .keyShortcut(keyCode: KeyCode.space, modifiers: 0),
        ]
        for (id, action) in defaultMouseMappings() { mappings[id] = action }
        return mappings
    }

    private static var cmd: UInt64 { ModifierFlag.command }
    private static var cmdShift: UInt64 { ModifierFlag.command | ModifierFlag.shift }

    private static func defaultMouseMappings() -> [String: GestureAction] {
        [
            Gesture.mouseDrawn(.left).id:  .keyShortcut(keyCode: KeyCode.leftArrow, modifiers: cmd),
            Gesture.mouseDrawn(.right).id: .keyShortcut(keyCode: KeyCode.rightArrow, modifiers: cmd),
            Gesture.mouseDrawn(.up).id:    .keyShortcut(keyCode: KeyCode.upArrow, modifiers: cmd),
            Gesture.mouseDrawn(.down).id:  .keyShortcut(keyCode: KeyCode.downArrow, modifiers: cmd),
        ]
    }
}
