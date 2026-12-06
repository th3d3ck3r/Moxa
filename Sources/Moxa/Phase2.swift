import SwiftUI
import AppKit
import Carbon.HIToolbox

extension Notification.Name {
    /// Asks the menu bar item (which can always open windows) to open Moxa's main window.
    static let moxaOpenWindow = Notification.Name("MoxaOpenWindow")
}

private func bytesText(_ bytes: Double) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(max(bytes, 0)), countStyle: .file)
}

// MARK: - Long-term history and data totals

/// Averages for one 5-minute slot.
struct LongSlot: Codable {
    let t: Double        // slot start, seconds since 1970
    let cpu: Double      // 0...1
    let mem: Double      // 0...1
    let down: Double     // bytes per second
    let up: Double
}

/// Bytes downloaded and uploaded on one day.
struct DayTotal: Codable {
    let day: String      // yyyy-MM-dd
    var down: Double
    var up: Double
}

/// Seven days of 5-minute averages for CPU, memory and network, plus daily data totals,
/// kept across launches. Saved every 5 minutes and when Moxa quits.
final class LongHistory {
    static let shared = LongHistory()
    private(set) var slots: [LongSlot] = []
    private(set) var days: [DayTotal] = []

    private struct Saved: Codable {
        var slots: [LongSlot]
        var days: [DayTotal]
    }

    private var slotStart: Double = 0
    private var count = 0
    private var cpuSum = 0.0, memSum = 0.0, downSum = 0.0, upSum = 0.0

    private let url: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Moxa", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("long-history.json")
    }()

    private static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    init() {
        if let saved = SafeFile.load(Saved.self, from: url) {
            slots = saved.slots
            days = saved.days
        }
    }

    /// Called every reading with the latest values and how many seconds it covers.
    func add(cpu: Double, mem: Double, downRate: Double, upRate: Double, seconds: Double) {
        guard Custom.longHistoryOn else { return }
        let now = Date().timeIntervalSince1970
        let start = floor(now / 300) * 300
        if start != slotStart {
            if count > 0 {
                let n = Double(count)
                slots.append(LongSlot(t: slotStart, cpu: cpuSum / n, mem: memSum / n, down: downSum / n, up: upSum / n))
                slots.removeAll { $0.t < now - 7 * 86_400 }
                save()
            }
            slotStart = start
            count = 0
            cpuSum = 0; memSum = 0; downSum = 0; upSum = 0
        }
        count += 1
        cpuSum += cpu; memSum += mem; downSum += downRate; upSum += upRate

        let day = Self.dayFormat.string(from: Date())
        if days.last?.day == day {
            days[days.count - 1].down += downRate * seconds
            days[days.count - 1].up += upRate * seconds
        } else {
            days.append(DayTotal(day: day, down: downRate * seconds, up: upRate * seconds))
            if days.count > Custom.dataDaysKept { days.removeFirst(days.count - Custom.dataDaysKept) }
        }
    }

    /// The slots from the last `hours` hours.
    func recent(hours: Int) -> [LongSlot] {
        let cutoff = Date().timeIntervalSince1970 - Double(hours) * 3600
        return slots.filter { $0.t >= cutoff }
    }

    var today: DayTotal? { days.last.flatMap { $0.day == Self.dayFormat.string(from: Date()) ? $0 : nil } }

    /// Totals since the data plan's month started (Settings ▸ History).
    var thisPeriod: (down: Double, up: Double) {
        let cal = Calendar.current
        let now = Date()
        let startDay = min(max(Custom.dataMonthStart, 1), 28)
        var comps = cal.dateComponents([.year, .month], from: now)
        comps.day = startDay
        var start = cal.date(from: comps) ?? now
        if start > now { start = cal.date(byAdding: .month, value: -1, to: start) ?? start }
        let from = Self.dayFormat.string(from: start)
        let inPeriod = days.filter { $0.day >= from }
        return (inPeriod.reduce(0) { $0 + $1.down }, inPeriod.reduce(0) { $0 + $1.up })
    }

    func save() {
        SafeFile.save(Saved(slots: slots, days: days), to: url)
    }

    func clear() {
        slots = []
        days = []
        save()
    }
}

/// History card: 24 hours or 7 days of CPU, memory or network.
struct HistoryChart: View {
    @AppStorage("historyRange") private var range = "24h"
    @AppStorage("historyStat") private var stat = "cpu"

    var body: some View {
        let slots = LongHistory.shared.recent(hours: range == "7d" ? 168 : 24)
        let values: [Double] = {
            switch stat {
            case "mem": return slots.map { $0.mem }
            case "net":
                let peak = max(slots.map { $0.down }.max() ?? 0, 50_000)
                return slots.map { $0.down / peak }
            default: return slots.map { $0.cpu }
            }
        }()
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("", selection: $stat) {
                    Text("CPU").tag("cpu")
                    Text("Memory").tag("mem")
                    Text("Network").tag("net")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Picker("", selection: $range) {
                    Text("24 h").tag("24h")
                    Text("7 days").tag("7d")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 120)
            }
            .controlSize(.small)
            if values.count > 1 {
                Sparkline(values: values, color: Custom.statColor(stat, level: nil),
                          capacity: max(values.count, range == "7d" ? 2016 : 288))
                    .frame(height: 60)
            } else {
                Text(Custom.longHistoryOn
                     ? "Moxa saves a reading every 5 minutes. The graph fills in as it collects them."
                     : "History is off. Turn it on in Settings ▸ History.")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            }
        }
    }
}

/// Data Usage card: today, this month, and a bar per day.
struct DataUsageView: View {
    var body: some View {
        let history = LongHistory.shared
        let shown = Array(history.days.suffix(Custom.dataDaysShown))
        let peak = max(shown.map { $0.down + $0.up }.max() ?? 0, 1)
        let period = history.thisPeriod
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Today").font(.caption2).foregroundStyle(.secondary)
                    Text("↓ \(bytesText(history.today?.down ?? 0))  ↑ \(bytesText(history.today?.up ?? 0))")
                        .font(.callout.weight(.medium)).monospacedDigit()
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("This month").font(.caption2).foregroundStyle(.secondary)
                    Text("↓ \(bytesText(period.down))  ↑ \(bytesText(period.up))")
                        .font(.callout.weight(.medium)).monospacedDigit()
                }
            }
            GeometryReader { geo in
                let gap: CGFloat = 3
                let count = max(Custom.dataDaysShown, 1)
                let w = max(2, (geo.size.width - gap * CGFloat(count - 1)) / CGFloat(count))
                HStack(alignment: .bottom, spacing: gap) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { _, d in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Custom.statColor("net", level: nil))
                            .frame(width: w, height: max(2, geo.size.height * CGFloat((d.down + d.up) / peak)))
                            .help("\(d.day): ↓ \(bytesText(d.down))  ↑ \(bytesText(d.up))")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
            .frame(height: 50)
        }
    }
}

func todayDataText() -> String { bytesText(LongHistory.shared.today?.down ?? 0) }

// MARK: - Keep awake

/// Keeps the Mac and display awake while on, using macOS's own caffeinate tool. It stops
/// by itself if Moxa quits.
@MainActor enum Awake {
    private static var process: Process?
    static var on: Bool { process?.isRunning ?? false }

    static func set(_ on: Bool) {
        if on {
            guard !Awake.on else { return }
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
            p.arguments = ["-di", "-w", "\(ProcessInfo.processInfo.processIdentifier)"]
            try? p.run()
            process = p
        } else {
            process?.terminate()
            process = nil
        }
    }
}

// MARK: - Quick Actions

enum QuickActions {
    static let all = [
        CustomChoice(key: "dark", title: "Dark"), CustomChoice(key: "mute", title: "Mute"),
        CustomChoice(key: "awake", title: "Awake"), CustomChoice(key: "display", title: "Display Off"),
        CustomChoice(key: "lock", title: "Lock"), CustomChoice(key: "sleep", title: "Sleep"),
        CustomChoice(key: "shot", title: "Screenshot"), CustomChoice(key: "wifi", title: "Wi-Fi"),
        CustomChoice(key: "trash", title: "Empty Trash"), CustomChoice(key: "game", title: "Game"),
        CustomChoice(key: "cleanmode", title: "Clean"),
    ]
    /// Longer names for the settings list.
    static let options = [
        CustomChoice(key: "dark", title: "Dark mode on/off"), CustomChoice(key: "mute", title: "Mute on/off"),
        CustomChoice(key: "awake", title: "Keep awake on/off"), CustomChoice(key: "display", title: "Turn display off"),
        CustomChoice(key: "lock", title: "Lock screen"), CustomChoice(key: "sleep", title: "Sleep"),
        CustomChoice(key: "shot", title: "Screenshot"), CustomChoice(key: "wifi", title: "Wi-Fi on/off"),
        CustomChoice(key: "trash", title: "Empty Trash"), CustomChoice(key: "game", title: "Game Mode on/off"),
        CustomChoice(key: "cleanmode", title: "Cleaning Mode (lock keyboard and trackpad)"),
    ]

    static func enabled() -> [CustomChoice] {
        Custom.list("tbActions").compactMap { key in all.first { $0.key == key } }
    }

    /// Whether a switch-style action is currently on, so its button can light up.
    @MainActor static func isOn(_ key: String) -> Bool {
        switch key {
        case "dark": return UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
        case "awake": return Awake.on
        case "game": return GameMode.shared.active
        default: return false
        }
    }

    @MainActor static func run(_ key: String) {
        switch key {
        case "dark":
            script("tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode")
        case "mute":
            script("set volume output muted not (output muted of (get volume settings))")
        case "awake": Awake.set(!Awake.on)
        case "display": launch("/usr/bin/pmset", ["displaysleepnow"])
        case "sleep": launch("/usr/bin/pmset", ["sleepnow"])
        case "lock": lockScreen()
        case "shot": launch("/usr/sbin/screencapture", ["-iUc"])
        case "wifi": toggleWiFi()
        case "trash": script("tell application \"Finder\" to empty trash")
        case "game": GameMode.shared.toggle()
        case "cleanmode": CleaningMode.shared.start()
        default: break
        }
    }

    private static func script(_ source: String) {
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
    }

    private static func launch(_ path: String, _ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        try? p.run()
    }

    private static func output(_ path: String, _ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        try? p.run()
        p.waitUntilExit()
        return String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    }

    /// The same immediate lock as Control Center's Lock Screen.
    private static func lockScreen() {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_NOW),
              let symbol = dlsym(handle, "SACLockScreenImmediate") else { return }
        typealias Lock = @convention(c) () -> Int32
        _ = unsafeBitCast(symbol, to: Lock.self)()
    }

    private static func toggleWiFi() {
        Task.detached {
            let ports = output("/usr/sbin/networksetup", ["-listallhardwareports"]).components(separatedBy: "\n")
            guard let i = ports.firstIndex(where: { $0.contains("Wi-Fi") || $0.contains("AirPort") }),
                  i + 1 < ports.count else { return }
            let device = ports[i + 1].replacingOccurrences(of: "Device: ", with: "").trimmingCharacters(in: .whitespaces)
            let isOn = output("/usr/sbin/networksetup", ["-getairportpower", device]).contains("On")
            launch("/usr/sbin/networksetup", ["-setairportpower", device, isOn ? "off" : "on"])
        }
    }
}

// MARK: - Game Mode

/// One switch for gaming: boost the fans, keep the Mac awake and show the Game tab on
/// the Touch Bar. Turning it off puts the fans back how they were.
@MainActor final class GameMode: ObservableObject {
    static let shared = GameMode()
    @Published private(set) var active = false
    private var previousFan: FanMode?

    func toggle() { set(!active) }

    func set(_ on: Bool) {
        guard on != active else { return }
        active = on
        if on {
            if Custom.gameBoostFans, FanHelper.isInstalled, let f = FanModel.current {
                previousFan = f.mode
                f.apply(Custom.gameFullFans ? .full : .boost)
            }
            if Custom.gameAwake { Awake.set(true) }
            if Custom.gameTouchBar { TouchBarController.shared.show(tabKey: "game") }
        } else {
            if let previous = previousFan { FanModel.current?.apply(previous) }
            previousFan = nil
            if Custom.gameAwake { Awake.set(false) }
        }
    }
}

// MARK: - Global shortcuts

/// System-wide keyboard shortcuts. Uses macOS's hot key service, which needs no
/// Accessibility permission.
final class HotKeys {
    static let shared = HotKeys()

    static let actions = [
        CustomChoice(key: "open", title: "Open Moxa"),
        CustomChoice(key: "touchbar", title: "Open Touch Bar stats"),
        CustomChoice(key: "game", title: "Game Mode on/off"),
        CustomChoice(key: "actions", title: "Touch Bar Quick Actions"),
        CustomChoice(key: "cleanmode", title: "Cleaning Mode"),
    ]

    static let modifierChoices = [
        CustomChoice(key: "none", title: "Off"), CustomChoice(key: "ctrloptcmd", title: "⌃⌥⌘"),
        CustomChoice(key: "optcmd", title: "⌥⌘"), CustomChoice(key: "ctrlcmd", title: "⌃⌘"),
        CustomChoice(key: "shiftcmd", title: "⇧⌘"), CustomChoice(key: "ctrlopt", title: "⌃⌥"),
    ]

    static let keyCodes: [String: Int] = [
        "A": kVK_ANSI_A, "B": kVK_ANSI_B, "C": kVK_ANSI_C, "D": kVK_ANSI_D, "E": kVK_ANSI_E,
        "F": kVK_ANSI_F, "G": kVK_ANSI_G, "H": kVK_ANSI_H, "I": kVK_ANSI_I, "J": kVK_ANSI_J,
        "K": kVK_ANSI_K, "L": kVK_ANSI_L, "M": kVK_ANSI_M, "N": kVK_ANSI_N, "O": kVK_ANSI_O,
        "P": kVK_ANSI_P, "Q": kVK_ANSI_Q, "R": kVK_ANSI_R, "S": kVK_ANSI_S, "T": kVK_ANSI_T,
        "U": kVK_ANSI_U, "V": kVK_ANSI_V, "W": kVK_ANSI_W, "X": kVK_ANSI_X, "Y": kVK_ANSI_Y,
        "Z": kVK_ANSI_Z,
    ]

    private var refs: [EventHotKeyRef] = []
    private var handlerInstalled = false

    private static func mask(_ mods: String) -> UInt32 {
        switch mods {
        case "ctrloptcmd": return UInt32(controlKey | optionKey | cmdKey)
        case "optcmd": return UInt32(optionKey | cmdKey)
        case "ctrlcmd": return UInt32(controlKey | cmdKey)
        case "shiftcmd": return UInt32(shiftKey | cmdKey)
        case "ctrlopt": return UInt32(controlKey | optionKey)
        default: return 0
        }
    }

    /// Re-registers every shortcut from Settings ▸ Shortcuts.
    func reload() {
        for ref in refs { UnregisterEventHotKey(ref) }
        refs = []
        installHandler()
        for (i, action) in Self.actions.enumerated() {
            let mods = UserDefaults.standard.string(forKey: "hk.\(action.key).mods") ?? "none"
            let key = UserDefaults.standard.string(forKey: "hk.\(action.key).key") ?? ""
            guard mods != "none", let code = Self.keyCodes[key] else { continue }
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x4D4F_5841), id: UInt32(i))   // "MOXA"
            if RegisterEventHotKey(UInt32(code), Self.mask(mods), id, GetApplicationEventTarget(), 0, &ref) == noErr,
               let ref {
                refs.append(ref)
            }
        }
    }

    private func installHandler() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let index = Int(id.id)
            Task { @MainActor in HotKeys.perform(index) }
            return noErr
        }, 1, &spec, nil, nil)
    }

    @MainActor static func perform(_ index: Int) {
        guard actions.indices.contains(index) else { return }
        switch actions[index].key {
        case "open": NotificationCenter.default.post(name: .moxaOpenWindow, object: nil)
        case "touchbar": TouchBarController.shared.show(tabKey: nil)
        case "game": GameMode.shared.toggle()
        case "actions": TouchBarController.shared.show(tabKey: "actions")
        case "cleanmode": CleaningMode.shared.start()
        default: break
        }
    }
}

/// One shortcut row in Settings: modifier keys plus a letter.
struct ShortcutRow: View {
    let action: CustomChoice
    @AppStorage private var mods: String
    @AppStorage private var key: String

    init(action: CustomChoice) {
        self.action = action
        _mods = AppStorage(wrappedValue: "none", "hk.\(action.key).mods")
        _key = AppStorage(wrappedValue: "M", "hk.\(action.key).key")
    }

    var body: some View {
        HStack {
            Text(action.title)
            Spacer()
            Picker("", selection: $mods) {
                ForEach(HotKeys.modifierChoices) { Text($0.title).tag($0.key) }
            }
            .labelsHidden()
            .frame(width: 90)
            Picker("", selection: $key) {
                ForEach(HotKeys.keyCodes.keys.sorted(), id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden()
            .frame(width: 60)
            .disabled(mods == "none")
        }
        .onChange(of: mods) { HotKeys.shared.reload() }
        .onChange(of: key) { HotKeys.shared.reload() }
    }
}
