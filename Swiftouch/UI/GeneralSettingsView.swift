import SwiftUI
import AppKit
import ServiceManagement

struct GeneralSettingsView: View {
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var engine = GestureEngine.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                GroupBox("运行状态") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Circle()
                                .fill(engine.isRunning ? Color.green : Color.orange)
                                .frame(width: 10, height: 10)
                            Text(engine.statusMessage)
                            Spacer()
                            Button(engine.isRunning ? "停止监听" : "开始监听") {
                                engine.toggle()
                            }
                        }
                        if let gesture = engine.lastGesture {
                            Text("最近识别：\(gesture.displayName)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Toggle("启用手势动作", isOn: binding(\.gestureEnabled))
                    }
                    .padding(8)
                }

                GroupBox("权限") {
                    PermissionsView()
                        .padding(8)
                }

                GroupBox("轨迹绘制") {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("绘制手势轨迹", isOn: binding(\.showGestureTrail))
                        HStack {
                            Text("颜色")
                            ColorPicker("", selection: colorBinding)
                                .labelsHidden()
                                .frame(width: 60)
                        }
                        HStack {
                            Text("线宽")
                            Slider(value: binding(\.trailWidth), in: 2...20, step: 1)
                            Text(String(format: "%.0f", settings.document.trailWidth))
                                .frame(width: 28, alignment: .trailing)
                        }
                    }
                    .padding(8)
                }

                GroupBox("识别") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("灵敏度")
                            Slider(value: binding(\.sensitivity), in: 0...1, step: 0.05)
                            Text(String(format: "%.2f", settings.document.sensitivity))
                                .frame(width: 36, alignment: .trailing)
                        }
                        Text("灵敏度越高，较短的滑动也更容易被识别。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(8)
                }

                GroupBox("动作投递目标") {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("快捷键发送给", selection: binding(\.eventTargetMode)) {
                            ForEach(ActionTargetMode.allCases, id: \.self) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        Text(settings.document.eventTargetMode.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(8)
                }

                GroupBox("启动") {
                    Toggle("登录时自动启动", isOn: launchAtLoginBinding)
                        .padding(8)
                }

                Spacer(minLength: 0)
            }
            .padding(20)
        }
    }

    private func binding<T>(_ keyPath: WritableKeyPath<SettingsDocument, T>) -> Binding<T> {
        Binding(
            get: { settings.document[keyPath: keyPath] },
            set: { settings.document[keyPath: keyPath] = $0 }
        )
    }

    private var colorBinding: Binding<Color> {
        Binding(
            get: { Color(hex: settings.document.trailColorHex) },
            set: { color in
                settings.document.trailColorHex = Self.hexString(of: color)
            }
        )
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { settings.document.startAtLogin },
            set: { newValue in
                settings.document.startAtLogin = newValue
                do {
                    if newValue {
                        try SMAppService.mainApp.register()
                    } else {
                        try SMAppService.mainApp.unregister()
                    }
                } catch {
                    settings.document.startAtLogin = !newValue
                }
            }
        )
    }

    private static func hexString(of color: Color) -> String {
        guard let components = NSColor(color).cgColor.components, components.count >= 3 else {
            return "#FF3B30"
        }
        let r = Int(round(components[0] * 255))
        let g = Int(round(components[1] * 255))
        let b = Int(round(components[2] * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
