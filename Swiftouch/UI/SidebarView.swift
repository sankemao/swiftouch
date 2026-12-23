import SwiftUI
import AppKit

enum SidebarItem: Hashable, Identifiable {
    case general
    case global
    case mouseGestures
    case application(String)

    var id: String {
        switch self {
        case .general: return "general"
        case .global: return "global"
        case .mouseGestures: return "mouseGestures"
        case .application(let bundleID): return "app:\(bundleID)"
        }
    }

    var title: String {
        switch self {
        case .general: return "通用"
        case .global: return "全局手势"
        case .mouseGestures: return "鼠标手势"
        case .application(let bundleID): return AppDisplayName.name(for: bundleID)
        }
    }
}

enum AppDisplayName {
    static func name(for bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
              let bundle = Bundle(url: url) else {
            return bundleID
        }
        return bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? url.deletingPathExtension().lastPathComponent
    }
}

struct SidebarView: View {
    @Binding var selection: SidebarItem?
    let applications: [String]
    @Binding var showAppPicker: Bool

    var body: some View {
        List(selection: $selection) {
            Section("设置") {
                Label("通用", systemImage: "gearshape")
                    .tag(SidebarItem.general)
                Label("触控板手势", systemImage: "hand.draw")
                    .tag(SidebarItem.global)
                Label("鼠标手势", systemImage: "mouse")
                    .tag(SidebarItem.mouseGestures)
            }

            Section("应用") {
                ForEach(applications, id: \.self) { bundleID in
                    Label(AppDisplayName.name(for: bundleID), systemImage: "app")
                        .tag(SidebarItem.application(bundleID))
                }
                Button {
                    showAppPicker = true
                } label: {
                    Label("添加应用…", systemImage: "plus")
                }
                .buttonStyle(.borderless)
            }
        }
        .listStyle(.sidebar)
        .frame(minWidth: 230)
    }
}
