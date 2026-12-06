import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Runs a command and returns what it printed (stdout and stderr).
private func capture(_ path: String, _ args: [String]) -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = pipe
    do { try p.run() } catch { return "" }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return String(data: data, encoding: .utf8) ?? ""
}

private func bytes(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }

// MARK: - Startup items

struct StartupItem: Identifiable {
    enum Kind { case login, agent, system }
    let id: String
    let name: String
    let detail: String
    let kind: Kind
    let label: String
    let plist: String?
    let appPath: String?
    var enabled: Bool
}

/// Finds login items (via System Events) and background launch agents and daemons, and
/// whether each is switched off.
enum StartupScanner {
    static func scan(showApple: Bool) -> [StartupItem] {
        var items: [StartupItem] = []

        // Login items: apps that open when you log in.
        let names = capture("/usr/bin/osascript",
                            ["-e", "tell application \"System Events\" to get the name of every login item"])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !names.isEmpty, !names.contains("execution error") {
            for name in names.components(separatedBy: ", ") where !name.isEmpty {
                items.append(StartupItem(id: "login:" + name, name: name, detail: "Opens when you log in",
                                         kind: .login, label: name, plist: nil, appPath: nil, enabled: true))
            }
        }

        // Background agents and daemons.
        let uid = getuid()
        let userOff = disabled("gui/\(uid)")
        let systemOff = disabled("system")
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let folders: [(String, StartupItem.Kind)] = [
            (home + "/Library/LaunchAgents", .agent),
            ("/Library/LaunchAgents", .agent),
            ("/Library/LaunchDaemons", .system),
        ]
        for (folder, kind) in folders {
            let files = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
            for file in files where file.hasSuffix(".plist") {
                let path = folder + "/" + file
                guard let dict = NSDictionary(contentsOfFile: path) as? [String: Any] else { continue }
                let label = dict["Label"] as? String ?? String(file.dropLast(6))
                if !showApple && label.hasPrefix("com.apple.") { continue }
                let program = (dict["Program"] as? String) ?? (dict["ProgramArguments"] as? [String])?.first ?? ""
                let app = appBundle(in: program)
                let name = app.map { ($0 as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: "") }
                    ?? (program.isEmpty ? label : (program as NSString).lastPathComponent)
                let off = kind == .system ? systemOff.contains(label) : userOff.contains(label)
                items.append(StartupItem(id: path, name: name, detail: label, kind: kind, label: label,
                                         plist: path, appPath: app, enabled: !off))
            }
        }
        return items
    }

    /// Labels switched off in a launchd domain.
    static func disabled(_ domain: String) -> Set<String> {
        var labels = Set<String>()
        for line in capture("/bin/launchctl", ["print-disabled", domain]).components(separatedBy: "\n") {
            guard line.contains("=> disabled") || line.contains("=> true") else { continue }
            let parts = line.components(separatedBy: "\"")
            if parts.count >= 2 { labels.insert(parts[1]) }
        }
        return labels
    }

    /// "/Applications/Foo.app/Contents/MacOS/foo" → "/Applications/Foo.app"
    private static func appBundle(in path: String) -> String? {
        guard let range = path.range(of: ".app") else { return nil }
        return String(path[path.startIndex..<range.upperBound])
    }
}

@MainActor final class StartupModel: ObservableObject {
    @Published var items: [StartupItem] = []
    /// A system service waiting for "are you sure?" before it's switched off.
    @Published var pending: StartupItem?
    /// The label of an item that didn't change when asked to.
    @Published var failed: String?
    @Published var loading = false
    @Published var note: String?

    func load() {
        loading = true
        let showApple = Custom.startupShowApple
        Task.detached {
            let found = StartupScanner.scan(showApple: showApple)
            await MainActor.run {
                self.items = found
                self.loading = false
            }
        }
    }

    func setEnabled(_ item: StartupItem, _ on: Bool) {
        guard let plist = item.plist else { return }
        let uid = getuid()
        Task.detached {
            if item.kind == .system {
                // System daemons need your password.
                // The name and path are quoted for the shell, then for AppleScript, so an
                // unusual name can never change what the admin command does.
                func sh(_ t: String) -> String { "'" + t.replacingOccurrences(of: "'", with: "'\\''") + "'" }
                func osa(_ t: String) -> String {
                    t.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
                }
                let target = sh("system/" + item.label)
                let action = on
                    ? "launchctl enable \(target); launchctl bootstrap system \(sh(plist))"
                    : "launchctl disable \(target); launchctl bootout system \(sh(plist))"
                _ = capture("/usr/bin/osascript",
                            ["-e", "do shell script \"\(osa(action))\" with administrator privileges"])
            } else {
                if on {
                    _ = capture("/bin/launchctl", ["enable", "gui/\(uid)/\(item.label)"])
                    _ = capture("/bin/launchctl", ["bootstrap", "gui/\(uid)", plist])
                } else {
                    _ = capture("/bin/launchctl", ["disable", "gui/\(uid)/\(item.label)"])
                    _ = capture("/bin/launchctl", ["bootout", "gui/\(uid)", plist])
                }
            }
            // Check it actually changed (a cancelled password or a protected item won't).
            let now = StartupScanner.scan(showApple: true).first { $0.label == item.label && $0.kind == item.kind }
            let didFail = now.map { $0.enabled != on } ?? false
            await MainActor.run {
                self.failed = didFail ? item.label : nil
                self.load()
            }
        }
    }

    func removeLoginItem(_ item: StartupItem) {
        Task.detached {
            let name = item.name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            _ = capture("/usr/bin/osascript",
                        ["-e", "tell application \"System Events\" to delete login item \"\(name)\""])
            await MainActor.run { self.load() }
        }
    }
}

struct StartupView: View {
    @StateObject private var model = StartupModel()

    private func section(_ title: String, _ footer: String, _ kind: StartupItem.Kind) -> some View {
        let rows = model.items.filter { $0.kind == kind }
        return VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            Text(footer).font(.caption).foregroundStyle(.secondary)
            if rows.isEmpty {
                Text("None").foregroundStyle(.secondary).padding(.vertical, 4)
            }
            ForEach(rows) { item in
                HStack(spacing: 10) {
                    Image(nsImage: item.appPath.map { NSWorkspace.shared.icon(forFile: $0) }
                          ?? NSWorkspace.shared.icon(for: .unixExecutable))
                        .resizable().frame(width: 24, height: 24)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.name).font(.callout.weight(.medium))
                        Text(item.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    if item.kind == .login {
                        Button("Remove") { model.removeLoginItem(item) }
                            .buttonStyle(MoxaButtonStyle())
                    } else {
                        if item.kind == .system {
                            Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary)
                                .help("Changing this asks for your password")
                        }
                        Toggle("", isOn: Binding(get: { item.enabled }, set: { on in
                            // Switching off a system service gets a warning first.
                            if !on && item.kind == .system { model.pending = item } else { model.setEnabled(item, on) }
                        }))
                            .confirmationDialog(
                                item.label.hasPrefix("com.apple.") ? "Switch off a macOS system service?" : "Switch off this system service?",
                                isPresented: Binding(get: { model.pending?.label == item.label },
                                                     set: { if !$0 { model.pending = nil } }),
                                titleVisibility: .visible) {
                                Button("Switch Off", role: .destructive) {
                                    model.pending = nil
                                    model.setEnabled(item, false)
                                }
                                Button("Cancel", role: .cancel) { model.pending = nil }
                            } message: {
                                Text(item.label.hasPrefix("com.apple.")
                                     ? "\(item.name) is part of macOS. Switching it off can break features or stop your Mac working properly. You can switch it back on here."
                                     : "\(item.name) runs for everyone who uses this Mac. Switching it off may stop the app it belongs to from working. You can switch it back on here.")
                            }
                            .alert("Couldn't change \(item.name)",
                                   isPresented: Binding(get: { model.failed == item.label }, set: { if !$0 { model.failed = nil } })) {
                                Button("OK") {}
                            } message: {
                                Text("The password prompt may have been cancelled, or macOS protects this item.")
                            }
                            .toggleStyle(.switch).labelsHidden()
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .moxaCard()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    Header(title: "Startup", subtitle: "What starts when you log in and runs in the background.")
                    Spacer()
                    if model.loading { ProgressView().controlSize(.small) }
                    Button("Refresh") { model.load() }
                }
                section("Login items", "Apps that open when you log in.", .login)
                if Detail.full(.startup) {
                section("Background items", "Helpers and updaters that run in the background. Switching one off stops it starting.", .agent)
                section("System items", "Run for every user. Changing these asks for your password.", .system)
                }
            }
            .padding(24)
        }
        .onAppear { model.load() }
    }
}

// MARK: - Large & old files

struct FoundFile: Identifiable {
    var id: URL { url }
    let url: URL
    let size: Int64
    let lastUsed: Date?
}

/// Lets a running scan be stopped from the main thread.
final class ScanFlag: @unchecked Sendable {
    var cancelled = false
}

enum FileScanner {
    /// Walks the home folder and keeps files that are large, or old and not tiny.
    static func scan(minSize: Int64, oldDays: Int, includeLibrary: Bool, excluded: [String],
                     flag: ScanFlag, progress: @escaping (Int) -> Void) -> [FoundFile] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey,
                                      .contentAccessDateKey, .contentModificationDateKey]
        guard let walker = FileManager.default.enumerator(at: home, includingPropertiesForKeys: keys,
                                                          options: [.skipsHiddenFiles, .skipsPackageDescendants])
        else { return [] }
        let library = home.path + "/Library"
        let oldCutoff = Date().addingTimeInterval(-Double(oldDays) * 86_400)
        var found: [FoundFile] = []
        var count = 0
        while let url = walker.nextObject() as? URL {
            if flag.cancelled { break }
            let path = url.path
            if (!includeLibrary && path.hasPrefix(library)) || excluded.contains(where: { path.hasPrefix($0) }) {
                walker.skipDescendants()
                continue
            }
            guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { continue }
            count += 1
            if count % 2_000 == 0 { progress(count) }
            let size = Int64(v.totalFileAllocatedSize ?? v.fileSize ?? 0)
            let used = v.contentAccessDate ?? v.contentModificationDate
            let old = used.map { $0 < oldCutoff } ?? false
            if size >= minSize || (old && size >= 10_000_000) {
                found.append(FoundFile(url: url, size: size, lastUsed: used))
            }
        }
        progress(count)
        return found.sorted { $0.size > $1.size }
    }
}

@MainActor final class FileFinderModel: ObservableObject {
    @Published var files: [FoundFile] = []
    @Published var selected: Set<URL> = []
    @Published var scanning = false
    @Published var scanned = 0
    @Published var hasScanned = false
    private var flag = ScanFlag()

    func scan() {
        flag.cancelled = true
        let flag = ScanFlag()
        self.flag = flag
        scanning = true
        files = []
        selected = []
        scanned = 0
        let minSize = Custom.largeMinBytes, oldDays = Custom.oldAfterDays
        let library = Custom.scanLibrary, excluded = Custom.list("excludedFolders").filter { !$0.isEmpty }
        Task.detached(priority: .utility) {
            let result = FileScanner.scan(minSize: minSize, oldDays: oldDays, includeLibrary: library,
                                          excluded: excluded, flag: flag) { n in
                Task { @MainActor in self.scanned = n }
            }
            await MainActor.run {
                guard !flag.cancelled else { return }
                self.files = result
                self.scanning = false
                self.hasScanned = true
            }
        }
    }

    func stop() {
        flag.cancelled = true
        scanning = false
    }

    func trashSelected() {
        for url in selected { try? FileManager.default.trashItem(at: url, resultingItemURL: nil) }
        files.removeAll { selected.contains($0.url) }
        selected = []
    }
}

struct FileFinderView: View {
    @StateObject private var model = FileFinderModel()
    @AppStorage("fileFinderMode") private var mode = "large"
    @Local private var confirming = false

    private var shown: [FoundFile] {
        let cutoff = Date().addingTimeInterval(-Double(Custom.oldAfterDays) * 86_400)
        return mode == "old"
            ? model.files.filter { ($0.lastUsed ?? .distantFuture) < cutoff }
            : model.files.filter { $0.size >= Custom.largeMinBytes }
    }

    private var selectedSize: Int64 {
        model.files.filter { model.selected.contains($0.url) }.reduce(0) { $0 + $1.size }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                Header(title: "Large & Old Files", subtitle: "Big files, and files you haven't opened in a long time.")
                Spacer()
                if model.scanning {
                    Text("\(model.scanned) files checked").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    ProgressView().controlSize(.small)
                    Button("Stop") { model.stop() }
                } else {
                    Button(model.hasScanned ? "Scan Again" : "Scan") { model.scan() }
                        .buttonStyle(MoxaButtonStyle(prominent: true))
                }
            }
            HStack {
                Picker("", selection: $mode) {
                    Text("Large files").tag("large")
                    Text("Old files").tag("old")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 240)
                Spacer()
                if !model.selected.isEmpty {
                    Button("Move \(model.selected.count) to Trash (\(bytes(selectedSize)))") { confirming = true }
                        .buttonStyle(MoxaButtonStyle(prominent: true))
                }
            }
            if !model.hasScanned && !model.scanning {
                Text("Scan your home folder to find files taking up space. Nothing is deleted without asking.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(shown) { f in
                    HStack(spacing: 10) {
                        Toggle("", isOn: Binding(
                            get: { model.selected.contains(f.url) },
                            set: { on in if on { model.selected.insert(f.url) } else { model.selected.remove(f.url) } }))
                            .toggleStyle(.checkbox).labelsHidden()
                        Image(nsImage: NSWorkspace.shared.icon(forFile: f.url.path))
                            .resizable().frame(width: 22, height: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(f.url.lastPathComponent).lineLimit(1)
                            Text(f.url.deletingLastPathComponent().path.replacingOccurrences(
                                of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~"))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                        Text(f.lastUsed.map { "Opened " + $0.formatted(.relative(presentation: .named)) } ?? "")
                            .font(.caption).foregroundStyle(.secondary)
                        Text(bytes(f.size)).monospacedDigit().frame(width: 80, alignment: .trailing)
                        Button { NSWorkspace.shared.activateFileViewerSelecting([f.url]) } label: {
                            Image(systemName: "magnifyingglass")
                        }
                        .buttonStyle(.borderless)
                        .help("Show in Finder")
                    }
                }
                .scrollContentBackground(.hidden)
                .moxaCard(padding: 4)
            }
        }
        .padding(24)
        .alert("Move \(model.selected.count) files to the Trash?", isPresented: $confirming) {
            Button("Move to Trash", role: .destructive) { model.trashSelected() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("They'll free \(bytes(selectedSize)) once you empty the Trash.")
        }
    }
}

// MARK: - Scheduled clean

struct CleanRun: Codable, Identifiable {
    var id: Double { date }
    let date: Double
    let summary: String
}

/// Runs Moxa's cleanup (Mole) on a schedule. Checks every 10 minutes whether a run is due;
/// a Mac that was asleep at the scheduled time catches up the next time it's awake.
@MainActor final class CleanScheduler: ObservableObject {
    static let shared = CleanScheduler()
    @Published var running = false
    @Published private(set) var log: [CleanRun] = []
    private var timer: Timer?

    init() {
        if let data = UserDefaults.standard.data(forKey: "scheduledCleanLog"),
           let saved = try? JSONDecoder().decode([CleanRun].self, from: data) {
            log = saved
        }
    }

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { _ in
            Task { @MainActor in CleanScheduler.shared.checkDue() }
        }
        checkDue()
    }

    var lastRun: Date? {
        let t = UserDefaults.standard.double(forKey: "schedLastRun")
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    /// The next scheduled time after the last run (or after now, the first time).
    var nextRun: Date? {
        guard Custom.schedCleanOn else { return nil }
        var comps = DateComponents()
        comps.hour = Custom.schedHour
        comps.minute = 0
        switch Custom.schedFrequency {
        case "weekly": comps.weekday = Custom.schedWeekday
        case "monthly": comps.day = 1
        default: break
        }
        return Calendar.current.nextDate(after: lastRun ?? Date(), matching: comps, matchingPolicy: .nextTime)
    }

    func checkDue() {
        guard Custom.schedCleanOn, !running else { return }
        if lastRun == nil {
            // First check after turning it on: start counting from now.
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "schedLastRun")
            return
        }
        if Custom.schedOnlyPlugged, StatusModel.current?.battery?.pluggedIn == false { return }
        if let next = nextRun, Date() >= next { runNow() }
    }

    func runNow() {
        guard !running else { return }
        running = true
        let mole = MoCLI.path, path = MoCLI.searchPATH
        Task.detached {
            let summary = CleanScheduler.runMole(mole, path: path)
            await MainActor.run {
                let run = CleanRun(date: Date().timeIntervalSince1970, summary: summary)
                self.log.insert(run, at: 0)
                if self.log.count > 20 { self.log.removeLast(self.log.count - 20) }
                if let data = try? JSONEncoder().encode(self.log) {
                    UserDefaults.standard.set(data, forKey: "scheduledCleanLog")
                }
                UserDefaults.standard.set(run.date, forKey: "schedLastRun")
                self.running = false
            }
        }
    }

    /// Runs `mo clean`, answering yes to its questions, and keeps the last lines it
    /// printed as the summary. Files that need your password are skipped.
    nonisolated static func runMole(_ mole: String?, path: String) -> String {
        guard let mole else { return "Couldn't find the cleanup tool." }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: mole)
        p.arguments = ["clean"]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = path
        p.environment = env
        let input = Pipe(), output = Pipe()
        p.standardInput = input
        p.standardOutput = output
        p.standardError = output
        do { try p.run() } catch { return "Couldn't start the cleanup." }
        // By default nothing is answered for you: a question from the cleanup tool gets no
        // reply, so that step is skipped. Only with "Answer yes to its questions" switched on
        // does Moxa agree on your behalf.
        let autoYes = UserDefaults.standard.bool(forKey: "schedAutoYes")
        if autoYes, let yes = String(repeating: "y\n", count: 30).data(using: .utf8) {
            input.fileHandleForWriting.write(yes)
        }
        try? input.fileHandleForWriting.close()
        // Stop it if it takes longer than 15 minutes.
        let deadline = DispatchTime.now() + 900
        DispatchQueue.global().asyncAfter(deadline: deadline) { if p.isRunning { p.terminate() } }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let text = CommandRunner.stripANSI(String(data: data, encoding: .utf8) ?? "")
        let lines = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        // Say how many questions it asked, so the log shows what was (or wasn't) agreed to.
        let asked = lines.filter { l in
            let low = l.lowercased()
            return low.contains("[y/n]") || low.contains("(y/n)") || low.contains("y/n)") || l.hasSuffix("?")
        }.count
        let note = asked == 0 ? "" : (autoYes ? " · answered yes to \(asked) question\(asked == 1 ? "" : "s")"
                                              : " · \(asked) question\(asked == 1 ? "" : "s") left unanswered")
        return lines.suffix(2).joined(separator: " · ").prefix(200).description + note
    }
}
