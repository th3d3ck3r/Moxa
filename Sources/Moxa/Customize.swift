import SwiftUI
import AppKit

// MARK: - Every customizable choice

struct CustomChoice: Identifiable {
    let key: String
    let title: String
    var id: String { key }
}

struct WindowChoice: Identifiable {
    let seconds: Int
    let title: String
    var id: Int { seconds }
}

/// All Customize settings, read straight from UserDefaults so every part of Moxa (the
/// window, the menu bar, the Touch Bar, background work) always sees the current choice.
enum Custom {
    static let defaultAccent = "E0243F"

    static let defaults: [String: Any] = [
        "win.status": 600, "win.tbTab": 600, "win.tbAll": 120, "win.tbCustom": 300,
        "win.strip": 30, "win.menu": 60, "updateInterval": 1.0,
        "bat.status": 6, "bat.tbTab": 24, "bat.tbAll": 6, "bat.strip": 6,
        "accentHex": defaultAccent, "graphStyle": "fill", "glide": true, "glideDuration": 0.0,
        "smoothCurves": true, "animations": true,
        "sensorsOn": true, "tempUnit": "C", "cpuTempHottest": false,
        "showGPUTemp": true, "showBatteryTemp": true, "showPower": true, "healthHistory": true,
        "slowAppPercent": 80.0, "slowMemory": 0.85, "slowDiskFree": 0.1, "slowHot": 90.0,
        "longHistory": true, "dataDaysKept": 60, "dataMonthStart": 1, "dataDaysShown": 14,
        "historyRange": "24h", "historyStat": "cpu",
        "tbActions": "dark,mute,awake,display,lock,shot,wifi,game,cleanmode", "tbGameCards": "cpu,gpu,ctemp,ctl,fan",
        "largeMinMB": 250, "oldAfterDays": 180, "scanLibrary": false, "excludedFolders": "",
        "startupShowApple": false, "schedClean": false, "schedFrequency": "weekly", "schedWeekday": 1,
        "schedHour": 3, "schedOnlyPlugged": true,
        "coresCombined": false, "coreColors": "rainbow",
        "cs.layout": "stacked", "cs.style": "graph", "cs.labels": "letters", "cs.colored": false,
        "cs.bg": "accent", "cs.bgHex": "3A0A12", "cs.width": "regular", "cs.small": false, "cs.tap": "bar",
        "mbSeparate": false, "lightBarMode": "off", "lightBarHex": "E0243F", "lightBarBrightness": 0.6,
        "gameBoostFans": true, "gameFullFans": false, "gameAwake": true, "gameTouchBar": true,
        "hk.open.mods": "ctrloptcmd", "hk.open.key": "M", "hk.touchbar.mods": "none", "hk.touchbar.key": "T",
        "hk.game.mods": "none", "hk.game.key": "G", "hk.actions.mods": "none", "hk.actions.key": "A",
        "cornerRadius": 12.0, "cardPadding": 12.0, "tbCorner": 6.0, "background": "maroon",
        "tbTabs": "all,cpu,gpu,mem,batt,net,disk,fans", "tbAllStats": "cpu,gpu,mem,bat,net",
        "tbCustomGraphs": "cpu,gpu,net", "tbShowValues": true,
        "menuRows": "cpu,gpu,mem,bat,bt,thermal,net,disk,fans,cleanmode",
        "colorMode": "accent",
        "lvl.low": "30D158", "lvl.mid": "FFD60A", "lvl.high": "FF453A", "lvl.midAt": 0.5, "lvl.highAt": 0.8,
        "stat.cpu": "E0243F", "stat.gpu": "BF5AF2", "stat.mem": "0A84FF",
        "stat.net": "64D2FF", "stat.disk": "FF9F0A", "stat.fan": "30D158",
        "mbItems": UserDefaults.standard.string(forKey: "menuBarStats") ?? "cpu",
        "mbStyle": "text", "mbLabels": "none", "mbColored": false,
        "mbIcon": (UserDefaults.standard.object(forKey: "menuBarIcon") as? Bool ?? true) ? "grid" : "none",
        "mbBatteryIcon": true, "mbFixed": true, "mbSmall": false, "win.mbar": 60,
        "bgHex": "1D1316", "tbBackground": "black", "tbBgHex": "1D1316", "bgStrength": 0.7, "cardTransparency": 0.3, "tbCardTransparency": 0.3,
    ]

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: defaults.merging(NetSettings.defaults) { mine, _ in mine }
            .merging(VizSettings.defaults) { mine, _ in mine }
            .merging(CardSettings.defaults) { mine, _ in mine }
            .merging(Look.defaults) { mine, _ in mine }
            .merging(CleaningSettings.defaults) { mine, _ in mine }
            .merging(Soft.defaults) { mine, _ in mine }
            .merging(Studio.defaults) { mine, _ in mine }
            .merging(Studio.defaults2) { mine, _ in mine }
            .merging(Studio.motionDefaults) { mine, _ in mine }
            .merging(TBTheme.defaults) { mine, _ in mine }
            .merging(Detail.defaults) { mine, _ in mine })
    }

    /// Puts every customization back to how Moxa ships.
    /// Also resets Network, Host Dashboard and Visualizer settings (including each style's
    /// own). Your Vibepollo token (in the Keychain) and the hidden checkbox stay as they are.
    static func resetAll() {
        let d = UserDefaults.standard
        for key in defaults.keys { d.removeObject(forKey: key) }
        for key in NetSettings.defaults.keys { d.removeObject(forKey: key) }
        for key in CardSettings.defaults.keys { d.removeObject(forKey: key) }
        for key in CleaningSettings.defaults.keys { d.removeObject(forKey: key) }
        for key in Look.defaults.keys { d.removeObject(forKey: key) }
        for key in Soft.defaults.keys { d.removeObject(forKey: key) }
        for key in d.dictionaryRepresentation().keys where key.hasPrefix("viz.") && key != "viz.enabled" {
            d.removeObject(forKey: key)
        }
    }

    private static var d: UserDefaults { .standard }

    // MARK: Time windows (stored in seconds, used as a number of readings)

    static let windowOptions = [
        WindowChoice(seconds: 30, title: "30 sec"), WindowChoice(seconds: 60, title: "1 min"),
        WindowChoice(seconds: 120, title: "2 min"), WindowChoice(seconds: 300, title: "5 min"),
        WindowChoice(seconds: 600, title: "10 min"),
    ]

    static var updateInterval: TimeInterval {
        let v = d.double(forKey: "updateInterval")
        return v > 0 ? v : 1
    }

    static func samples(forSeconds seconds: Int) -> Int {
        max(10, Int((Double(seconds) / updateInterval).rounded()))
    }

    private static func window(_ key: String) -> Int { samples(forSeconds: max(10, d.integer(forKey: key))) }
    static var statusSamples: Int { window("win.status") }
    static var tbTabSamples: Int { window("win.tbTab") }
    static var tbAllSamples: Int { window("win.tbAll") }
    static var tbCustomSamples: Int { window("win.tbCustom") }
    static var stripSamples: Int { window("win.strip") }
    static var menuSamples: Int { window("win.menu") }
    /// Readings kept in memory: always enough for the longest window, 10 minutes.
    static var historyCap: Int { samples(forSeconds: 600) }

    static func tail(_ values: [Double], _ count: Int) -> [Double] { Array(values.suffix(count)) }

    // MARK: Battery chart length

    static let hourOptions = [6, 12, 24]

    private static func hours(_ key: String) -> Int {
        let h = d.integer(forKey: key)
        return hourOptions.contains(h) ? h : 6
    }
    static var batStatusHours: Int { hours("bat.status") }
    static var batTabHours: Int { hours("bat.tbTab") }
    static var batAllHours: Int { hours("bat.tbAll") }
    static var batStripHours: Int { hours("bat.strip") }

    /// Battery history is kept in 5-minute slots, so one hour is 12 of them.
    static func lastHours(_ buckets: [BatteryBucket], _ hours: Int) -> [BatteryBucket] {
        Array(buckets.suffix(hours * 12))
    }

    // MARK: Look

    static var accentHex: String { d.string(forKey: "accentHex") ?? defaultAccent }
    static var accentNS: NSColor {
        if Look.accentSource == "system" { return .controlAccentColor }
        return NSColor(hex: accentHex) ?? NSColor(hex: defaultAccent) ?? .systemRed
    }
    static var accent: Color { Color(nsColor: accentNS) }
    static var graphStyle: String { d.string(forKey: "graphStyle") ?? "fill" }
    static var glide: Bool { d.bool(forKey: "glide") }
    /// Continuous glide (the default): graphs scroll at a steady pace, one reading per
    /// update, instead of hopping and pausing.
    static var glideContinuous: Bool { d.double(forKey: "glideDuration") <= 0 }
    static var glideDuration: Double {
        let v = d.double(forKey: "glideDuration")
        return v > 0 ? v : updateInterval
    }
    /// Draw graphs as smooth curves through every reading instead of straight segments.
    static var smoothCurves: Bool { d.bool(forKey: "smoothCurves") }
    // Sensors and the slowdown check
    static var sensorsOn: Bool { d.bool(forKey: "sensorsOn") }
    static var tempFahrenheit: Bool { d.string(forKey: "tempUnit") == "F" }
    static var cpuTempHottest: Bool { d.bool(forKey: "cpuTempHottest") }
    static var showGPUTemp: Bool { d.bool(forKey: "showGPUTemp") }
    static var showBatteryTemp: Bool { d.bool(forKey: "showBatteryTemp") }
    static var showPower: Bool { d.bool(forKey: "showPower") }
    static var healthHistoryOn: Bool { d.bool(forKey: "healthHistory") }
    static var slowAppPercent: Double { d.double(forKey: "slowAppPercent") }
    static var slowMemory: Double { d.double(forKey: "slowMemory") }
    static var slowDiskFree: Double { d.double(forKey: "slowDiskFree") }
    static var slowHotCelsius: Double { d.double(forKey: "slowHot") }

    // Cleaning
    static var largeMinBytes: Int64 { Int64(max(50, d.integer(forKey: "largeMinMB"))) * 1_000_000 }
    static var oldAfterDays: Int { max(30, d.integer(forKey: "oldAfterDays")) }
    static var scanLibrary: Bool { d.bool(forKey: "scanLibrary") }
    static var startupShowApple: Bool { d.bool(forKey: "startupShowApple") }
    static var schedCleanOn: Bool { d.bool(forKey: "schedClean") }
    static var schedFrequency: String { d.string(forKey: "schedFrequency") ?? "weekly" }
    static var schedWeekday: Int { min(max(d.integer(forKey: "schedWeekday"), 1), 7) }
    static var schedHour: Int { min(max(d.integer(forKey: "schedHour"), 0), 23) }
    static var schedOnlyPlugged: Bool { d.bool(forKey: "schedOnlyPlugged") }

    static var mbSeparate: Bool { d.bool(forKey: "mbSeparate") }
    /// Show processor cores as one graph with a colored line per core.
    static var coresCombined: Bool { d.bool(forKey: "coresCombined") }

    static let stripOptions = [
        CustomChoice(key: "cpu", title: "Processor"), CustomChoice(key: "cores", title: "All cores (one graph)"),
        CustomChoice(key: "gpu", title: "Graphics"), CustomChoice(key: "mem", title: "Memory"),
        CustomChoice(key: "bat", title: "Battery"), CustomChoice(key: "net", title: "Download"),
        CustomChoice(key: "disk", title: "Disk activity"), CustomChoice(key: "fan", title: "Fans"),
        CustomChoice(key: "ctemp", title: "CPU temperature"), CustomChoice(key: "power", title: "Power use"),
        CustomChoice(key: "ctl", title: "Game controller"), CustomChoice(key: "acc", title: "Bluetooth (lowest)"),
        CustomChoice(key: "data", title: "Data used today"),
        CustomChoice(key: "rating", title: "Stream rating"), CustomChoice(key: "ping", title: "Ping"),
        CustomChoice(key: "jitter", title: "Jitter"), CustomChoice(key: "loss", title: "Packet loss"),
        CustomChoice(key: "wifi", title: "Wi-Fi signal"), CustomChoice(key: "hcpu", title: "Host CPU"),
        CustomChoice(key: "hgpu", title: "Host GPU"), CustomChoice(key: "htemp", title: "Host GPU temperature"),
        CustomChoice(key: "henc", title: "Host encoder"), CustomChoice(key: "hvram", title: "Host video memory"),
    ] + HostDash.barChoices

    // History, Quick Actions, Game Mode
    static var longHistoryOn: Bool { d.bool(forKey: "longHistory") }
    static var dataDaysKept: Int { max(7, d.integer(forKey: "dataDaysKept")) }
    static var dataMonthStart: Int { max(1, d.integer(forKey: "dataMonthStart")) }
    static var dataDaysShown: Int { max(7, d.integer(forKey: "dataDaysShown")) }
    static var gameBoostFans: Bool { d.bool(forKey: "gameBoostFans") }
    static var gameFullFans: Bool { d.bool(forKey: "gameFullFans") }
    static var gameAwake: Bool { d.bool(forKey: "gameAwake") }
    static var gameTouchBar: Bool { d.bool(forKey: "gameTouchBar") }

    /// Master switch for every animation in Moxa.
    static var animationsOn: Bool { d.bool(forKey: "animations") }
    static var cornerRadius: CGFloat { CGFloat(d.double(forKey: "cornerRadius")) }
    static var cardPadding: CGFloat { CGFloat(d.double(forKey: "cardPadding")) }
    static var tbCorner: CGFloat { CGFloat(d.double(forKey: "tbCorner")) }
    static var blackBackground: Bool { d.string(forKey: "background") == "black" }

    // MARK: Stat colors

    /// "accent": everything in the accent color. "level": green → yellow → red as a stat
    /// gets busier. "stat": each stat its own color.
    static var colorMode: String { d.string(forKey: "colorMode") ?? "accent" }

    private static func hexColor(_ key: String) -> NSColor { NSColor(hex: d.string(forKey: key) ?? "") ?? accentNS }

    static func levelNS(_ level: Double) -> NSColor {
        if level >= d.double(forKey: "lvl.highAt") { return hexColor("lvl.high") }
        if level >= d.double(forKey: "lvl.midAt") { return hexColor("lvl.mid") }
        return hexColor("lvl.low")
    }

    /// Color for a stat (cpu, gpu, mem, net, disk, fan). `level` is 0...1 where the stat has
    /// a natural "how busy"; network, disk and fans use the accent color in Level mode.
    static func statNS(_ key: String, level: Double?) -> NSColor {
        switch colorMode {
        case "level": return level.map(levelNS) ?? accentNS
        case "stat": return hexColor("stat.\(key)")
        default: return accentNS
        }
    }

    static func statColor(_ key: String, level: Double?) -> Color { Color(nsColor: statNS(key, level: level)) }

    // MARK: Backgrounds

    static let backgroundOptions = [
        CustomChoice(key: "maroon", title: "Maroon"), CustomChoice(key: "black", title: "Black"),
        CustomChoice(key: "solid", title: "Solid color"), CustomChoice(key: "ember", title: "Ember (animated)"),
        CustomChoice(key: "aurora", title: "Aurora (animated)"), CustomChoice(key: "pulse", title: "Pulse (animated)"),
        CustomChoice(key: "grid", title: "Grid (animated)"), CustomChoice(key: "particles", title: "Particles (animated)"),
    ]
    static var background: String { d.string(forKey: "background") ?? "maroon" }
    static var bgSolidNS: NSColor { NSColor(hex: d.string(forKey: "bgHex") ?? "") ?? .black }
    static var tbBackground: String { d.string(forKey: "tbBackground") ?? "black" }
    /// How strong the animated backgrounds are, 0.1 (subtle) to 0.95 (bold).
    static var bgStrength: Double {
        let v = d.double(forKey: "bgStrength")
        return v > 0 ? v : 0.7
    }
    static let animatedStyles: Set<String> = ["ember", "aurora", "pulse", "grid", "particles"]
    /// How see-through the main window's cards are: 0 = solid, 0.9 = almost clear.
    static var cardTransparency: Double { min(max(d.double(forKey: "cardTransparency"), 0), 0.9) }
    static var tbCardTransparency: Double { min(max(d.double(forKey: "tbCardTransparency"), 0), 0.9) }
    static var tbBgSolidNS: NSColor { NSColor(hex: d.string(forKey: "tbBgHex") ?? "") ?? .black }

    // MARK: Lists

    static func list(_ key: String) -> [String] {
        (d.string(forKey: key) ?? "").split(separator: ",").map(String.init)
    }
    static var tbShowValues: Bool { d.bool(forKey: "tbShowValues") }

    static let tabOptions = [
        CustomChoice(key: "all", title: "Main"), CustomChoice(key: "cpu", title: "CPU"),
        CustomChoice(key: "gpu", title: "GPU"), CustomChoice(key: "mem", title: "Memory"),
        CustomChoice(key: "batt", title: "Battery"), CustomChoice(key: "net", title: "Network"),
        CustomChoice(key: "disk", title: "Disk"), CustomChoice(key: "fans", title: "Fans"),
        CustomChoice(key: "cores", title: "Cores (one graph per core)"),
        CustomChoice(key: "actions", title: "Quick Actions"), CustomChoice(key: "game", title: "Game"),
        CustomChoice(key: "stream", title: "Stream (ping, jitter, loss)"), CustomChoice(key: "wifi", title: "Wi-Fi"),
        CustomChoice(key: "host", title: "Host (your gaming PC)"),
        CustomChoice(key: "custom", title: "Custom (your own graph picks)"),
    ]
    static let allStatOptions = [
        CustomChoice(key: "cpu", title: "Processor"), CustomChoice(key: "gpu", title: "Graphics"),
        CustomChoice(key: "mem", title: "Memory"), CustomChoice(key: "bat", title: "Battery"),
        CustomChoice(key: "net", title: "Network"), CustomChoice(key: "disk", title: "Disk activity"),
        CustomChoice(key: "ctl", title: "Game controller"),
        CustomChoice(key: "acc", title: "Bluetooth & controllers (all, grouped)"),
        CustomChoice(key: "ctemp", title: "CPU temperature"), CustomChoice(key: "power", title: "Power use"),
        CustomChoice(key: "data", title: "Data used today"),
        CustomChoice(key: "cores", title: "All cores (one graph)"),
        CustomChoice(key: "rating", title: "Stream rating"), CustomChoice(key: "ping", title: "Ping"),
        CustomChoice(key: "jitter", title: "Jitter"), CustomChoice(key: "loss", title: "Packet loss"),
        CustomChoice(key: "wifi", title: "Wi-Fi signal"), CustomChoice(key: "hcpu", title: "Host CPU"),
        CustomChoice(key: "hgpu", title: "Host GPU"), CustomChoice(key: "htemp", title: "Host GPU temperature"),
        CustomChoice(key: "henc", title: "Host encoder"), CustomChoice(key: "hvram", title: "Host video memory"),
    ] + HostDash.barChoices
    static let customGraphOptions = allStatOptions + [CustomChoice(key: "fan", title: "Fans")]
    static let menuItemOptions = [
        CustomChoice(key: "cpu", title: "Processor"), CustomChoice(key: "gpu", title: "Graphics"),
        CustomChoice(key: "mem", title: "Memory"), CustomChoice(key: "bat", title: "Battery"),
        CustomChoice(key: "net", title: "Network"), CustomChoice(key: "disk", title: "Disk activity"),
        CustomChoice(key: "fan", title: "Fans"), CustomChoice(key: "temp", title: "Thermal"),
        CustomChoice(key: "ctl", title: "Game controller"), CustomChoice(key: "acc", title: "Bluetooth & controllers (lowest)"),
        CustomChoice(key: "ctemp", title: "CPU temperature"), CustomChoice(key: "gtemp", title: "GPU temperature"),
        CustomChoice(key: "power", title: "Power use"), CustomChoice(key: "data", title: "Data used today"),
        CustomChoice(key: "cores", title: "All cores (one graph)"),
        CustomChoice(key: "rating", title: "Stream rating"), CustomChoice(key: "ping", title: "Ping"),
        CustomChoice(key: "jitter", title: "Jitter"), CustomChoice(key: "loss", title: "Packet loss"),
        CustomChoice(key: "wifi", title: "Wi-Fi signal"), CustomChoice(key: "hcpu", title: "Host CPU"),
        CustomChoice(key: "hgpu", title: "Host GPU"), CustomChoice(key: "htemp", title: "Host GPU temperature"),
        CustomChoice(key: "henc", title: "Host encoder"), CustomChoice(key: "hvram", title: "Host video memory"),
    ] + HostDash.barChoices
    static let menuRowOptions = [
        CustomChoice(key: "cpu", title: "Processor"), CustomChoice(key: "gpu", title: "Graphics"),
        CustomChoice(key: "mem", title: "Memory"), CustomChoice(key: "bat", title: "Battery"),
        CustomChoice(key: "bt", title: "Bluetooth batteries"), CustomChoice(key: "thermal", title: "Thermal pressure"),
        CustomChoice(key: "net", title: "Network"), CustomChoice(key: "disk", title: "Startup disk"),
        CustomChoice(key: "fans", title: "Fans"), CustomChoice(key: "temps", title: "Temperatures & power"),
        CustomChoice(key: "game", title: "Game Mode switch"),
        CustomChoice(key: "cleanmode", title: "Cleaning Mode button"),
        CustomChoice(key: "cores", title: "All cores (one graph)"),
        CustomChoice(key: "stream", title: "Stream Check"), CustomChoice(key: "wifi", title: "Wi-Fi"),
        CustomChoice(key: "host", title: "Host (your gaming PC)"),
    ]
}

extension NSColor {
    convenience init?(hex: String) {
        let s = hex.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((v >> 16) & 0xFF) / 255,
                  green: CGFloat((v >> 8) & 0xFF) / 255,
                  blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }

    var hexString: String {
        let c = usingColorSpace(.sRGB) ?? self
        return String(format: "%02X%02X%02X",
                      Int((c.redComponent * 255).rounded()),
                      Int((c.greenComponent * 255).rounded()),
                      Int((c.blueComponent * 255).rounded()))
    }
}

// MARK: - Reorderable checklist

/// Tick items to show them; use the arrows to change the order of the ticked ones.
struct OrderedToggleList: View {
    @Binding var raw: String
    let options: [CustomChoice]
    var minimum = 1
    /// Ticking one more than this drops the first ticked item.
    var maximum = 99
    /// Long lists start closed, so a settings page builds a few rows instead of hundreds.
    @Local private var open = false

    private var enabled: [String] {
        let valid = Set(options.map { $0.key })
        var seen = Set<String>()
        return raw.split(separator: ",").map(String.init).filter { valid.contains($0) && seen.insert($0).inserted }
    }

    var body: some View {
        let ticked = enabled                       // worked out once, not once per row
        let long = options.count > 12
        VStack(alignment: .leading, spacing: 3) {
            if long {
                Button { withAnimation(Motion.quick) { open.toggle() } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: open ? "chevron.down" : "chevron.right").frame(width: 12)
                        Text("\(ticked.count) of \(options.count) shown")
                        Spacer()
                        Text(open ? "Hide list" : "Choose…").foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if !open {
                    let titles = Dictionary(options.map { ($0.key, $0.title) }, uniquingKeysWith: { first, _ in first })
                    Text(ticked.map { titles[$0] ?? $0 }.joined(separator: ", "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            if !long || open { rows(ticked) }
        }
    }

    private func rows(_ ticked: [String]) -> some View {
        let on = Set(ticked)
        let titles = Dictionary(options.map { ($0.key, $0.title) }, uniquingKeysWith: { first, _ in first })
        let place = Dictionary(ticked.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
        let ordered = ticked + options.map { $0.key }.filter { !on.contains($0) }
        return ForEach(ordered, id: \.self) { key in
            HStack(spacing: 8) {
                Toggle(titles[key] ?? key, isOn: Binding(get: { on.contains(key) },
                                                         set: { value in setEnabled(key, value) }))
                    .toggleStyle(.checkbox)
                Spacer()
                Button { move(key, by: -1) } label: { Image(systemName: "chevron.up") }
                    .buttonStyle(.borderless)
                    .disabled((place[key] ?? 0) < 1)
                Button { move(key, by: 1) } label: { Image(systemName: "chevron.down") }
                    .buttonStyle(.borderless)
                    .disabled(place[key].map { $0 >= ticked.count - 1 } ?? true)
            }
        }
    }

    private func setEnabled(_ key: String, _ on: Bool) {
        var list = enabled.filter { $0 != key }
        if on {
            list.append(key)
            if list.count > maximum { list.removeFirst() }
        }
        guard list.count >= minimum else { return }
        raw = list.joined(separator: ",")
    }

    private func canMove(_ key: String, by step: Int) -> Bool {
        guard let i = enabled.firstIndex(of: key) else { return false }
        return enabled.indices.contains(i + step)
    }

    private func move(_ key: String, by step: Int) {
        var list = enabled
        guard let i = list.firstIndex(of: key), list.indices.contains(i + step) else { return }
        list.swapAt(i, i + step)
        withAnimation(Motion.spring) { raw = list.joined(separator: ",") }
    }
}

// MARK: - Settings: Customize tab

struct CustomizeView: View {
    var page: SettingsPage = .graphs
    @AppStorage("win.status") private var winStatus = 600
    @AppStorage("win.tbTab") private var winTbTab = 600
    @AppStorage("win.tbAll") private var winTbAll = 120
    @AppStorage("win.tbCustom") private var winTbCustom = 300
    @AppStorage("win.strip") private var winStrip = 30
    @AppStorage("win.menu") private var winMenu = 60
    @AppStorage("updateInterval") private var updateInterval = 1.0
    @AppStorage("bat.status") private var batStatus = 6
    @AppStorage("bat.tbTab") private var batTbTab = 24
    @AppStorage("bat.tbAll") private var batTbAll = 6
    @AppStorage("bat.strip") private var batStrip = 6
    @AppStorage("accentHex") private var accentHex = Custom.defaultAccent
    @AppStorage("graphStyle") private var graphStyle = "fill"
    @AppStorage("glide") private var glide = true
    @AppStorage("glideDuration") private var glideDuration = 0.0
    @AppStorage("smoothCurves") private var smoothCurves = true
    @AppStorage("animations") private var animations = true
    @AppStorage("sensorsOn") private var sensorsOn = true
    @AppStorage("tempUnit") private var tempUnit = "C"
    @AppStorage("cpuTempHottest") private var cpuTempHottest = false
    @AppStorage("showGPUTemp") private var showGPUTemp = true
    @AppStorage("showBatteryTemp") private var showBatteryTemp = true
    @AppStorage("showPower") private var showPower = true
    @AppStorage("healthHistory") private var healthHistory = true
    @AppStorage("slowAppPercent") private var slowAppPercent = 80.0
    @AppStorage("slowMemory") private var slowMemory = 0.85
    @AppStorage("slowDiskFree") private var slowDiskFree = 0.1
    @AppStorage("slowHot") private var slowHot = 90.0
    @AppStorage("longHistory") private var longHistory = true
    @AppStorage("dataDaysKept") private var dataDaysKept = 60
    @AppStorage("dataMonthStart") private var dataMonthStart = 1
    @AppStorage("dataDaysShown") private var dataDaysShown = 14
    @AppStorage("tbActions") private var tbActions = "dark,mute,awake,display,lock,shot,wifi,game,cleanmode"
    @AppStorage("tbGameCards") private var tbGameCards = "cpu,gpu,ctemp,ctl,fan"
    @AppStorage("gameBoostFans") private var gameBoostFans = true
    @AppStorage("gameFullFans") private var gameFullFans = false
    @AppStorage("gameAwake") private var gameAwake = true
    @AppStorage("gameTouchBar") private var gameTouchBar = true
    @ObservedObject private var game = GameMode.shared
    @ObservedObject private var scheduler = CleanScheduler.shared
    @AppStorage("largeMinMB") private var largeMinMB = 250
    @AppStorage("oldAfterDays") private var oldAfterDays = 180
    @AppStorage("scanLibrary") private var scanLibrary = false
    @AppStorage("excludedFolders") private var excludedFolders = ""
    @AppStorage("startupShowApple") private var startupShowApple = false
    @AppStorage("schedClean") private var schedClean = false
    @AppStorage("schedFrequency") private var schedFrequency = "weekly"
    @AppStorage("schedWeekday") private var schedWeekday = 1
    @AppStorage("schedHour") private var schedHour = 3
    @AppStorage("schedOnlyPlugged") private var schedOnlyPlugged = true
    @AppStorage("schedAutoYes") private var schedAutoYes = false
    @AppStorage("mbSeparate") private var mbSeparate = false
    @AppStorage("viz.enabled") private var vizEnabled = false
    @AppStorage("soft") private var softOn = false
    @AppStorage("glass") private var glassOn = false
    @AppStorage("coresCombined") private var coresCombined = false
    @AppStorage("coreColors") private var coreColors = "rainbow"
    @AppStorage("cs.layout") private var csLayout = "stacked"
    @AppStorage("cs.style") private var csStyle = "graph"
    @AppStorage("cs.labels") private var csLabels = "letters"
    @AppStorage("cs.colored") private var csColored = false
    @AppStorage("cs.bg") private var csBg = "accent"
    @AppStorage("cs.bgHex") private var csBgHex = "3A0A12"
    @AppStorage("cs.width") private var csWidth = "regular"
    @AppStorage("cs.small") private var csSmall = false
    @AppStorage("cs.tap") private var csTap = "bar"
    @AppStorage("lightBarMode") private var lightBarMode = "off"
    @AppStorage("lightBarHex") private var lightBarHex = "E0243F"
    @AppStorage("lightBarBrightness") private var lightBarBrightness = 0.6
    @AppStorage("cornerRadius") private var cornerRadius = 12.0
    @AppStorage("cardPadding") private var cardPadding = 12.0
    @AppStorage("tbCorner") private var tbCorner = 6.0
    @AppStorage("background") private var background = "maroon"
    @AppStorage("tbTabs") private var tbTabs = "all,cpu,gpu,mem,batt,net,disk,fans"
    @AppStorage("tbAllStats") private var tbAllStats = "cpu,gpu,mem,bat,net"
    @AppStorage("tbCustomGraphs") private var tbCustomGraphs = "cpu,gpu,net"
    @AppStorage("tbShowValues") private var tbShowValues = true
    @AppStorage("menuRows") private var menuRows = "cpu,gpu,mem,bat,bt,thermal,net,disk,fans,cleanmode"
    @AppStorage("colorMode") private var colorMode = "accent"
    @AppStorage("lvl.low") private var lvlLow = "30D158"
    @AppStorage("lvl.mid") private var lvlMid = "FFD60A"
    @AppStorage("lvl.high") private var lvlHigh = "FF453A"
    @AppStorage("lvl.midAt") private var lvlMidAt = 0.5
    @AppStorage("lvl.highAt") private var lvlHighAt = 0.8
    @AppStorage("stat.cpu") private var statCPU = "E0243F"
    @AppStorage("stat.gpu") private var statGPU = "BF5AF2"
    @AppStorage("stat.mem") private var statMem = "0A84FF"
    @AppStorage("stat.net") private var statNet = "64D2FF"
    @AppStorage("stat.disk") private var statDisk = "FF9F0A"
    @AppStorage("stat.fan") private var statFan = "30D158"
    @AppStorage("bgHex") private var bgHex = "1D1316"
    @AppStorage("tbBackground") private var tbBackground = "black"
    @AppStorage("tbBgHex") private var tbBgHex = "1D1316"
    @AppStorage("bgStrength") private var bgStrength = 0.7
    @AppStorage("mbItems") private var mbItems = "cpu"
    @AppStorage("mbStyle") private var mbStyle = "text"
    @AppStorage("mbLabels") private var mbLabels = "none"
    @AppStorage("mbColored") private var mbColored = false
    @AppStorage("mbIcon") private var mbIcon = "grid"
    @AppStorage("mbBatteryIcon") private var mbBatteryIcon = true
    @AppStorage("mbFixed") private var mbFixed = true
    @AppStorage("mbSmall") private var mbSmall = false
    @AppStorage("win.mbar") private var winMbar = 60
    @AppStorage("cardTransparency") private var cardTransparency = 0.3
    @AppStorage("tbCardTransparency") private var tbCardTransparency = 0.3

    /// A color picker bound to a stored hex string.
    private func hex(_ value: Binding<String>) -> Binding<Color> {
        Binding(get: { Color(nsColor: NSColor(hex: value.wrappedValue) ?? .systemRed) },
                set: { value.wrappedValue = NSColor($0).hexString })
    }

    private func colorRow(_ title: String, _ value: Binding<String>) -> some View {
        ColorPicker(title, selection: hex(value), supportsOpacity: false)
    }

    private func percentSlider(_ title: String, _ value: Binding<Double>) -> some View {
        HStack {
            Text(title)
            Slider(value: value, in: 0.1...0.95, step: 0.05)
            Text("\(Int((value.wrappedValue * 100).rounded()))%").monospacedDigit().frame(width: 36, alignment: .trailing)
        }
    }

    private func backgroundPicker(_ title: String, _ value: Binding<String>) -> some View {
        Picker(title, selection: value) {
            ForEach(Custom.backgroundOptions) { Text($0.title).tag($0.key) }
        }
    }

    private var accent: Binding<Color> {
        Binding(get: { Color(nsColor: NSColor(hex: accentHex) ?? .systemRed) },
                set: { accentHex = NSColor($0).hexString })
    }

    private func windowPicker(_ title: String, _ value: Binding<Int>) -> some View {
        Picker(title, selection: value) {
            ForEach(Custom.windowOptions) { Text($0.title).tag($0.seconds) }
        }
    }

    private func hourPicker(_ title: String, _ value: Binding<Int>) -> some View {
        Picker(title, selection: value) {
            ForEach(Custom.hourOptions, id: \.self) { Text("\($0) hours").tag($0) }
        }
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack {
            Text(title)
            Slider(value: value, in: range, step: 1)
            Text("\(Int(value.wrappedValue))").monospacedDigit().frame(width: 24, alignment: .trailing)
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.callout.weight(.semibold)).padding(.top, 4)
    }

    var body: some View {
        Group {
            switch page {
            case .menuBar:
                Section {
                    OrderedToggleList(raw: $mbItems, options: Custom.menuItemOptions, minimum: 0)
                    Toggle("Separate item for each stat", isOn: $mbSeparate)
                } header: {
                    Text("In the menu bar")
                } footer: {
                    Text(mbSeparate
                         ? "Each stat is its own item. ⌘-drag them in the menu bar to rearrange; the icon still opens the panel."
                         : "Tick what to show; use the arrows to set the order.")
                }
                Section("How it looks") {
                    Picker("Style", selection: $mbStyle) {
                        Text("Text").tag("text")
                        Text("Text + graph").tag("textGraph")
                        Text("Graph only").tag("graph")
                        Text("Bars").tag("bars")
                        Text("Stacked (two lines)").tag("stacked")
                    }
                    Picker("Labels", selection: $mbLabels) {
                        Text("None").tag("none")
                        Text("Short").tag("short")
                        Text("Full").tag("full")
                    }
                    .pickerStyle(.segmented)
                    Picker("Colors", selection: $mbColored) {
                        Text("Match menu bar").tag(false)
                        Text("Stat colors").tag(true)
                    }
                    .pickerStyle(.segmented)
                    Picker("Icon", selection: $mbIcon) {
                        Text("None").tag("none")
                        Text("Grid").tag("grid")
                        Text("Gauge").tag("gauge")
                        Text("Bolt").tag("bolt")
                        Text("Moxa app icon").tag("app")
                    }
                    Picker("Text size", selection: $mbSmall) {
                        Text("Regular").tag(false)
                        Text("Small").tag(true)
                    }
                    .pickerStyle(.segmented)
                    Toggle("Show batteries as a battery icon", isOn: $mbBatteryIcon)
                    Toggle("Fixed width (no jiggling)", isOn: $mbFixed)
                    windowPicker("Graph time window", $winMbar)
                }
                Section {
                    OrderedToggleList(raw: $menuRows, options: Custom.menuRowOptions)
                    windowPicker("Graph time window", $winMenu)
                } header: {
                    Text("Panel")
                } footer: {
                    Text("What appears when you click Moxa in the menu bar.")
                }

            case .touchBar:
                TouchBarThemeSection()
                if vizEnabled { VizSettingsSections() }
                Section {
                    OrderedToggleList(raw: $tbTabs, options: Custom.tabOptions)
                } header: {
                    Text("Tabs")
                } footer: {
                    Text("Tabs you can pick with the selector button on the Touch Bar.")
                }
                Section("Main tab") {
                    OrderedToggleList(raw: $tbAllStats, options: Custom.allStatOptions)
                }
                Section {
                    OrderedToggleList(raw: $tbCustomGraphs, options: Custom.customGraphOptions)
                } header: {
                    Text("Custom tab")
                } footer: {
                    Text("Shows when Custom is ticked in Tabs.")
                }
                Section {
                    Picker("Layout", selection: $csLayout) {
                        Text("Stacked rows").tag("stacked")
                        Text("One line").tag("line")
                    }
                    .pickerStyle(.segmented)
                    Picker("Show", selection: $csStyle) {
                        Text("Graph + value").tag("graph")
                        Text("Graph only").tag("graphOnly")
                        Text("Bar + value").tag("bar")
                        Text("Value only").tag("value")
                    }
                    Picker("Labels", selection: $csLabels) {
                        Text("Letters").tag("letters")
                        Text("Names").tag("short")
                        Text("None").tag("none")
                    }
                    .pickerStyle(.segmented)
                    Picker("Graph colors", selection: $csColored) {
                        Text("White").tag(false)
                        Text("Stat colors").tag(true)
                    }
                    .pickerStyle(.segmented)
                    Picker("Button color", selection: $csBg) {
                        Text("Accent").tag("accent")
                        Text("Custom").tag("custom")
                        Text("None").tag("none")
                    }
                    .pickerStyle(.segmented)
                    if csBg == "custom" { colorRow("Button color", $csBgHex) }
                    Picker("Width", selection: $csWidth) {
                        Text("Compact").tag("compact")
                        Text("Regular").tag("regular")
                        Text("Wide").tag("wide")
                    }
                    .pickerStyle(.segmented)
                    Picker("Text size", selection: $csSmall) {
                        Text("Regular").tag(false)
                        Text("Small").tag(true)
                    }
                    .pickerStyle(.segmented)
                    Picker("Tapping it", selection: $csTap) {
                        Text("Opens the stats bar").tag("bar")
                        Text("Opens the Main tab").tag("main")
                        Text("Opens Quick Actions").tag("actions")
                        Text("Opens the Moxa window").tag("window")
                        Text("Turns Game Mode on/off").tag("game")
                    }
                } header: {
                    Text("Control Strip button look")
                } footer: {
                    Text("Choose its stats in the Control Strip button section above.")
                }
                Section {
                    OrderedToggleList(raw: $tbActions, options: QuickActions.options)
                } header: {
                    Text("Quick Actions tab")
                } footer: {
                    Text("Buttons on the Quick Actions tab. Dark mode and Empty Trash ask for permission the first time.")
                }
                Section("Look") {
                    Toggle("Show values under labels", isOn: $tbShowValues)
                    backgroundPicker("Background", $tbBackground)
                    if tbBackground == "solid" { colorRow("Background color", $tbBgHex) }
                    slider("Corners", $tbCorner, 2...13)
                    HStack {
                        Text("Card transparency")
                        Slider(value: $tbCardTransparency, in: 0...0.9, step: 0.05)
                        Text("\(Int((tbCardTransparency * 100).rounded()))%")
                            .monospacedDigit().frame(width: 36, alignment: .trailing)
                    }
                }
                Section("Graph time windows") {
                    windowPicker("Tabs", $winTbTab)
                    windowPicker("Main tab", $winTbAll)
                    windowPicker("Custom tab", $winTbCustom)
                    windowPicker("Control Strip button", $winStrip)
                }

            case .graphs:
                Section("Style") {
                    Picker("Graph style", selection: $graphStyle) {
                        Text("Line").tag("line")
                        Text("Line + fill").tag("fill")
                        Text("Bars").tag("bars")
                        Text("Capsules").tag("capsules")
                        Text("Ticks").tag("ticks")
                    }
                    .pickerStyle(.segmented)
                    Toggle("Smooth curves", isOn: $smoothCurves)
                }
                Section {
                    Picker("Processor cores", selection: $coresCombined) {
                        Text("Separate graphs").tag(false)
                        Text("One graph").tag(true)
                    }
                    .pickerStyle(.segmented)
                    Picker("Core colors", selection: $coreColors) {
                        Text("Rainbow").tag("rainbow")
                        Text("Accent shades").tag("accent")
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Cores")
                } footer: {
                    Text("One graph draws every core as its own colored line: on the Status page, the Touch Bar Cores tab, and anywhere you pick All cores.")
                }
                Section {
                    Toggle("Glide to new readings", isOn: $glide)
                    Picker("Glide", selection: $glideDuration) {
                        Text("Continuous").tag(0.0)
                        Text("Quick").tag(0.4)
                        Text("Normal").tag(0.9)
                        Text("Slow").tag(1.5)
                    }
                    .pickerStyle(.segmented)
                    .disabled(!glide)
                } header: {
                    Text("Motion")
                } footer: {
                    Text("Continuous scrolls at a steady pace. Curves still pass through every reading, so no data is lost.")
                }
                Section("Readings") {
                    windowPicker("Status page time window", $winStatus)
                    Picker("Take a reading every", selection: $updateInterval) {
                        Text("½ second").tag(0.5)
                        Text("1 second").tag(1.0)
                        Text("2 seconds").tag(2.0)
                    }
                }

            case .colors:
                Section("Accent") {
                    HStack {
                        ColorPicker("Accent color", selection: accent, supportsOpacity: false)
                        Button("Crimson") { accentHex = Custom.defaultAccent }
                            .disabled(accentHex == Custom.defaultAccent)
                    }
                }
                Section {
                    Picker("Color stats by", selection: $colorMode) {
                        Text("Accent").tag("accent")
                        Text("Level").tag("level")
                        Text("Stat").tag("stat")
                    }
                    .pickerStyle(.segmented)
                    if colorMode == "level" {
                        colorRow("Normal", $lvlLow)
                        colorRow("Busy", $lvlMid)
                        colorRow("Very busy", $lvlHigh)
                        percentSlider("Busy from", $lvlMidAt)
                        percentSlider("Very busy from", $lvlHighAt)
                    } else if colorMode == "stat" {
                        colorRow("Processor", $statCPU)
                        colorRow("Graphics", $statGPU)
                        colorRow("Memory", $statMem)
                        colorRow("Network", $statNet)
                        colorRow("Disk", $statDisk)
                        colorRow("Fans", $statFan)
                    }
                } header: {
                    Text("Graphs and bars")
                } footer: {
                    Text(colorMode == "level"
                         ? "Processor, graphics and memory change color as they get busier. Batteries always use green / yellow / orange."
                         : colorMode == "stat" ? "Each stat gets its own color. Batteries always use green / yellow / orange."
                         : "Everything uses your accent color. Batteries always use green / yellow / orange.")
                }

            case .appearance:
                CardsLayoutSettings()
                Section {
                    Toggle("Animations", isOn: $animations)
                } footer: {
                    Text("Turns off graph glides, animated backgrounds and transitions everywhere in Moxa.")
                }
                Section("Background") {
                    backgroundPicker("Background", $background)
                    if background == "solid" { colorRow("Background color", $bgHex) }
                    percentSlider("Animation strength", $bgStrength)
                        .disabled(!animations)
                }
                Section("Cards") {
                    slider("Corners", $cornerRadius, 4...20)
                    slider("Padding", $cardPadding, 6...20)
                    HStack {
                        Text("Transparency")
                        Slider(value: $cardTransparency, in: 0...0.9, step: 0.05)
                        Text("\(Int((cardTransparency * 100).rounded()))%")
                            .monospacedDigit().frame(width: 36, alignment: .trailing)
                    }
                }

            case .battery:
                Section {
                    hourPicker("Status page", $batStatus)
                    hourPicker("Touch Bar Battery tab", $batTbTab)
                    hourPicker("Touch Bar Main and Custom tabs", $batTbAll)
                    hourPicker("Control Strip button", $batStrip)
                } header: {
                    Text("Battery history shown")
                }
                Section {
                    Toggle("Record battery health once a day", isOn: $healthHistory)
                    Button("Clear Health History", role: .destructive) { HealthHistory.shared.clear() }
                } header: {
                    Text("Health over time")
                } footer: {
                    Text("Shown in the Battery Health card on the Status page, so you can see wear over months.")
                }

            case .sensors:
                Section {
                    Toggle("Read temperatures and power", isOn: $sensorsOn)
                    Picker("Units", selection: $tempUnit) {
                        Text("°C").tag("C")
                        Text("°F").tag("F")
                    }
                    .pickerStyle(.segmented)
                    Picker("CPU temperature", selection: $cpuTempHottest) {
                        Text("Average").tag(false)
                        Text("Hottest").tag(true)
                    }
                    .pickerStyle(.segmented)
                    Toggle("Show GPU temperature", isOn: $showGPUTemp)
                    Toggle("Show battery temperature", isOn: $showBatteryTemp)
                    Toggle("Show power use and charger", isOn: $showPower)
                } header: {
                    Text("Temperatures & power")
                } footer: {
                    Text("Read from your Mac's hardware sensors. Some Macs don't report every reading.")
                }
                Section {
                    HStack {
                        Text("App counts as busy above")
                        Slider(value: $slowAppPercent, in: 25...200, step: 5)
                        Text("\(Int(slowAppPercent))%").monospacedDigit().frame(width: 44, alignment: .trailing)
                    }
                    percentSlider("Memory warning above", $slowMemory)
                    percentSlider("Low disk below", $slowDiskFree)
                    HStack {
                        Text("Hot above")
                        Slider(value: $slowHot, in: 70...100, step: 1)
                        Text(formatTemp(slowHot)).monospacedDigit().frame(width: 52, alignment: .trailing)
                    }
                } header: {
                    Text("What's slowing me down?")
                } footer: {
                    Text("When the check on the Status page points something out. Busy is percent of one processor core.")
                }

            case .history:
                Section {
                    Toggle("Record long-term history", isOn: $longHistory)
                    Picker("Keep daily data totals for", selection: $dataDaysKept) {
                        Text("30 days").tag(30)
                        Text("60 days").tag(60)
                        Text("90 days").tag(90)
                    }
                    Picker("Data Usage card shows", selection: $dataDaysShown) {
                        Text("7 days").tag(7)
                        Text("14 days").tag(14)
                        Text("30 days").tag(30)
                    }
                    Stepper("Data month starts on day \(dataMonthStart)", value: $dataMonthStart, in: 1...28)
                } header: {
                    Text("History & data")
                } footer: {
                    Text("Saves 5-minute averages for 7 days, and how much data you use each day. Set the month start to match your data plan.")
                }
                Section {
                    Button("Clear History", role: .destructive) { LongHistory.shared.clear() }
                }

            case .game:
                Section {
                    Toggle("Game Mode", isOn: Binding(get: { game.active }, set: { game.set($0) }))
                } footer: {
                    Text("Also on the Touch Bar Quick Actions tab, the menu bar panel, and a shortcut.")
                }
                Section("When Game Mode turns on") {
                    Toggle("Boost the fans", isOn: $gameBoostFans)
                    Picker("Fan speed", selection: $gameFullFans) {
                        Text("Boost").tag(false)
                        Text("Full").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .disabled(!gameBoostFans)
                    Toggle("Keep the Mac and display awake", isOn: $gameAwake)
                    Toggle("Show the Game tab on the Touch Bar", isOn: $gameTouchBar)
                }
                Section {
                    OrderedToggleList(raw: $tbGameCards, options: Custom.customGraphOptions)
                } header: {
                    Text("Game tab cards")
                }
                Section {
                    Picker("Light bar", selection: $lightBarMode) {
                        Text("Leave alone").tag("off")
                        Text("Battery color").tag("battery")
                        Text("Pick a color").tag("color")
                    }
                    .pickerStyle(.segmented)
                    if lightBarMode == "color" { colorRow("Color", $lightBarHex) }
                    percentSlider("Brightness", $lightBarBrightness)
                        .disabled(lightBarMode == "off")
                } header: {
                    Text("PS4 controller light bar")
                } footer: {
                    Text("Battery color turns the light green, yellow or orange as it runs down. Works with DualShock 4 controllers.")
                }

            case .cleaning:
                CleaningModeSettings()
                Section {
                    Toggle("Clean automatically", isOn: $schedClean)
                    Picker("How often", selection: $schedFrequency) {
                        Text("Daily").tag("daily")
                        Text("Weekly").tag("weekly")
                        Text("Monthly").tag("monthly")
                    }
                    .pickerStyle(.segmented)
                    if schedFrequency == "weekly" {
                        Picker("Day", selection: $schedWeekday) {
                            ForEach(1...7, id: \.self) { Text(Calendar.current.weekdaySymbols[$0 - 1]).tag($0) }
                        }
                    }
                    Picker("Time", selection: $schedHour) {
                        ForEach(0..<24, id: \.self) { h in
                            Text(Calendar.current.date(bySettingHour: h, minute: 0, second: 0, of: Date())
                                .map { $0.formatted(date: .omitted, time: .shortened) } ?? "\(h):00").tag(h)
                        }
                    }
                    Toggle("Only when plugged in", isOn: $schedOnlyPlugged)
                    Toggle("Answer yes to the cleanup tool's questions", isOn: $schedAutoYes)
                    HStack {
                        if let next = scheduler.nextRun {
                            Text("Next: " + next.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if scheduler.running { ProgressView().controlSize(.small) }
                        Button("Clean Now") { scheduler.runNow() }.disabled(scheduler.running)
                    }
                } header: {
                    Text("Scheduled clean")
                } footer: {
                    Text("Runs the same cleanup as the Clean tab, skipping anything that needs your password. If your Mac is asleep at that time, it runs when it wakes.")
                }
                if !scheduler.log.isEmpty {
                    Section("Recent automatic cleans") {
                        ForEach(scheduler.log.prefix(5)) { run in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Date(timeIntervalSince1970: run.date).formatted(date: .abbreviated, time: .shortened))
                                    .font(.callout.weight(.medium))
                                Text(run.summary).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                    }
                }
                Section {
                    Picker("Large means at least", selection: $largeMinMB) {
                        Text("50 MB").tag(50)
                        Text("100 MB").tag(100)
                        Text("250 MB").tag(250)
                        Text("500 MB").tag(500)
                        Text("1 GB").tag(1000)
                        Text("5 GB").tag(5000)
                    }
                    Picker("Old means not opened for", selection: $oldAfterDays) {
                        Text("3 months").tag(90)
                        Text("6 months").tag(180)
                        Text("1 year").tag(365)
                        Text("2 years").tag(730)
                    }
                    Toggle("Include the Library folder", isOn: $scanLibrary)
                    ForEach(excludedFolders.split(separator: ",").map(String.init), id: \.self) { folder in
                        HStack {
                            Image(systemName: "folder").foregroundStyle(.secondary)
                            Text(folder.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~"))
                                .lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Button("Remove") {
                                excludedFolders = excludedFolders.split(separator: ",").map(String.init)
                                    .filter { $0 != folder }.joined(separator: ",")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    Button("Skip a Folder…") {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        panel.allowsMultipleSelection = true
                        if panel.runModal() == .OK {
                            let list = excludedFolders.split(separator: ",").map(String.init) + panel.urls.map { $0.path }
                            excludedFolders = Array(Set(list)).sorted().joined(separator: ",")
                        }
                    }
                } header: {
                    Text("Large & old files")
                } footer: {
                    Text("Used by the Large Files tab. Skipped folders aren't scanned.")
                }
                Section {
                    Toggle("Show Apple's own items", isOn: $startupShowApple)
                } header: {
                    Text("Startup tab")
                }

            case .themes:
                AppearanceSettings()
                if softOn && !glassOn { SoftSettings() }
                StudioEditor()
                ThemesSection()

            case .network:
                NetworkSettingsSections()

            case .host:
                HostDashSettings()

            case .shortcuts:
                Section {
                    ForEach(HotKeys.actions) { ShortcutRow(action: $0) }
                } header: {
                    Text("Keyboard shortcuts")
                } footer: {
                    Text("Work from any app. Pick Off to turn one off.")
                }

            case .advanced:
                Section {
                    Button("Reset All Customizations", role: .destructive) {
                        Custom.resetAll()
                        Look.apply()
                        TouchBarController.shared.reloadBar()
                        NetworkMonitor.shared.restart()
                    }
                } header: {
                    Text("Reset")
                } footer: {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Puts every look, color, graph, Touch Bar and menu bar choice back to how Moxa ships.")
                    Button("Copy Freeze Report (\(Perf.count))") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(Perf.report, forType: .string)
                    }
                    .buttonStyle(.link).font(.caption)
                    .help("Moxa notes each time it gets stuck for a moment and what it was doing. Paste this when reporting a freeze.")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        // The open space below the last card, where the checkbox wanders.
                        CreepySpot()
                    }
                }

            default:
                EmptyView()
            }
        }
        .onChange(of: tbTabs) { touchBarChanged() }
        .onChange(of: tbAllStats) { touchBarChanged() }
        .onChange(of: tbCustomGraphs) { touchBarChanged() }
        .onChange(of: tbCorner) { touchBarChanged() }
        .onChange(of: tbShowValues) { touchBarChanged() }
        .onChange(of: accentHex) { touchBarChanged() }
        .onChange(of: tbBackground) { touchBarChanged() }
        .onChange(of: tbBgHex) { touchBarChanged() }
        .onChange(of: bgStrength) { touchBarChanged() }
        .onChange(of: tbCardTransparency) { touchBarChanged() }
        .onChange(of: animations) { touchBarChanged() }
        .onChange(of: tbActions) { touchBarChanged() }
        .onChange(of: tbGameCards) { touchBarChanged() }
        .onChange(of: mbSeparate) { SeparateMenuBarItems.shared.refresh() }
        .onChange(of: csLayout) { TouchBarController.shared.rebuildStrip() }
        .onChange(of: csStyle) { TouchBarController.shared.rebuildStrip() }
        .onChange(of: csLabels) { TouchBarController.shared.rebuildStrip() }
        .onChange(of: csColored) { TouchBarController.shared.rebuildStrip() }
        .onChange(of: csBg) { TouchBarController.shared.rebuildStrip() }
        .onChange(of: csBgHex) { TouchBarController.shared.rebuildStrip() }
        .onChange(of: csWidth) { TouchBarController.shared.rebuildStrip() }
        .onChange(of: csSmall) { TouchBarController.shared.rebuildStrip() }
        .onChange(of: coresCombined) { touchBarChanged() }
        .onChange(of: mbItems) { SeparateMenuBarItems.shared.refresh() }
        .onChange(of: lightBarMode) { DS4Reader.shared.applyLightBar() }
        .onChange(of: lightBarHex) { DS4Reader.shared.applyLightBar() }
        .onChange(of: lightBarBrightness) { DS4Reader.shared.applyLightBar() }
    }

    private func touchBarChanged() { TouchBarController.shared.reloadBar() }
}

enum SettingsPage: String, CaseIterable, Identifiable {
    case general, network, host, menuBar, touchBar, graphs, colors, appearance, themes, battery, sensors, history, cleaning, game,
         shortcuts, fans, advanced
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .network: return "Network"
        case .host: return "Host Dashboard"
        case .menuBar: return "Menu Bar"
        case .touchBar: return "Touch Bar"
        case .graphs: return "Graphs"
        case .colors: return "Colors"
        case .appearance: return "Appearance"
        case .themes: return "Themes"
        case .battery: return "Battery"
        case .sensors: return "Sensors"
        case .history: return "History"
        case .cleaning: return "Cleaning"
        case .game: return "Game Mode"
        case .shortcuts: return "Shortcuts"
        case .fans: return "Fans"
        case .advanced: return "Advanced"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .network: return "network"
        case .host: return "gauge.with.dots.needle.33percent"
        case .menuBar: return "menubar.rectangle"
        case .touchBar: return "rectangle.and.hand.point.up.left"
        case .graphs: return "chart.xyaxis.line"
        case .colors: return "paintpalette"
        case .appearance: return "sparkles"
        case .themes: return "swatchpalette"
        case .battery: return "battery.75percent"
        case .sensors: return "thermometer.medium"
        case .history: return "clock.arrow.circlepath"
        case .cleaning: return "sparkles"
        case .game: return "gamecontroller"
        case .shortcuts: return "command"
        case .fans: return "fan"
        case .advanced: return "wrench.and.screwdriver"
        }
    }
}

/// The Settings window: a sidebar of short pages, like System Settings.
struct SettingsTabs: View {
    @Local private var page: SettingsPage = .general
    /// Read so the sidebar and colors redraw when the look changes (see LookRefresh).
    @Environment(\.lookKey) private var lookKey
    @Local private var search = ""
    @AppStorage("settingsAll") private var showAll = true

    private var shown: [SettingsPage] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty { return SettingsPage.allCases.filter { $0.matches(q) } }
        return showAll ? SettingsPage.allCases : SettingsPage.allCases.filter { SettingsPage.basic.contains($0) }
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                let _ = Perf.drew("Settings: \(page.title)")
                let _ = lookKey
                TextField("Search settings", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .padding(.bottom, 6)
                    .onSubmit { if let first = shown.first { page = first } }
                    .onAppear {
                        // Don't start with a blinking cursor in the search box.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            NSApp.keyWindow?.makeFirstResponder(nil)
                        }
                    }
                // 17 pages are taller than the window, especially with bigger text, so the
                // list scrolls. Without this the whole sidebar overflowed and slid up under
                // the title bar, hiding the search box.
                ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 2) {
                ForEach(shown) { p in
                    Button { withAnimation(Motion.quick) { page = p } } label: {
                        HStack(spacing: 8) {
                            Image(systemName: p.symbol)
                                .frame(width: 22, alignment: .center)
                            Text(p.title)
                        }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .foregroundStyle(page == p ? Color.white : Color.primary)
                            .background(RoundedRectangle(cornerRadius: 7)
                                .fill(page == p ? Color.crimson.opacity(0.85) : Color.clear))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                }
                }
                .scrollIndicators(.automatic)
                .frame(maxHeight: .infinity)
                Toggle("All settings", isOn: $showAll)
                    .toggleStyle(.switch).controlSize(.mini).font(.caption)
                    .padding(.horizontal, 10)
                Text("Moxa \(MoxaVersion.version) · build \(MoxaVersion.build)")
                    .font(.caption2).foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
            }
            .padding(10)
            .frame(width: 180)
            .background(Color.moxaSidebar.opacity(0.9))

            Form {
                SettingsView(page: page)
                CustomizeView(page: page)
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .id(page)
        }
        .frame(width: 700, height: 560)
        .background(MoxaBackground())
        .navigationTitle(page.title)
    }
}
