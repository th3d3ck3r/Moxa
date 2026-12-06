import SwiftUI
import AppKit
import IOKit.hid
import UniformTypeIdentifiers

// MARK: - Themes

/// A saved look: accent, backgrounds, colors, graphs and cards.
struct MoxaTheme: Codable, Identifiable, Equatable {
    var id: String { name }
    var name: String
    var values: [String: String]
}

enum Themes {
    /// Settings that make up a look.
    static let keys = ["accentHex", "background", "bgHex", "bgStrength", "tbBackground", "tbBgHex",
                       "colorMode", "lvl.low", "lvl.mid", "lvl.high", "lvl.midAt", "lvl.highAt",
                       "stat.cpu", "stat.gpu", "stat.mem", "stat.net", "stat.disk", "stat.fan",
                       "graphStyle", "smoothCurves", "cornerRadius", "cardPadding", "cardTransparency",
                       "tbCorner", "tbCardTransparency", "glass", "accentSource", "soft"]
        + Studio.flagKeys + Studio.numberKeys + Studio.textKeys
        + TBTheme.themeTextKeys + TBTheme.themeNumberKeys + TBTheme.themeFlagKeys
    private static let numbers: Set<String> = Set(["bgStrength", "lvl.midAt", "lvl.highAt", "cornerRadius",
                                               "cardPadding", "cardTransparency", "tbCorner", "tbCardTransparency"])
        .union(Studio.numberKeys).union(TBTheme.themeNumberKeys)
    private static let flags: Set<String> = Set(["smoothCurves", "glass", "soft"] + Studio.flagKeys + TBTheme.themeFlagKeys)

    /// Themes without their own Touch Bar animation leave your Touch Bar background alone.
    static let builtIn: [MoxaTheme] = Studio.presets + [
        MoxaTheme(name: "Liquid Glass", values: ["glass": "1", "accentSource": "system", "colorMode": "accent",
                                                 "graphStyle": "line", "smoothCurves": "1", "cornerRadius": "16",
                                                 "cardTransparency": "0"]),
        MoxaTheme(name: "Soft", values: ["soft": "1", "glass": "0", "accentSource": "custom", "accentHex": "E0243F",
                                         "colorMode": "accent", "graphStyle": "capsules", "cornerRadius": "20",
                                         "cardTransparency": "0"]),
        MoxaTheme(name: "Crimson", values: ["glass": "0", "accentSource": "custom", "accentHex": "E0243F", "background": "maroon",
                                            "colorMode": "accent", "graphStyle": "fill"]),
        MoxaTheme(name: "Midnight", values: ["glass": "0", "accentSource": "custom", "accentHex": "0A84FF", "background": "black",
                                             "colorMode": "accent", "graphStyle": "fill"]),
        MoxaTheme(name: "Forest", values: ["glass": "0", "accentSource": "custom", "accentHex": "30D158", "background": "aurora", "tbBackground": "aurora",
                                           "colorMode": "level", "graphStyle": "fill"]),
        MoxaTheme(name: "Sunset", values: ["glass": "0", "accentSource": "custom", "accentHex": "FF9F0A", "background": "ember", "tbBackground": "ember",
                                           "colorMode": "accent", "graphStyle": "fill"]),
        MoxaTheme(name: "Mono", values: ["glass": "0", "accentSource": "custom", "accentHex": "8E8E93", "background": "black",
                                         "colorMode": "accent", "graphStyle": "line"]),
        MoxaTheme(name: "Arcade", values: ["glass": "0", "accentSource": "custom", "accentHex": "BF5AF2", "background": "grid", "tbBackground": "particles",
                                           "colorMode": "stat", "graphStyle": "bars"]),
    ]

    static func current(named name: String) -> MoxaTheme {
        let d = UserDefaults.standard
        var values: [String: String] = [:]
        for key in keys {
            if numbers.contains(key) { values[key] = String(d.double(forKey: key)) }
            else if flags.contains(key) { values[key] = d.bool(forKey: key) ? "1" : "0" }
            else if let s = d.string(forKey: key) { values[key] = s }
        }
        return MoxaTheme(name: name, values: values)
    }

    /// Runs on the main thread, since it refreshes the Touch Bar.
    @MainActor static func apply(_ theme: MoxaTheme) {
        let d = UserDefaults.standard
        // Themes saved before Liquid Glass existed are classic themes with their own accent.
        if theme.values["glass"] == nil { d.set(false, forKey: "glass") }
        if theme.values["soft"] == nil { d.set(false, forKey: "soft") }
        if theme.values["accentSource"] == nil { d.set("custom", forKey: "accentSource") }
        if theme.values["studio"] == nil { d.set(false, forKey: "studio") }
        for (key, value) in theme.values where keys.contains(key) {
            if numbers.contains(key) { if let n = Double(value) { d.set(n, forKey: key) } }
            else if flags.contains(key) { d.set(value == "1", forKey: key) }
            else { d.set(value, forKey: key) }
        }
        Look.apply()
        Studio.bump()
        TouchBarController.shared.reloadBar()
    }

    static var saved: [MoxaTheme] {
        get {
            guard let data = UserDefaults.standard.data(forKey: "savedThemes"),
                  let list = try? JSONDecoder().decode([MoxaTheme].self, from: data) else { return [] }
            return list
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) { UserDefaults.standard.set(data, forKey: "savedThemes") }
        }
    }

    @MainActor static func export(_ theme: MoxaTheme) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = theme.name + ".moxatheme"
        panel.allowedContentTypes = [.json]
        panel.allowsOtherFileTypes = true
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? JSONEncoder().encode(theme) else { return }
        try? data.write(to: url)
    }

    @MainActor static func importTheme() -> MoxaTheme? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json, UTType(filenameExtension: "moxatheme") ?? .json]
        panel.allowsOtherFileTypes = true
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? Data(contentsOf: url),
              let theme = try? JSONDecoder().decode(MoxaTheme.self, from: data) else { return nil }
        saved = saved.filter { $0.name != theme.name } + [theme]
        return theme
    }
}

/// Settings ▸ Themes.
struct ThemesSection: View {
    @Local private var saved: [MoxaTheme] = Themes.saved
    @Local private var newName = ""
    @AppStorage("accentHex") private var accentHex = Custom.defaultAccent

    private func row(_ theme: MoxaTheme, deletable: Bool) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(Color(nsColor: NSColor(hex: theme.values["accentHex"] ?? "") ?? .systemRed))
                .frame(width: 14, height: 14)
            Text(theme.name)
            Text(theme.values["background"].map { $0.capitalized } ?? "")
                .font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button("Apply") { Themes.apply(theme) }
            Menu {
                Button("Export…") { Themes.export(theme) }
                if deletable {
                    Button("Delete", role: .destructive) {
                        saved.removeAll { $0.name == theme.name }
                        Themes.saved = saved
                    }
                }
            } label: { Image(systemName: "ellipsis.circle") }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }

    var body: some View {
        Section("Built-in themes") {
            ForEach(Themes.builtIn) { row($0, deletable: false) }
        }
        Section {
            ForEach(saved) { row($0, deletable: true) }
            HStack {
                TextField("Name", text: $newName)
                Button("Save Current Look") {
                    let name = newName.trimmingCharacters(in: .whitespaces)
                    guard !name.isEmpty else { return }
                    saved = saved.filter { $0.name != name } + [Themes.current(named: name)]
                    Themes.saved = saved
                    newName = ""
                }
                .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Button("Import Theme…") {
                if Themes.importTheme() != nil { saved = Themes.saved }
            }
        } header: {
            Text("Your themes")
        } footer: {
            Text("A theme saves your accent, backgrounds, stat colors, graph style and card look. Export one to share it.")
        }
    }
}

// MARK: - Separate menu bar items

/// One menu bar item per stat, so you can drag them apart and order them in the menu bar
/// itself. Each one opens a small menu.
@MainActor final class SeparateMenuBarItems: NSObject {
    static let shared = SeparateMenuBarItems()
    private var items: [String: NSStatusItem] = [:]
    private var timer: Timer?

    func refresh() {
        let keys = Custom.mbSeparate ? Custom.list("mbItems") : []
        // Remove items no longer wanted.
        for (key, item) in items where !keys.contains(key) {
            NSStatusBar.system.removeStatusItem(item)
            items[key] = nil
        }
        // Add new ones (right to left, so the list order reads left to right).
        for key in keys.reversed() where items[key] == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.autosaveName = "moxa.stat." + key
            item.menu = makeMenu()
            items[key] = item
        }
        if keys.isEmpty {
            timer?.invalidate()
            timer = nil
        } else if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
                Task { @MainActor in SeparateMenuBarItems.shared.redraw() }
            }
        }
        redraw()
    }

    private func redraw() {
        guard let status = StatusModel.current else { return }
        let d = UserDefaults.standard
        for (key, item) in items {
            let options = MenuBarRenderer.Options(
                items: [key], style: d.string(forKey: "mbStyle") ?? "text",
                labels: d.string(forKey: "mbLabels") ?? "none", colored: d.bool(forKey: "mbColored"),
                icon: "none", batteryIcon: d.bool(forKey: "mbBatteryIcon"), fixed: d.bool(forKey: "mbFixed"),
                small: d.bool(forKey: "mbSmall"),
                samples: Custom.samples(forSeconds: max(10, d.integer(forKey: "win.mbar"))))
            item.button?.image = MenuBarRenderer.image(status, options)
        }
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        let open = NSMenuItem(title: "Open Moxa", action: #selector(openMoxa), keyEquivalent: "")
        open.target = self
        menu.addItem(open)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Moxa", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        menu.addItem(quit)
        return menu
    }

    @objc private func openMoxa() {
        NotificationCenter.default.post(name: .moxaOpenWindow, object: nil)
    }
}

// MARK: - Controller light bar

/// Standard CRC-32, used to sign Bluetooth messages to a DualShock 4.
private func crc32(_ bytes: [UInt8]) -> UInt32 {
    var crc: UInt32 = 0xFFFF_FFFF
    for b in bytes {
        crc ^= UInt32(b)
        for _ in 0..<8 { crc = (crc >> 1) ^ (0xEDB8_8320 & (0 &- (crc & 1))) }
    }
    return ~crc
}

extension DS4Reader {
    /// Sets the light bar on connected PS4 (DualShock 4) controllers: to the battery
    /// color, a chosen color, or leaves it alone, following Settings ▸ Game Mode.
    func applyLightBar() {
        let mode = UserDefaults.standard.string(forKey: "lightBarMode") ?? "off"
        guard mode != "off" else { return }
        let base: NSColor
        if mode == "battery" {
            base = BatteryColors.ns(level: level ?? 1, charging: charging)
        } else {
            base = NSColor(hex: UserDefaults.standard.string(forKey: "lightBarHex") ?? "") ?? .systemRed
        }
        let rgb = base.usingColorSpace(.sRGB) ?? base
        let bright = min(max(UserDefaults.standard.double(forKey: "lightBarBrightness"), 0.05), 1)
        let r = UInt8(min(255, rgb.redComponent * 255 * bright))
        let g = UInt8(min(255, rgb.greenComponent * 255 * bright))
        let b = UInt8(min(255, rgb.blueComponent * 255 * bright))
        for device in connectedDevices {
            let product = (IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? Int) ?? 0
            guard !DS4Reader.isDualSense(product) else { continue }   // DualSense uses a different message
            let transport = (IOHIDDeviceGetProperty(device, kIOHIDTransportKey as CFString) as? String) ?? ""
            var report: [UInt8]
            if transport.localizedCaseInsensitiveContains("Bluetooth") {
                report = [UInt8](repeating: 0, count: 78)
                report[0] = 0x11
                report[1] = 0xC4
                report[3] = 0x07
                report[8] = r; report[9] = g; report[10] = b
                let crc = crc32([0xA2] + Array(report[0..<74]))
                report[74] = UInt8(crc & 0xFF)
                report[75] = UInt8((crc >> 8) & 0xFF)
                report[76] = UInt8((crc >> 16) & 0xFF)
                report[77] = UInt8((crc >> 24) & 0xFF)
            } else {
                report = [UInt8](repeating: 0, count: 32)
                report[0] = 0x05
                report[1] = 0x07
                report[6] = r; report[7] = g; report[8] = b
            }
            _ = IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(report[0]), report, report.count)
        }
    }
}
