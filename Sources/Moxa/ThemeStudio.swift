import SwiftUI
import AppKit

// MARK: - Theme studio settings

/// The fully customizable looks (Dusk Glass, Smoke, and your own versions of them).
/// Every piece is a setting; a theme is just a starting set of these values.
enum Studio {
    private static var d: UserDefaults { .standard }

    /// On when a studio look is picked (and neither Liquid Glass nor Soft is).
    static var on: Bool { d.bool(forKey: "studio") && !d.bool(forKey: "glass") && !d.bool(forKey: "soft") }
    /// Which theme the current values started from: "dusk", "smoke" or "custom".
    static var base: String { d.string(forKey: "st.base") ?? "dusk" }

    // Window
    /// 0 = solid window, 1 = completely see-through to the desktop.
    static var see: Double { clamp(d.double(forKey: "st.see")) }
    /// How frosted the see-through window is: 0 = clear, 1 = fully frosted.
    static var frost: Double { clamp(d.double(forKey: "st.frost")) }
    static var tintNS: NSColor { hex("st.tintHex", .black) }
    static var tintAmount: Double { clamp(d.double(forKey: "st.tintAmt")) }
    /// The window's own color where it isn't see-through.
    static var frameNS: NSColor { hex("st.frameHex", .black) }
    /// True when the window has to let the desktop show through.
    static var clearWindow: Bool { on && see > 0.001 }

    // Cards
    static var cardNS: NSColor { hex("st.cardHex", .darkGray) }
    static var cardAmount: Double { clamp(d.double(forKey: "st.cardAmt")) }
    static var cardFrost: Double { clamp(d.double(forKey: "st.cardFrost")) }
    static var border: Double { clamp(d.double(forKey: "st.border")) }
    /// "none", "soft" or "puffy".
    static var shadow: String { d.string(forKey: "st.shadow") ?? "soft" }
    static var glow: Bool { d.bool(forKey: "st.glow") }
    static var glowNS: NSColor { hex("st.glowHex", .systemBlue) }
    static var band: Bool { d.bool(forKey: "st.band") }
    static var bandHeight: CGFloat { CGFloat(min(max(d.double(forKey: "st.bandH"), 14), 44)) }
    /// "moxa" (title first), "numberFirst" or "iconBeside".
    static var order: String { d.string(forKey: "st.order") ?? "moxa" }
    /// "none", "plain", "frosted" or "glossy".
    static var icons: String { d.string(forKey: "st.icons") ?? "plain" }
    /// Big number color: "text", "card" (the card's own color) or "accent".
    static var number: String { d.string(forKey: "st.number") ?? "text" }

    private static func clamp(_ v: Double) -> Double { min(max(v, 0), 1) }
    private static func hex(_ key: String, _ fallback: NSColor) -> NSColor {
        NSColor(hex: d.string(forKey: key) ?? "") ?? fallback
    }

    // MARK: Card colors

    /// The color key a Status card uses. Each one can be changed in the editor.
    static func statKey(_ tile: StatusTile) -> String {
        switch tile {
        case .processor, .cores, .processes: return "cpu"
        case .gpu: return "gpu"
        case .memory: return "mem"
        case .disk, .diskActivity: return "disk"
        case .network, .wifi, .data, .streamCheck, .hostStats: return "net"
        case .fans, .thermal, .temps: return "fan"
        case .battery, .health, .bluetooth: return "bat"
        default: return "other"
        }
    }

    static func symbol(_ tile: StatusTile) -> String {
        switch tile {
        case .processor: return "cpu"
        case .gpu: return "display"
        case .memory: return "memorychip"
        case .disk: return "internaldrive"
        case .network, .wifi: return "wifi"
        case .diskActivity: return "arrow.up.arrow.down"
        case .processes: return "list.bullet"
        case .battery: return "battery.75percent"
        case .bluetooth: return "dot.radiowaves.left.and.right"
        case .thermal: return "thermometer.medium"
        case .cores: return "square.grid.3x3"
        case .temps: return "bolt"
        case .health: return "heart"
        case .history: return "clock.arrow.circlepath"
        case .data: return "chart.bar"
        case .streamCheck: return "play.tv"
        case .hostStats: return "desktopcomputer"
        case .fans: return "fanblades"
        case .uptime: return "clock"
        }
    }

    static func color(_ key: String?) -> Color {
        guard let key, let ns = NSColor(hex: d.string(forKey: "stat.\(key)") ?? "") else { return Custom.accent }
        return Color(nsColor: ns)
    }

    // MARK: Keys and defaults

    static let numberKeys = ["st.see", "st.frost", "st.tintAmt", "st.cardAmt", "st.cardFrost", "st.border", "st.bandH"]
        + numberKeys2
    static let flagKeys = ["studio", "st.glow", "st.band"] + flagKeys2 + motionFlagKeys
    static let textKeys = ["st.base", "st.tintHex", "st.frameHex", "st.cardHex", "st.glowHex", "st.shadow",
                           "st.order", "st.icons", "st.number", "stat.bat", "stat.other", "appearance"] + textKeys2 + motionTextKeys

    static let defaults: [String: Any] = [
        "studio": false, "st.base": "dusk", "st.rev": 0,
        "st.see": 1.0, "st.frost": 0.08, "st.tintHex": "141416", "st.tintAmt": 0.06, "st.frameHex": "1E1A18",
        "st.cardHex": "2A2A2E", "st.cardAmt": 0.32, "st.cardFrost": 0.75, "st.border": 0.22, "st.shadow": "soft",
        "st.glow": false, "st.glowHex": "508CFF", "st.band": true, "st.bandH": 24.0,
        "st.order": "moxa", "st.icons": "none", "st.number": "text",
        "stat.bat": "4DBB7F", "stat.other": "A0A0A8",
    ]

    /// Dusk Glass: clear window, frosted dark cards with a color band across the top.
    static let dusk = MoxaTheme(name: "Dusk Glass", values: [
        "studio": "1", "glass": "0", "soft": "0", "st.base": "dusk", "appearance": "dark",
        "accentSource": "custom", "accentHex": "3D8BFF", "colorMode": "stat",
        "stat.cpu": "5B8DEF", "stat.gpu": "9A7BEA", "stat.mem": "E9B44C", "stat.net": "3FB8AF",
        "stat.disk": "7AA7F0", "stat.fan": "EF7B6B", "stat.bat": "4DBB7F", "stat.other": "A0A0A8",
        "graphStyle": "fill", "smoothCurves": "1", "cornerRadius": "16", "cardTransparency": "0",
        "st.see": "1", "st.frost": "0.08", "st.tintHex": "141416", "st.tintAmt": "0.06", "st.frameHex": "1E1A18",
        "st.cardHex": "2A2A2E", "st.cardAmt": "0.32", "st.cardFrost": "0.75", "st.border": "0.22", "st.shadow": "soft",
        "st.glow": "0", "st.glowHex": "508CFF", "st.band": "1", "st.bandH": "24",
        "st.order": "moxa", "st.icons": "none", "st.number": "text",
    ].merging(duskMore) { _, new in new }.merging(motionPreset) { _, new in new })

    /// Smoke: the whole window frosted grey, plain glass cards with a faint blue corner glow.
    static let smoke = MoxaTheme(name: "Smoke", values: [
        "studio": "1", "glass": "0", "soft": "0", "st.base": "smoke", "appearance": "dark",
        "accentSource": "custom", "accentHex": "3E8BFF", "colorMode": "accent",
        "graphStyle": "fill", "smoothCurves": "1", "cornerRadius": "12", "cardTransparency": "0",
        "st.see": "1", "st.frost": "0.92", "st.tintHex": "6E6C69", "st.tintAmt": "0.4", "st.frameHex": "3A3938",
        "st.cardHex": "FFFFFF", "st.cardAmt": "0.075", "st.cardFrost": "0", "st.border": "0.1", "st.shadow": "none",
        "st.glow": "1", "st.glowHex": "508CFF", "st.band": "0", "st.bandH": "24",
        "st.order": "numberFirst", "st.icons": "frosted", "st.number": "text",
    ].merging(smokeMore) { _, new in new }.merging(motionPreset) { _, new in new })

    static let presets = [dusk, smoke, lavender, lavenderDark]

    // MARK: Redrawing

    private static var pending: DispatchWorkItem?
    /// Tells the main window to redraw with the new look. Waits a moment so dragging a
    /// slider or color redraws a few times a second, not on every tiny movement.
    static func bump() {
        pending?.cancel()
        let work = DispatchWorkItem {
            d.set(d.integer(forKey: "st.rev") &+ 1, forKey: "st.rev")
            if TBTheme.active { TBTheme.scheduleReload() }   // the Touch Bar follows the editor too
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }
}

// MARK: - Glass pieces

/// Frosted blur of whatever is behind the window (the desktop and other apps).
struct StudioBlur: NSViewRepresentable {
    var alpha: Double
    var radius: CGFloat = 0

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.blendingMode = .behindWindow
        v.material = .underWindowBackground
        v.state = .active
        update(v)
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) { update(v) }

    private func update(_ v: NSVisualEffectView) {
        v.alphaValue = CGFloat(alpha)
        v.maskImage = radius > 0 ? StudioBlur.mask(radius) : nil
    }

    /// A stretchable rounded rectangle, so the blur has the card's rounded corners.
    static func mask(_ r: CGFloat) -> NSImage {
        let edge = r * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        image.resizingMode = .stretch
        return image
    }
}

/// Makes the main window see-through (or solid again) to match the look.
struct WindowClearer: NSViewRepresentable {
    var clear: Bool

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ v: NSView, context: Context) {
        let clear = clear
        DispatchQueue.main.async {
            guard let window = v.window else { return }
            guard window.isOpaque == clear else { return }   // already right
            window.isOpaque = !clear
            window.backgroundColor = clear ? .clear : .windowBackgroundColor
            window.invalidateShadow()
        }
    }
}

/// The whole window's background in a studio look: frost, tint and the solid part.
struct StudioWindowBackground: View {
    var body: some View {
        ZStack {
            if Studio.frost > 0.01 { StudioBlur(alpha: Studio.frost) }
            Color(nsColor: Studio.tintNS).opacity(Studio.tintAmount)
            Color(nsColor: Studio.frameNS).opacity(1 - Studio.see)
        }
        .ignoresSafeArea()
    }
}

/// A side panel (like the page list) in a studio look: the same glass as the cards.
struct StudioPanel: View {
    var body: some View {
        ZStack {
            if Studio.cardFrost > 0.01 { StudioBlur(alpha: Studio.cardFrost) }
            Color(nsColor: Studio.cardNS).opacity(Studio.cardAmount)
        }
        .ignoresSafeArea()
    }
}

/// A card's surface in a studio look.
struct StudioCardSurface: View {
    let radius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            switch Studio.shadow {
            case "puffy":
                shape.fill(Color.black.opacity(0.18)).blur(radius: 12).offset(y: 8).padding(.horizontal, 6)
            case "soft":
                shape.fill(Color.black.opacity(0.14)).blur(radius: 6).offset(y: 3)
            default:
                EmptyView()
            }
            ZStack {
                if Studio.cardFrost > 0.01 { StudioBlur(alpha: Studio.cardFrost, radius: radius) }
                shape.fill(Color(nsColor: Studio.cardNS).opacity(Studio.cardAmount))
            }
            .clipShape(shape)
        }
    }
}

/// The small icon in front of a card's title, in the chosen style.
struct StudioIcon: View {
    let symbol: String
    let color: Color

    var body: some View {
        let style = Studio.icons
        if style != "none" {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(style == "plain" ? color : (style == "frosted" ? Color.primary : Color.white))
                .frame(width: 22, height: 22)
                .background {
                    if style == "frosted" {
                        RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.12))
                    } else if style == "glossy" {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(LinearGradient(colors: [color.opacity(0.85), color],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                            .overlay(alignment: .top) {
                                // The shine across the top that makes it look glossy.
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.white.opacity(0.35))
                                    .frame(height: 2)
                                    .padding(.horizontal, 4)
                                    .padding(.top, 2)
                            }
                            .shadow(color: color.opacity(0.45), radius: 4, y: 2)
                    }
                }
        }
    }
}

/// The color band across the top of a card (Dusk Glass), with the card's icon in it.
struct StudioBand: View {
    let symbol: String
    let color: Color

    var body: some View {
        RoundedRectangle(cornerRadius: max(Custom.cornerRadius - 5, 6), style: .continuous)
            .fill(LinearGradient(colors: [color.opacity(0.95), color.opacity(0.6)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(height: Studio.bandHeight)
            .overlay(alignment: .leading) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.leading, 9)
            }
    }
}

// MARK: - Settings ▸ Themes ▸ Theme editor

struct StudioEditor: View {
    @AppStorage("studio") private var studio = false
    @AppStorage("glass") private var glass = false
    @AppStorage("soft") private var soft = false
    @AppStorage("st.base") private var base = "dusk"
    @AppStorage("st.see") private var see = 1.0
    @AppStorage("st.frost") private var frost = 0.08
    @AppStorage("st.tintHex") private var tintHex = "141416"
    @AppStorage("st.tintAmt") private var tintAmt = 0.06
    @AppStorage("st.frameHex") private var frameHex = "1E1A18"
    @AppStorage("st.cardHex") private var cardHex = "2A2A2E"
    @AppStorage("st.cardAmt") private var cardAmt = 0.32
    @AppStorage("st.cardFrost") private var cardFrost = 0.75
    @AppStorage("st.border") private var border = 0.22
    @AppStorage("st.shadow") private var shadow = "soft"
    @AppStorage("st.glow") private var glow = false
    @AppStorage("st.glowHex") private var glowHex = "508CFF"
    @AppStorage("st.band") private var band = true
    @AppStorage("st.bandH") private var bandH = 24.0
    @AppStorage("st.order") private var order = "moxa"
    @AppStorage("st.icons") private var icons = "none"
    @AppStorage("st.number") private var number = "text"
    @AppStorage("st.cardTint") private var cardTint = 0.0
    @AppStorage("cornerRadius") private var cornerRadius = 12.0
    @AppStorage("colorMode") private var colorMode = "accent"
    @AppStorage("stat.cpu") private var cCPU = "E0243F"
    @AppStorage("stat.gpu") private var cGPU = "BF5AF2"
    @AppStorage("stat.mem") private var cMem = "0A84FF"
    @AppStorage("stat.net") private var cNet = "64D2FF"
    @AppStorage("stat.disk") private var cDisk = "FF9F0A"
    @AppStorage("stat.fan") private var cFan = "30D158"
    @AppStorage("stat.bat") private var cBat = "4DBB7F"
    @AppStorage("stat.other") private var cOther = "A0A0A8"

    private var editing: Bool { studio && !glass && !soft }

    /// Everything the editor changes, so one change can tell the window to redraw.
    private var signature: String {
        "\(see)|\(frost)|\(tintHex)|\(tintAmt)|\(frameHex)|\(cardHex)|\(cardAmt)|\(cardFrost)|\(border)|\(shadow)|\(glow)|\(glowHex)|\(band)|\(bandH)|\(order)|\(icons)|\(number)|\(cCPU)|\(cGPU)|\(cMem)|\(cNet)|\(cDisk)|\(cFan)|\(cBat)|\(cOther)|\(colorMode)|\(cardTint)"
    }

    private var baseName: String {
        Studio.presets.first(where: { $0.values["st.base"] == base })?.name ?? "your own settings"
    }

    private func color(_ hex: Binding<String>) -> Binding<Color> {
        Binding(get: { Color(nsColor: NSColor(hex: hex.wrappedValue) ?? .gray) },
                set: { hex.wrappedValue = NSColor($0).hexString })
    }

    private func percent(_ label: String, _ value: Binding<Double>, help: String? = nil) -> some View {
        HStack {
            Text(label)
            Slider(value: value, in: 0...1, step: 0.01)
            Text("\(Int((value.wrappedValue * 100).rounded()))%")
                .monospacedDigit().foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
        }
        .help(help ?? label)
    }

    var body: some View {
        if !editing {
            Section {
                Text("Pick Dusk Glass, Smoke or Lavender under Look above, or start from one here. Every part of it can then be changed.")
                    .foregroundStyle(.secondary)
                Menu("Start from…") {
                    ForEach(Studio.presets) { preset in
                        Button(preset.name) { Themes.apply(preset) }
                    }
                }
                .fixedSize()
            } header: {
                Text("Theme editor")
            }
        } else {
            Section {
                HStack {
                    Text("Started from \(baseName)")
                    Spacer()
                    Menu("Reset to…") {
                        ForEach(Studio.presets) { preset in
                            Button(preset.name) { Themes.apply(preset) }
                        }
                    }
                    .fixedSize()
                }
                Text("Changes show in the main window as you make them. Save your version under Your themes below.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                Text("Theme editor")
            }

            Section("Window") {
                percent("See-through", $see, help: "0% is a solid window; 100% shows your desktop through it")
                percent("Frost", $frost, help: "How blurred the desktop looks through the window")
                ColorPicker("Tint", selection: color($tintHex), supportsOpacity: false)
                percent("Tint strength", $tintAmt)
                if see < 0.999 {
                    ColorPicker("Window color", selection: color($frameHex), supportsOpacity: false)
                }
            }

            Section("Cards") {
                ColorPicker("Card color", selection: color($cardHex), supportsOpacity: false)
                percent("Card fill", $cardAmt, help: "How strongly the card color shows; low values let the glass show")
                percent("Card frost", $cardFrost, help: "How blurred the desktop looks behind each card")
                percent("Tint with card color", $cardTint, help: "Shades each card with its own color, like Lavender's pastel cards")
                percent("Outline", $border)
                HStack {
                    Text("Corner roundness")
                    Slider(value: $cornerRadius, in: 4...28, step: 1)
                    Text("\(Int(cornerRadius))").monospacedDigit().foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
                }
                Picker("Shadow", selection: $shadow) {
                    Text("None").tag("none")
                    Text("Soft").tag("soft")
                    Text("Puffy").tag("puffy")
                }
                .pickerStyle(.segmented)
            }

            Section("Card details") {
                Toggle("Corner glow", isOn: $glow)
                if glow {
                    ColorPicker("Glow color", selection: color($glowHex), supportsOpacity: false)
                }
                Toggle("Color band across the top", isOn: $band)
                if band {
                    HStack {
                        Text("Band height")
                        Slider(value: $bandH, in: 14...44, step: 1)
                        Text("\(Int(bandH))").monospacedDigit().foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
                    }
                }
                Picker("Inside each card", selection: $order) {
                    Text("Title first (Moxa)").tag("moxa")
                    Text("Number first").tag("numberFirst")
                    Text("Icon beside the number").tag("iconBeside")
                }
                Picker("Big number color", selection: $number) {
                    Text("Text color").tag("text")
                    Text("The card's color").tag("card")
                    Text("Accent color").tag("accent")
                }
            }

            Section {
                Picker("Icons", selection: $icons) {
                    Text("None").tag("none")
                    Text("Plain").tag("plain")
                    Text("Frosted square").tag("frosted")
                    Text("Glossy").tag("glossy")
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Icons")
            } footer: {
                Text(band ? "With the color band on, the icon sits in the band." : "")
            }

            Section {
                Toggle("Graphs use each card's color", isOn: Binding(
                    get: { colorMode == "stat" },
                    set: { colorMode = $0 ? "stat" : "accent" }))
                ColorPicker("Processor", selection: color($cCPU), supportsOpacity: false)
                ColorPicker("Graphics", selection: color($cGPU), supportsOpacity: false)
                ColorPicker("Memory", selection: color($cMem), supportsOpacity: false)
                ColorPicker("Network", selection: color($cNet), supportsOpacity: false)
                ColorPicker("Disk", selection: color($cDisk), supportsOpacity: false)
                ColorPicker("Fans and temperature", selection: color($cFan), supportsOpacity: false)
                ColorPicker("Battery", selection: color($cBat), supportsOpacity: false)
                ColorPicker("Everything else", selection: color($cOther), supportsOpacity: false)
            } header: {
                Text("Card colors")
            } footer: {
                Text("Used for bands, icons and, if you like, graphs. These are the same stat colors as Settings ▸ Colors.")
            }
            .onChange(of: signature) { Studio.bump() }

            StudioEditorMore()
        }
    }
}
