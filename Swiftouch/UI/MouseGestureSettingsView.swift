import SwiftUI

struct MouseGestureSettingsView: View {
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("鼠标手势")
                    .font(.title2)
                    .fontWeight(.semibold)
                Text("按住设定按键并移动一小段距离后开始识别，松开时触发对应动作。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            GroupBox("触发方式") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("启用鼠标手势", isOn: enabledBinding)
                    HStack {
                        Text("触发按键")
                        Picker("", selection: buttonBinding) {
                            ForEach(MouseGestureButton.allCases, id: \.self) { button in
                                Text(button.displayName).tag(button)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 160)
                    }
                    Text("移动超过触发距离后进入手势识别并屏蔽系统右键抬起事件；未达到距离则保留普通右键菜单。单方向支持 8 个方向（含斜向），有拐点的组合手势只识别水平与垂直方向，最多 3 段，如 ↓→、↑→↓。需要“辅助功能”权限。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(8)
            }

            GestureMappingView(
                bundleID: nil,
                gestures: Gesture.mouseGestures,
                customTitle: "鼠标轨迹",
                customSubtitle: "全局生效；在左侧具体应用中可以设置更高优先级的动作。"
            )
        }
        .padding(20)
    }

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { settings.document.mouseGestureEnabled },
            set: { settings.document.mouseGestureEnabled = $0 }
        )
    }

    private var buttonBinding: Binding<MouseGestureButton> {
        Binding(
            get: { settings.document.mouseGestureButton },
            set: { settings.document.mouseGestureButton = $0 }
        )
    }
}
