import SwiftUI
import MoxaSMC

enum FanMode: String, CaseIterable, Identifiable {
    case auto = "Auto", boost = "Boost", full = "Full"
    var id: String { rawValue }
    /// Point between each fan's minimum (0) and maximum (1); nil means macOS decides.
    var level: Double? {
        switch self {
        case .auto: return nil
        case .boost: return 0.6
        case .full: return 1
        }
    }
}

/// One-time setup for fan control. With a single admin password, Moxa copies its small
/// fan helper to a root-owned folder and adds a rule letting only that helper run as
/// admin without asking. Because the installed copy is owned by root, nothing else on the
/// Mac can swap it out. After that, changing fan speed never asks for a password.
enum FanHelper {
    static let installedPath = "/Library/PrivilegedHelperTools/com.th3d3ck3r.moxa.fan"
    static let rulePath = "/etc/sudoers.d/moxa"

    static var bundledPath: String? {
        guard let url = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("moxa-fan"),
              FileManager.default.isExecutableFile(atPath: url.path) else { return nil }
        return url.path
    }

    /// Set up, and the installed helper matches this build of Moxa.
    nonisolated(unsafe) private static var lastCheck: (value: Bool, at: Date)?

    static var isInstalled: Bool {
        if let c = lastCheck, Date().timeIntervalSince(c.at) < 30 { return c.value }
        let value = checkInstalled
        lastCheck = (value, Date())
        return value
    }

    private static var checkInstalled: Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: installedPath), fm.fileExists(atPath: rulePath) else { return false }
        guard let bundled = bundledPath else { return true }
        return fm.contentsEqual(atPath: bundled, andPath: installedPath)
    }

    static func install() -> (Bool, String) {
        defer { lastCheck = nil }                  // look again after installing
        guard let bundled = bundledPath else {
            return (false, "The fan helper is missing. Rebuild Moxa with make-app.sh.")
        }
        let script = """
        set -e; mkdir -p /Library/PrivilegedHelperTools; \
        install -o root -g wheel -m 755 \(q(bundled)) \(q(installedPath)); \
        T=$(mktemp); printf '%s ALL=(root) NOPASSWD: %s\\n' \(q(NSUserName())) \(q(installedPath)) > "$T"; \
        /usr/sbin/visudo -cf "$T" >/dev/null; \
        install -o root -g wheel -m 440 "$T" \(q(rulePath)); rm -f "$T"
        """
        return runAsAdmin(script, prompt: "Moxa needs your password once to set up fan control. You won’t be asked again.")
    }

    static func remove() -> (Bool, String) {
        runAsAdmin("rm -f \(q(rulePath)) \(q(installedPath))",
                   prompt: "Moxa needs your password to remove its fan helper.")
    }

    /// Runs a shell command as admin using the standard macOS password dialog.
    private static func runAsAdmin(_ shell: String, prompt: String) -> (Bool, String) {
        let esc = { (s: String) in s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
        let apple = "do shell script \"\(esc(shell))\" with prompt \"\(esc(prompt))\" with administrator privileges"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", apple]
        let err = Pipe()
        p.standardError = err
        p.standardOutput = Pipe()
        do { try p.run() } catch { return (false, error.localizedDescription) }
        p.waitUntilExit()
        let detail = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        if p.terminationStatus == 0 { return (true, "") }
        return (false, detail.contains("-128") ? "Setup cancelled." : "Couldn’t set up fan control.")
    }

    private static func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
}

@MainActor
final class FanModel: ObservableObject {
    /// The live instance, so the app can put fans back to Auto when it quits.
    static weak var current: FanModel?

    @Published var fans: [FanInfo] = []
    @Published var mode: FanMode = .auto
    @Published var busy = false
    @Published var message: String?

    private let smc = SMC()
    private var timer: Timer?

    var helperPath: String? {
        guard let url = Bundle.main.executableURL?.deletingLastPathComponent()
            .appendingPathComponent("moxa-fan"),
              FileManager.default.isExecutableFile(atPath: url.path) else { return nil }
        return url.path
    }

    init() {
        FanModel.current = self
        // If Moxa crashed or was force-quit with fans on Boost or Full, they're still on
        // manual. Hand them back to macOS now, so Auto here means what it says.
        let d = UserDefaults.standard
        if d.bool(forKey: "fansManual"), FanHelper.isInstalled {
            Task.detached(priority: .utility) { _ = FanModel.runPrivileged(["auto"]) }
        }
        d.set(false, forKey: "fansManual")
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            if self == nil { timer.invalidate(); return }
            Task { @MainActor in
                self?.refresh()
                self?.watchHeat()
            }
        }
    }

    private var steppedUp = false

    /// Boost holds one fixed speed, so macOS can't raise it. If the processor gets hot
    /// anyway, step up to full speed until it cools down, then return to Boost.
    private func watchHeat() {
        guard mode == .boost, !busy, let temp = StatusModel.current?.cpuTemp else {
            if mode != .boost { steppedUp = false }
            return
        }
        if !steppedUp, temp >= 90 {
            steppedUp = true
            Task.detached(priority: .utility) { _ = FanModel.runPrivileged(["level", "1"]) }
        } else if steppedUp, temp <= 80 {
            steppedUp = false
            let level = String(FanMode.boost.level ?? 0.6)
            Task.detached(priority: .utility) { _ = FanModel.runPrivileged(["level", level]) }
        }
    }

    /// First fan's speed between its minimum (0) and maximum (1), last ~60 seconds.
    var history: [Double] = []

    private var reading = false

    /// Reads fan speeds in the background, so the main thread never waits on the hardware.
    func refresh() {
        guard !reading else { return }
        reading = true
        let smc = self.smc
        Task.detached(priority: .utility) {
            let list = smc?.fans() ?? []
            await MainActor.run {
                self.reading = false
                self.fans = list
                if let f = list.first {
                    self.history.append(min(max((f.actual - f.min) / max(f.max - f.min, 1), 0), 1))
                    if self.history.count > 30 { self.history.removeFirst() }
                }
            }
        }
    }

    func apply(_ newMode: FanMode) {
        guard newMode != mode, !busy else { return }
        busy = true
        message = nil
        let args = newMode.level.map { ["level", String($0)] } ?? ["auto"]
        Task.detached(priority: .userInitiated) {
            // First time only: one password to set up the helper.
            if !FanHelper.isInstalled {
                let (ok, detail) = FanHelper.install()
                if !ok {
                    await MainActor.run { self.busy = false; self.message = detail }
                    return
                }
            }
            let (ok, detail) = FanModel.runPrivileged(args)
            await MainActor.run {
                self.busy = false
                if ok {
                    self.mode = newMode
                    self.steppedUp = false
                    UserDefaults.standard.set(newMode != .auto, forKey: "fansManual")
                } else {
                    self.message = detail.isEmpty ? "This Mac didn’t accept the fan change." : detail
                }
                self.refresh()
            }
        }
    }

    /// Puts fans back to Auto when quitting. Never asks for a password: if the helper
    /// isn't set up, fans were never changed in the first place.
    func restoreAutoNow() {
        guard mode != .auto, FanHelper.isInstalled else { return }
        _ = FanModel.runPrivileged(["auto"])
        UserDefaults.standard.set(false, forKey: "fansManual")
        mode = .auto
    }

    /// Runs the installed helper as admin without a prompt (allowed by the one-time setup).
    nonisolated static func runPrivileged(_ args: [String]) -> (Bool, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        p.arguments = ["-n", FanHelper.installedPath] + args
        let err = Pipe()
        p.standardError = err
        p.standardOutput = Pipe()
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return (false, error.localizedDescription) }
        p.waitUntilExit()
        let detail = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (p.terminationStatus == 0, detail)
    }
}

/// Fan speeds plus the Auto / Boost / Full switch. Used in the menu bar and Status tab.
struct FanControls: View {
    @EnvironmentObject private var fans: FanModel
    var showLabels = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if fans.fans.isEmpty {
                Label("No fans on this Mac", systemImage: "wind")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(fans.fans) { f in
                    VStack(alignment: .leading, spacing: 4) {
                        if showLabels {
                            HStack {
                                Label(fans.fans.count > 1 ? "Fan \(f.index + 1)" : "Fan", systemImage: "wind")
                                Spacer()
                                Text(f.actual < 1 ? "Stopped" : "\(Int(f.actual)) rpm")
                                    .monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                        ProgressView(value: min(max(f.actual, 0), f.max), total: max(f.max, 1))
                            .tint(Custom.statColor("fan", level: nil))
                    }
                }
                HStack(spacing: 4) {
                    ForEach(FanMode.allCases) { mode in
                        Button(mode.rawValue) { fans.apply(mode) }
                            .buttonStyle(MoxaButtonStyle(selected: fans.mode == mode, stretch: true))
                    }
                }
                .disabled(fans.busy)
                if fans.busy {
                    Text("Changing fan speed…").font(.caption).foregroundStyle(.secondary)
                } else if let m = fans.message {
                    Text(m).font(.caption).foregroundStyle(.secondary)
                } else if fans.mode != .auto {
                    Text("Fans stay at this speed until you choose Auto.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
