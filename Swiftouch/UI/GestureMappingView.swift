import SwiftUI

struct GestureMappingView: View {
    let bundleID: String?
    var gestures: [Gesture] = Gesture.all
    var customTitle: String?
    var customSubtitle: String?

    @ObservedObject private var settings = AppSettings.shared
    @State private var recording: Gesture?
    @State private var showRemoveConfirm = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.title2)
                        .fontWeight(.semibold)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if bundleID != nil {
                    Button("移除应用") { showRemoveConfirm = true }
                }
            }

            Divider()

            List {
                ForEach(gestures) { gesture in
                    row(for: gesture)
                }
            }
            .listStyle(.inset)
        }
        .padding(20)
        .sheet(item: $recording) { gesture in
            ShortcutRecorderView { action in
                settings.setAction(action, for: gesture, bundleID: bundleID)
                recording = nil
            }
        }
        .alert("移除应用配置？", isPresented: $showRemoveConfirm) {
            Button("取消", role: .cancel) {}
            Button("移除", role: .destructive) {
                if let bundleID { settings.unregisterApplication(bundleID) }
            }
        }
    }

    private var title: String {
        customTitle ?? (bundleID == nil ? "全局手势" : AppDisplayName.name(for: bundleID!))
    }

    private var subtitle: String {
        customSubtitle ?? (bundleID == nil
            ? "未单独设置的动作会回退到这里的配置。"
            : "仅当 \(bundleID ?? "") 处于前台时生效，优先级高于全局手势。")
    }

    private func row(for gesture: Gesture) -> some View {
        let action = settings.action(for: gesture, bundleID: bundleID)
        return HStack(spacing: 12) {
            Text(gesture.displayName)
                .frame(width: 230, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 8)
            Text(action.displayName)
                .foregroundStyle(action.isConfigured ? .primary : .secondary)
                .lineLimit(1)
            Button("录制…") { recording = gesture }
            if action.isConfigured {
                Button {
                    settings.setAction(.none, for: gesture, bundleID: bundleID)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("清除动作")
            }
        }
        .padding(.vertical, 4)
    }
}
