import SwiftUI
import ServiceManagement

enum Prefs {
    static func registerDefaults() {
        Custom.registerDefaults()
        UserDefaults.standard.register(defaults: [
            "showMenuBar": true,
            "menuBarShowsCPU": true,
            "runInBackground": true,
            "hideDockInBackground": true,
            "restoreFansOnQuit": true,
            "touchBarStrip": true,
            "launchMode": "background",
            "menuBarStats": "cpu",
            "menuBarIcon": true,
            "showDiagnostics": false,
            "stripStats": "cpu",
        ])
    }
    static var runInBackground: Bool { UserDefaults.standard.bool(forKey: "runInBackground") }
    /// Only hide the Dock icon if the menu bar item is there, so Moxa is always reachable.
    static var hideDock: Bool {
        UserDefaults.standard.bool(forKey: "hideDockInBackground") && UserDefaults.standard.bool(forKey: "showMenuBar")
    }
    /// "window", "minimized" or "background" (menu bar only, no window).
    static var launchMode: String { UserDefaults.standard.string(forKey: "launchMode") ?? "background" }
    static var restoreFans: Bool { UserDefaults.standard.bool(forKey: "restoreFansOnQuit") }
}

struct SettingsView: View {
    var page: SettingsPage = .general
    @AppStorage("showMenuBar") private var showMenuBar = true
    @AppStorage("menuBarShowsCPU") private var showCPU = true
    @AppStorage("runInBackground") private var runInBackground = true
    @AppStorage("launchMode") private var launchMode = "background"
    @AppStorage("showDiagnostics") private var showDiagnostics = false
    @AppStorage("hideDockInBackground") private var hideDock = true
    @AppStorage("restoreFansOnQuit") private var restoreFans = true
    @AppStorage("touchBarStrip") private var touchBarStrip = true
    @AppStorage("stripStats") private var stripStatsRaw = "cpu"

    private var stripStats: [String] { stripStatsRaw.split(separator: ",").map(String.init) }

    /// Ticking a fourth stat drops the oldest, so the button never holds more than three.
    private func stripBinding(_ key: String) -> Binding<Bool> {
        Binding(get: { stripStats.contains(key) }, set: { on in
            var list = stripStats.filter { $0 != key }
            if on {
                list.append(key)
                if list.count > 3 { list.removeFirst() }
            }
            stripStatsRaw = (list.isEmpty ? ["cpu"] : list).joined(separator: ",")
        })
    }

    private func statBox(_ key: String, _ title: String) -> some View {
        Toggle(title, isOn: stripBinding(key)).toggleStyle(.checkbox)
    }
    @Environment(\.openWindow) private var openWindow
    @Local private var fanReady = SlowAnswers.fanReady
    @Local private var fanNote: String? = nil
    @Local private var openAtLogin = SlowAnswers.openAtLogin
    @Local private var loginError: String? = nil

    var body: some View {
        Group {
            switch page {
            case .general:
                StarterSettings()
                Section("Startup") {
                    Picker("When Moxa opens", selection: $launchMode) {
                        Text("Show the window").tag("window")
                        Text("Minimized in the Dock").tag("minimized")
                        Text("In the background").tag("background")
                    }
                    Toggle("Open at login", isOn: Binding(get: { openAtLogin }, set: setLogin))
                    if let loginError {
                        Text(loginError).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section {
                    Toggle("Keep running when the window is closed", isOn: $runInBackground)
                    Toggle("Hide the Dock icon while in the background", isOn: $hideDock)
                        .disabled(!runInBackground || !showMenuBar)
                } header: {
                    Text("Background")
                } footer: {
                    if launchMode == "background" && !runInBackground {
                        Text("“In the background” needs “Keep running” on; until then Moxa opens minimized.")
                    }
                }

            case .menuBar:
                Section {
                    Toggle("Show Moxa in the menu bar", isOn: $showMenuBar)
                    Toggle("Show stats next to the icon", isOn: $showCPU)
                        .disabled(!showMenuBar)
                }

            case .touchBar:
                Section {
                    Toggle("Show a stats button in the Control Strip", isOn: $touchBarStrip)
                        .onChange(of: touchBarStrip) { _, on in TouchBarController.shared.setEnabled(on) }
                    OrderedToggleList(raw: $stripStatsRaw, options: Custom.stripOptions, maximum: 3)
                        .disabled(!touchBarStrip)
                    .onChange(of: stripStatsRaw) { TouchBarController.shared.rebuildStrip() }
                } header: {
                    Text("Control Strip button")
                } footer: {
                    Text("Up to three stats; ticking a fourth replaces the first. Its look and what tapping does are under Control Strip button look below. Only on Macs with a Touch Bar.")
                }

            case .fans:
                Section {
                    HStack {
                        Label(fanReady ? "Fan control is set up" : "Fan control isn’t set up yet",
                              systemImage: fanReady ? "checkmark.circle.fill" : "fan")
                            .foregroundStyle(fanReady ? Color.green : Color.secondary)
                        Spacer()
                        Button(fanReady ? "Remove…" : "Set Up…") {
                            let removing = fanReady
                            Task.detached {
                                let (ok, detail) = removing ? FanHelper.remove() : FanHelper.install()
                                await MainActor.run {
                                    fanReady = FanHelper.isInstalled
                                    fanNote = ok ? nil : detail
                                }
                            }
                        }
                    }
                    Toggle("Return fans to Auto when Moxa quits", isOn: $restoreFans)
                } header: {
                    Text("Fan control")
                } footer: {
                    Text(fanNote ?? "Set up once with your password; changing fan speed never asks again.")
                }

            case .advanced:
                Section("Permissions") {
                    Button("Review Permissions…") {
                        openWindow(id: "welcome")
                        NSApplication.shared.activate(ignoringOtherApps: true)
                    }
                }
                Section {
                    Toggle("Show controller diagnostics", isOn: $showDiagnostics)
                } header: {
                    Text("Diagnostics")
                } footer: {
                    Text("Adds a technical line under game controllers in the Bluetooth Batteries card.")
                }

            default:
                EmptyView()
            }
        }
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            openAtLogin = on
            SlowAnswers.openAtLogin = on
            loginError = nil
        } catch {
            openAtLogin = SMAppService.mainApp.status == .enabled
            loginError = "macOS didn’t allow this. Move Moxa to the Applications folder and try again."
        }
    }
}


/// Answers that macOS can be slow to give (is Moxa set to open at login, is the fan helper
/// installed). They're fetched in the background at launch and kept, so opening Settings
/// never waits on them.
enum SlowAnswers {
    nonisolated(unsafe) static var openAtLogin = false
    nonisolated(unsafe) static var fanReady = false

    static func refresh() {
        DispatchQueue.global(qos: .utility).async {
            let login = SMAppService.mainApp.status == .enabled
            let fan = FanHelper.isInstalled
            DispatchQueue.main.async {
                openAtLogin = login
                fanReady = fan
            }
        }
    }
}
