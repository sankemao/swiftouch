import SwiftUI
import AppKit

struct ShortcutRecorderView: View {
    let onCommit: (GestureAction) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var mode = 0
    @State private var keyCode: UInt16?
    @State private var modifiers: UInt64 = 0
    @State private var bundleID = ""
    @State private var urlString = ""
    @State private var command = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("设置动作").font(.headline)

            Picker("类型", selection: $mode) {
                Text("快捷键").tag(0)
                Text("打开应用").tag(1)
                Text("打开链接").tag(2)
                Text("运行命令").tag(3)
            }
            .pickerStyle(.segmented)

            switch mode {
            case 0:
                VStack(alignment: .leading, spacing: 8) {
                    Text("点击下框后按下组合键")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    KeyCaptureView { code, flags in
                        keyCode = code
                        modifiers = flags
                    }
                    .frame(height: 64)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                    Text(keyCode == nil ? "尚未录制" : GestureAction.keyShortcut(keyCode: keyCode!, modifiers: modifiers).displayName)
                        .font(.title3)
                }
            case 1:
                TextField("Bundle ID，例如 com.apple.Safari", text: $bundleID)
                    .textFieldStyle(.roundedBorder)
            case 2:
                TextField("https://example.com", text: $urlString)
                    .textFieldStyle(.roundedBorder)
            default:
                TextField("要执行的 shell 命令", text: $command)
                    .textFieldStyle(.roundedBorder)
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("确定") {
                    onCommit(makeAction())
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!isValid)
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private var isValid: Bool {
        switch mode {
        case 0: return keyCode != nil
        case 1: return !bundleID.trimmingCharacters(in: .whitespaces).isEmpty
        case 2: return urlString.hasPrefix("http://") || urlString.hasPrefix("https://")
        default: return !command.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    private func makeAction() -> GestureAction {
        switch mode {
        case 0:
            return .keyShortcut(keyCode: keyCode ?? 0, modifiers: modifiers)
        case 1:
            return .openApplication(bundleID: bundleID.trimmingCharacters(in: .whitespaces))
        case 2:
            return .openURL(urlString.trimmingCharacters(in: .whitespaces))
        default:
            return .runCommand(command.trimmingCharacters(in: .whitespaces))
        }
    }
}

private struct KeyCaptureView: NSViewRepresentable {
    let onCapture: (UInt16, UInt64) -> Void

    func makeNSView(context: Context) -> KeyCaptureNSView {
        let view = KeyCaptureNSView()
        view.onCapture = onCapture
        DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
        return view
    }

    func updateNSView(_ view: KeyCaptureNSView, context: Context) {
        view.onCapture = onCapture
    }
}

private final class KeyCaptureNSView: NSView {
    var onCapture: ((UInt16, UInt64) -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        // 只保留与设备无关的修饰键位，它与 CGEventFlags 的布局一致。
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        onCapture?(event.keyCode, UInt64(flags.rawValue))
    }
}
