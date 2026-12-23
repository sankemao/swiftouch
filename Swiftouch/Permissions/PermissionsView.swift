import SwiftUI

public struct PermissionsView: View {
    @ObservedObject private var permissions = PermissionManager.shared
    @ObservedObject private var engine = GestureEngine.shared

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PermissionRow(
                title: "辅助功能",
                detail: "用于监听鼠标/触控板手势、读取窗口信息并注入快捷键事件。",
                granted: permissions.accessibilityGranted,
                openSettings: { permissions.openAccessibilitySettings() },
                request: { permissions.requestAccessibility() }
            )

            if !engine.eventTapActive {
                HStack {
                    Text("事件监听未就绪，鼠标手势不会生效。")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Spacer()
                    Button("重试") { engine.retryEventTap() }
                        .buttonStyle(.borderless)
                        .controlSize(.small)
                }
            }
        }
        .onAppear { permissions.refresh() }
    }
}

private struct PermissionRow: View {
    let title: String
    let detail: String
    let granted: Bool
    let openSettings: () -> Void
    let request: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(granted ? .green : .orange)
                .font(.title3)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(title).fontWeight(.semibold)
                    Spacer()
                    if granted {
                        Text("已授权").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text(detail).font(.caption).foregroundStyle(.secondary)
                if !granted {
                    HStack {
                        Button("请求授权", action: request)
                        Button("打开系统设置", action: openSettings)
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary))
    }
}
