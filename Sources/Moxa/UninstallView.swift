import SwiftUI
import AppKit

struct AppItem: Identifiable, Hashable {
    let id: URL
    let name: String
    let bundleID: String?
    var isApple: Bool { bundleID?.hasPrefix("com.apple.") ?? false }
}

struct Leftover: Identifiable {
    let url: URL
    let size: Int64
    var include = true
    var id: URL { url }
}

enum LeftoverFinder {
    static let folders = [
        "Application Support", "Caches", "Preferences", "Containers", "Group Containers",
        "Logs", "Saved Application State", "HTTPStorages", "WebKit", "LaunchAgents",
        "Application Scripts", "Cookies",
    ]

    /// Files in ~/Library whose names match the app's name or bundle identifier.
    /// `otherIDs` are the other installed apps' IDs. A file that names a longer ID built on
    /// this app's (Chrome Canary's, when removing Chrome) belongs to that app, not this one.
    static func find(for app: AppItem, otherIDs: [String] = []) -> [Leftover] {
        let library = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library")
        let name = app.name.lowercased()
        let bundle = app.bundleID?.lowercased()
        var results: [Leftover] = []

        for folder in folders {
            let dir = library.appendingPathComponent(folder)
            guard let items = try? FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: nil) else { continue }
            for item in items {
                let n = item.lastPathComponent.lowercased()
                let nameMatch = name.count >= 3 && (n == name || n.hasPrefix(name + "."))
                let siblings = bundle.map { b in otherIDs.filter { $0 != b && $0.hasPrefix(b) } } ?? []
                let bundleMatch = (bundle.map { n.contains($0) } ?? false) && !siblings.contains { n.contains($0) }
                if nameMatch || bundleMatch {
                    results.append(Leftover(url: item, size: FileSizer.size(of: item)))
                }
            }
        }
        return results.sorted { $0.size > $1.size }
    }
}

@MainActor
final class UninstallModel: ObservableObject {
    @Published var apps: [AppItem] = []
    @Published var selected: AppItem?
    @Published var leftovers: [Leftover] = []
    @Published var appSize: Int64 = 0
    @Published var scanning = false
    @Published var message: String?

    var selectedTotal: Int64 { leftovers.filter(\.include).map(\.size).reduce(0, +) }

    func loadApps() {
        let dirs = [
            URL(fileURLWithPath: "/Applications"),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
        ]
        var items: [AppItem] = []
        for dir in dirs {
            let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            for url in urls where url.pathExtension == "app" {
                items.append(AppItem(id: url,
                                     name: url.deletingPathExtension().lastPathComponent,
                                     bundleID: Bundle(url: url)?.bundleIdentifier))
            }
        }
        apps = items.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func select(_ app: AppItem) {
        selected = app
        leftovers = []
        appSize = 0
        scanning = true
        message = nil
        let otherIDs = apps.compactMap { $0.bundleID?.lowercased() }
        Task.detached(priority: .userInitiated) {
            let size = FileSizer.size(of: app.id)
            let found = LeftoverFinder.find(for: app, otherIDs: otherIDs)
            await MainActor.run {
                guard self.selected == app else { return }
                self.appSize = size
                self.leftovers = found
                self.scanning = false
            }
        }
    }

    func moveToTrash() {
        guard let app = selected else { return }
        let targets = [app.id] + leftovers.filter(\.include).map(\.url)
        var failed: [String] = []
        for url in targets {
            do { try FileManager.default.trashItem(at: url, resultingItemURL: nil) }
            catch { failed.append(url.lastPathComponent) }
        }
        let moved = targets.count - failed.count
        message = failed.isEmpty
            ? "Moved \(app.name) and \(moved - 1) related items to the Trash."
            : "Moved \(moved) items to the Trash. Couldn’t move: \(failed.joined(separator: ", ")). Try quitting the app first."
        selected = nil
        leftovers = []
        loadApps()
    }
}

struct UninstallView: View {
    @StateObject private var model = UninstallModel()
    @Local private var query = ""
    @Local private var confirming = false

    private var filtered: [AppItem] {
        query.isEmpty ? model.apps : model.apps.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    private var selection: Binding<URL?> {
        Binding(get: { model.selected?.id },
                set: { id in
                    if let app = model.apps.first(where: { $0.id == id }) { model.select(app) }
                })
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search apps", text: $query).textFieldStyle(.plain)
                }
                .moxaCard(padding: 8)
                List(filtered, selection: selection) { app in
                    HStack(spacing: 8) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.id.path))
                            .resizable().frame(width: 20, height: 20)
                        Text(app.name).lineLimit(1)
                    }
                    .tag(app.id)
                    .listRowBackground(model.selected?.id == app.id
                                       ? RoundedRectangle(cornerRadius: 6).fill(Color.crimson) : nil)
                }
                .scrollContentBackground(.hidden)
                .moxaCard(padding: 4)
            }
            .frame(width: 260)
            .padding(16)

            Rectangle().fill(Color.moxaOutline).frame(width: 1)

            detail
                .id(model.selected?.id)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 16)), removal: .opacity))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(24)
                .animation(Motion.spring, value: model.selected?.id)
                .animation(Motion.spring, value: model.scanning)
        }
        .onAppear { if model.apps.isEmpty { model.loadApps() } }
    }

    @ViewBuilder private var detail: some View {
        if let app = model.selected {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.id.path))
                        .resizable().frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.name).font(.title2.bold())
                        Text(app.bundleID ?? "No bundle identifier").font(.caption).foregroundStyle(.secondary)
                    }
                }

                if model.scanning {
                    ProgressView("Looking for related files…")
                } else {
                    Text("App \(formatBytes(model.appSize)), related files \(formatBytes(model.selectedTotal))")
                        .foregroundStyle(.secondary)

                    if model.leftovers.isEmpty {
                        Text("No related files found in your Library folder.").foregroundStyle(.secondary)
                    } else {
                        List {
                            ForEach($model.leftovers) { $item in
                                Toggle(isOn: $item.include) {
                                    HStack {
                                        Text(tildePath(item.url)).lineLimit(1).truncationMode(.middle)
                                        Spacer()
                                        Text(formatBytes(item.size)).monospacedDigit().foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 160)
                        .moxaCard(padding: 4)
                    }

                    if app.isApple {
                        Label("Apple’s built-in apps can’t be removed here.", systemImage: "lock")
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        Button("Move to Trash", role: .destructive) { confirming = true }
                            .buttonStyle(.borderedProminent)
                            .disabled(app.isApple)
                    }
                }
            }
            .confirmationDialog("Move \(app.name) and the selected files to the Trash?",
                                isPresented: $confirming) {
                Button("Move to Trash", role: .destructive) { model.moveToTrash() }
            } message: {
                Text("You can restore them from the Trash until you empty it.")
            }
        } else {
            VStack(spacing: 12) {
                Image(systemName: model.message == nil ? "trash" : "checkmark.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(Color.crimson)
                Text(model.message == nil ? "Uninstall apps completely" : "Moved to the Trash")
                    .font(.title3.bold())
                Text(model.message ?? "Choose an app on the left to see the support files, caches and settings it leaves behind, then remove it all in one go.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 400)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .moxaCard(padding: 24)
        }
    }
}
