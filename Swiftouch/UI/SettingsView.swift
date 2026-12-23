import SwiftUI

public struct SettingsView: View {
    @ObservedObject private var settings = AppSettings.shared
    @State private var selection: SidebarItem? = .general
    @State private var showAppPicker = false

    public init() {}

    public var body: some View {
        NavigationSplitView {
            SidebarView(
                selection: $selection,
                applications: settings.registeredApplications,
                showAppPicker: $showAppPicker
            )
        } detail: {
            Group {
                switch selection {
                case .general, nil:
                    GeneralSettingsView()
                case .global:
                    GestureMappingView(
                        bundleID: nil,
                        gestures: Gesture.trackpadGestures,
                        customTitle: "触控板手势",
                        customSubtitle: "多指滑动、点按与捏合。触摸板画字母不在支持范围内。"
                    )
                case .mouseGestures:
                    MouseGestureSettingsView()
                case .application(let bundleID):
                    GestureMappingView(bundleID: bundleID)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 880, minHeight: 580)
        .sheet(isPresented: $showAppPicker) {
            AppPickerView { bundleID in
                settings.registerApplication(bundleID)
                selection = .application(bundleID)
            }
        }
    }
}
