import SwiftUI
import AppKit

struct AppPickerView: View {
    let onSelect: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private let applications: [(name: String, bundleID: String)] = AppPickerView.loadApplications()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("选择应用").font(.headline)
            TextField("搜索应用名称或 Bundle ID", text: $query)
                .textFieldStyle(.roundedBorder)

            List(filtered, id: \.bundleID) { app in
                Button {
                    onSelect(app.bundleID)
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                .resizable()
                                .frame(width: 32, height: 32)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.name)
                            Text(app.bundleID)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
            }
            .listStyle(.plain)

            HStack {
                Spacer()
                Button("取消") { dismiss() }
            }
        }
        .padding(20)
        .frame(width: 540, height: 500)
    }

    private var filtered: [(name: String, bundleID: String)] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return applications }
        return applications.filter {
            $0.name.lowercased().contains(q) || $0.bundleID.lowercased().contains(q)
        }
    }

    private static func loadApplications() -> [(name: String, bundleID: String)] {
        var urls: [URL] = []
        let directories = [
            "/Applications",
            NSHomeDirectory() + "/Applications",
            "/System/Applications"
        ]
        for directory in directories {
            let url = URL(fileURLWithPath: directory, isDirectory: true)
            if let contents = try? FileManager.default.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) {
                urls.append(contentsOf: contents.filter { $0.pathExtension == "app" })
            }
        }

        return urls.compactMap { url -> (String, String)? in
            guard let bundle = Bundle(url: url), let bundleID = bundle.bundleIdentifier else { return nil }
            let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                ?? url.deletingPathExtension().lastPathComponent
            return (name, bundleID)
        }
        .reduce(into: [String: (String, String)]()) { result, item in
            if result[item.1] == nil { result[item.1] = item }
        }
        .values
        .sorted { $0.0.localizedCaseInsensitiveCompare($1.0) == .orderedAscending }
        .map { ($0.0, $0.1) }
    }
}
