import SwiftUI
import GameController
import AppKit

/// The stats and fan models, created once and kept for as long as Moxa runs.
@MainActor enum AppModels {
    static let status = StatusModel()
    static let fans = FanModel()
}

@main
struct MoxaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    // The app holds these without listening to them. Listening here meant every new reading,
    // several a second, made the whole app (every window, Settings included) re-check itself.
    // Views that show stats listen for themselves.
    private var status: StatusModel { AppModels.status }
    private var fans: FanModel { AppModels.fans }
    @AppStorage("showMenuBar") private var showMenuBar = true
    @AppStorage("menuBarShowsCPU") private var showCPU = true
    // Re-tints the windows when the accent changes in Customize.
    @AppStorage("accentHex") private var accentHex = Custom.defaultAccent

    /// Open in the background: no window at launch, unless the welcome window still needs
    /// to appear (first run) or Moxa can't keep running without a window.
    static var startsHidden: Bool {
        Prefs.launchMode == "background" && Prefs.runInBackground
            && UserDefaults.standard.bool(forKey: "onboardingDone")
    }

    init() {
        Migration.run()   // brings over Kestrel's history and settings, once
        Look.migrate()    // new users start with Liquid Glass; everyone else keeps their look
        Prefs.registerDefaults()
        Look.apply()      // Light, Dark or Follow System
        CleaningSettings.addPanelRowOnce()
        Perf.start()
        Perf.drew("startup, before any page")
        SlowAnswers.refresh()
        // Background launch with the Dock icon hidden starts without a Dock icon at all,
        // instead of showing one and then hiding it.
        NSApplication.shared.setActivationPolicy(MoxaApp.startsHidden && Prefs.hideDock ? .accessory : .regular)
        // Only come to the front when the window is meant to open, so a background or
        // minimized launch (like at login) never takes focus from what you're doing.
        let showsWindow = Prefs.launchMode == "window" || !UserDefaults.standard.bool(forKey: "onboardingDone")
        if showsWindow {
            DispatchQueue.main.async { NSApplication.shared.activate(ignoringOtherApps: true) }
        }
    }

    var body: some Scene {
        Window("Moxa", id: "main") {
            RootView()
                .environmentObject(status)
                .environmentObject(fans)
                .frame(minWidth: 880, minHeight: 580)
                .tint(.crimson)
        }
        .windowStyle(.hiddenTitleBar)
        // Background launch: the window isn't opened at all, so nothing flashes.
        .defaultLaunchBehavior(MoxaApp.startsHidden ? .suppressed : .automatic)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Moxa") { AboutPanel.show() }
                PermissionsMenuButton()
            }
        }

        Window("Welcome to Moxa", id: "welcome") {
            OnboardingView()
                .tint(.crimson)
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)

        MenuBarExtra(isInserted: $showMenuBar) {
            MenuBarPanel()
                .environmentObject(status)
                .environmentObject(fans)
                .modifier(LookRefresh(rebuild: true))   // follows theme changes straight away
        } label: {
            MenuBarLabel(showCPU: showCPU).environmentObject(status)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsTabs()
                .modifier(LookRefresh(rebuild: false))  // follows theme changes, keeps your page
        }
    }
}

/// Keeps Moxa running in the menu bar after its window closes, and tidies up on quit.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Read game controller batteries even while Moxa is in the background.
        GCController.shouldMonitorBackgroundEvents = true
        // Accurate battery and charging for PS4 controllers.
        DS4Reader.shared.start()
        Task { @MainActor in
            if MoxaApp.startsHidden && Prefs.hideDock {
                NSApplication.shared.setActivationPolicy(.accessory)
            }
            if UserDefaults.standard.bool(forKey: "touchBarStrip") {
                TouchBarController.shared.setEnabled(true)
            }
            Perf.mark("startup: shortcuts")
            HotKeys.shared.reload()
            Perf.mark("startup: network")
            NetworkMonitor.shared.start()
            VizEngine.shared.startHeartbeat()
            Perf.mark("startup: scheduled cleaning")
            CleanScheduler.shared.start()
            Perf.mark("startup: menu bar items")
            SeparateMenuBarItems.shared.refresh()
            Perf.done()
        }
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification,
                                               object: nil, queue: .main) { note in
            let closing = note.object as? NSWindow
            Task { @MainActor in
                let stillOpen = NSApplication.shared.windows.contains {
                    $0 !== closing && $0.isVisible && $0.canBecomeMain
                }
                if !stillOpen && Prefs.runInBackground && Prefs.hideDock {
                    NSApplication.shared.setActivationPolicy(.accessory)
                }
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !Prefs.runInBackground
    }

    func applicationWillTerminate(_ notification: Notification) {
        StatusModel.current?.batteryHistory.save()
        LongHistory.shared.save()
        if Prefs.restoreFans { FanModel.current?.restoreAutoNow() }
        SafeFile.flush()
    }
}

enum Pane: String, CaseIterable, Identifiable {
    case status = "Status", network = "Network", host = "Host", clean = "Clean", uninstall = "Uninstall", disk = "Disk", map = "Map",
         startup = "Startup", files = "Large Files", terminal = "Terminal", mole = "Mole CLI"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .clean: return "sparkles"
        case .uninstall: return "trash"
        case .disk: return "chart.bar.doc.horizontal"
        case .map: return "square.grid.3x2"
        case .status: return "waveform.path.ecg"
        case .network: return "wifi"
        case .host: return "desktopcomputer"
        case .startup: return "power"
        case .files: return "doc.text.magnifyingglass"
        case .terminal: return "terminal"
        case .mole: return "hammer"
        }
    }
}

/// Custom sidebar + content layout. Avoids the split view's divider, which drew as a
/// thick dark bar on newer macOS, and lets the selected item use crimson.
struct RootView: View {
    @Local private var pane: Pane = .status
    /// So "Open minimized" only applies when Moxa first launches.
    static var didStartMinimized = false
    @AppStorage("onboardingDone") private var onboardingDone = false
    @Environment(\.openWindow) private var openWindow
    @AppStorage("accentHex") private var accentHex = Custom.defaultAccent
    @AppStorage("background") private var background = "maroon"
    @AppStorage("cornerRadius") private var cornerRadius = 12.0
    @AppStorage("cardPadding") private var cardPadding = 12.0
    @AppStorage("graphStyle") private var graphStyle = "fill"
    @AppStorage("bgHex") private var bgHex = "1D1316"
    @AppStorage("animations") private var animations = true
    @AppStorage("cardTransparency") private var cardTransparency = 0.3

    @AppStorage("glass") private var glass = false
    @AppStorage("soft") private var soft = false
    @AppStorage("detail") private var detail = "full"
    @AppStorage("detailVersion") private var detailVersion = 0
    @AppStorage("softWash") private var softWash = 0.35
    @AppStorage("softWarmHex") private var softWarmHex = "F29A4A"
    @AppStorage("softShadow") private var softShadow = true
    @AppStorage("softBlur") private var softBlur = true
    @AppStorage("appearance") private var appearance = "dark"
    @AppStorage("accentSource") private var accentSource = "custom"
    @AppStorage("studio") private var studio = false
    @AppStorage("st.rev") private var studioRev = 0

    /// Changes whenever a look setting changes, so the whole window redraws with it.
    private var lookKey: String {
        "\(accentHex)|\(background)|\(bgHex)|\(animations)|\(cardTransparency)|\(cornerRadius)|\(cardPadding)|\(graphStyle)|\(glass)|\(appearance)|\(accentSource)|\(soft)|\(softWash)|\(softWarmHex)|\(softShadow)|\(softBlur)|\(detail)|\(detailVersion)|\(studio)|\(studioRev)"
    }

    /// The page with its Show more button (in Basic detail).
    private var page: some View {
        paneContent.overlay(alignment: .bottomTrailing) { DetailToggle(pane: pane) }
    }

    /// The current page, shared by both layouts.
    @ViewBuilder private var paneContent: some View {
        ZStack {
            Group {
                switch pane {
                case .clean: CleanView()
                case .uninstall: UninstallView()
                case .disk: DiskView()
                case .map: MapView()
                case .startup: StartupView()
                case .files: FileFinderView()
                case .terminal:
                    TerminalPane(title: "Terminal",
                                 subtitle: "Run commands here, or pick a common one from the list.",
                                 groups: Detail.full(.terminal) ? CommandLibrary.general : CommandLibrary.basic(CommandLibrary.general, 20),
                                 showStyleButton: true)
                case .mole:
                    TerminalPane(title: "Mole CLI",
                                 subtitle: "Mole, the command-line cleaner inside Moxa. Interactive commands open in Terminal.",
                                 groups: Detail.full(.mole) ? CommandLibrary.mole : CommandLibrary.basic(CommandLibrary.mole, 10))
                case .status: StatusView()
                case .network: NetworkView()
                case .host: HostDashboardView()
                }
            }
            .id(pane)
            // New page rises in as the old one fades away.
            .transition(Soft.pageTransition)
        }
    }

    /// Soft: a dark pill-shaped rail on a washed background, with the opening played over it.
    private var softLayout: some View {
        HStack(spacing: 0) {
            SoftRail(pane: $pane)
            page
                .padding(.top, 14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(MoxaBackground())
        .overlay { SoftOpening() }
        .ignoresSafeArea()
    }

    /// Dusk Glass, Smoke and your own versions: a see-through window with glass panels.
    private var studioLayout: some View {
        let side = Studio.sideNav
        let panel = Studio.panel
        return HStack(spacing: 0) {
            switch side {
            case "list":
                Sidebar(pane: $pane)
                    .frame(width: 210)
                Rectangle()
                    .fill(Color.moxaOutline)
                    .frame(width: 1)
            case "none":
                EmptyView()
            default:
                StudioSideNav(pane: $pane, style: side)
            }
            VStack(spacing: 0) {
                if Studio.top != "none" {
                    StudioTopNav(pane: $pane)
                        .padding(.top, panel ? 12 : 10)
                        // Clear of the window buttons when nothing sits to the left.
                        .padding(.leading, side == "none" ? 76 : 12)
                        .padding(.trailing, 12)
                }
                page
                    .padding(.top, Studio.top != "none" ? 6 : 14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .padding(.bottom, Studio.bottom ? 52 : 0)   // room for the floating tab bar
            .padding(panel ? 6 : 0)
            .background {
                if panel {
                    RoundedRectangle(cornerRadius: max(Custom.cornerRadius, 12) + 4, style: .continuous)
                        .fill(Color(nsColor: Studio.panelNS))
                        .shadow(color: .black.opacity(0.12), radius: 14, y: 6)
                }
            }
            .padding(.horizontal, panel ? 12 : 0)
            .padding(.bottom, panel ? 12 : 0)
            // Lines up with the colored side panel when there is one.
            .padding(.top, panel ? (side == "block" ? StudioSideNav.belowWindowButtons : 12) : 0)
        }
        .overlay(alignment: .bottom) {
            if Studio.bottom {
                StudioBottomNav(pane: $pane)
                    .padding(.bottom, 16)
            }
        }
        .background(StudioWindowBackground())
        .overlay { StudioOpening() }
        .environment(\.studioOpening, Studio.openingNow)
        .modifier(StudioText())
        .ignoresSafeArea()
    }

    /// Liquid Glass: the standard Mac sidebar and window, like Finder or System Settings.
    private var glassLayout: some View {
        NavigationSplitView {
            List(Pane.allCases, id: \.self, selection: Binding<Pane?>(
                get: { pane },
                set: { if let p = $0 { withAnimation(Motion.spring) { pane = p } } })) { p in
                Label(p.rawValue, systemImage: p.icon).tag(p)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 260)
        } detail: {
            page
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    var body: some View {
        Group {
        if glass {
            glassLayout
        } else if soft {
            softLayout
        } else if studio {
            studioLayout
        } else {
        HStack(spacing: 0) {
            Sidebar(pane: $pane)
                .frame(width: 210)
            Rectangle()
                .fill(Color.moxaOutline)
                .frame(width: 1)
            page
            .padding(.top, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(MoxaBackground())
        }
        .ignoresSafeArea()
        }
        }
        .id(lookKey)
        // See-through only in Dusk Glass, Smoke and your versions of them; solid otherwise.
        .background(WindowClearer(clear: studio && !glass && !soft && Studio.see > 0.001))
        .onReceive(NotificationCenter.default.publisher(for: .moxaGoTo)) { note in
            if let name = note.object as? String, let target = Pane(rawValue: name) {
                withAnimation(Motion.spring) { pane = target }
            }
        }
        .onAppear {
            if !onboardingDone {
                openWindow(id: "welcome")
            } else if !RootView.didStartMinimized {
                RootView.didStartMinimized = true
                let mode = Prefs.launchMode
                // Background launches never open the window (see startsHidden); only the
                // minimized choice, or background without "keep running", gets here.
                guard mode == "minimized" || (mode == "background" && !Prefs.runInBackground) else { return }
                DispatchQueue.main.async {
                    guard let window = NSApplication.shared.windows
                        .first(where: { $0.isVisible && $0.canBecomeMain && $0.title == "Moxa" }) else { return }
                    window.miniaturize(nil)
                }
            }
        }
    }
}

struct Sidebar: View {
    @Binding var pane: Pane
    @Namespace var highlight
    @Local var hovered: Pane? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Color.clear.frame(height: 46) // room for the window buttons
            ForEach(Array(Pane.allCases.enumerated()), id: \.element) { i, p in
                Button { withAnimation(Motion.spring) { pane = p } } label: {
                    HStack(spacing: 8) {
                        Image(systemName: p.icon)
                            .frame(width: 18)
                            .foregroundStyle(pane == p ? Color.white : Color.crimson)
                        Text(p.rawValue)
                            .foregroundStyle(pane == p ? Color.white : Color.primary)
                        Spacer()
                    }
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background {
                        ZStack {
                            if hovered == p && pane != p {
                                RoundedRectangle(cornerRadius: 7).fill(Color.crimson.opacity(0.14))
                            }
                            // The crimson pill slides between items instead of jumping.
                            if pane == p {
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(Color.crimson)
                                    .matchedGeometryEffect(id: "selection", in: highlight)
                            }
                        }
                    }
                    .contentShape(Rectangle())
                    .onHover { inside in withAnimation(Motion.quick) { hovered = inside ? p : (hovered == p ? nil : hovered) } }
                }
                .buttonStyle(.plain)
                .modifier(PaneShortcut(index: i))
                .help("\(p.rawValue) (⌘\(i + 1))")
            }
            Spacer()
            DiskFooter()
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
        .frame(maxHeight: .infinity)
        .background {
            if Studio.on {
                StudioPanel()
            } else {
                LinearGradient(colors: [Color(red: 30 / 255, green: 17 / 255, blue: 21 / 255), Color.moxaSidebar],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
            }
        }
    }
}

struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .followsWindowActiveState
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}

extension Color {
    /// The accent color chosen in Settings ▸ Customize (crimson unless changed).
    static var crimson: Color { Custom.accent }
    static let crimsonDeep = Color(red: 0.49, green: 0.09, blue: 0.15)
}

/// Small startup-disk meter pinned to the bottom of the sidebar. Uses the same live
/// reading as the Status tab, so the numbers always match.
struct DiskFooter: View {
    @EnvironmentObject private var status: StatusModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Macintosh HD").foregroundStyle(.secondary)
                Spacer()
                Text("\(formatBytes(status.diskFree)) free").fontWeight(.semibold)
            }
            .font(.caption)
            ProgressView(value: Double(status.diskTotal - status.diskFree),
                         total: Double(max(status.diskTotal, 1)))
                .tint(Custom.statColor("disk", level: nil))
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.moxaCard))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.moxaOutline))
    }
}

/// Moxa ▸ Permissions… opens the welcome window again.
struct PermissionsMenuButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("Permissions…") {
            NSApplication.shared.setActivationPolicy(.regular)
            openWindow(id: "welcome")
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
    }
}



/// ⌘1–⌘9 for the first nine tabs; later tabs have no number shortcut.
struct PaneShortcut: ViewModifier {
    let index: Int

    @ViewBuilder func body(content: Content) -> some View {
        if index < 9 {
            content.keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
        } else {
            content
        }
    }
}
