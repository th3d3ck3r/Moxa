import SwiftUI
import AppKit

/// The Touch Bar's version of the studio looks (Dusk Glass, Smoke, Lavender and your edits).
/// The Touch Bar can't show the desktop through it, so glass is imitated with layered greys.
/// Classic, Soft and Liquid Glass leave the Touch Bar exactly as it was.
enum TBTheme {
    private static var d: UserDefaults { .standard }

    /// Settings ▸ Touch Bar ▸ Theme ▸ Look: "match" (follow the app's studio look),
    /// "own" (the Touch Bar's own theme, set in its editor) or "standard" (Moxa's usual bar).
    static var look: String { d.string(forKey: "tbLook") ?? "match" }
    static var match: Bool { look == "match" }
    static var own: Bool { look == "own" }
    static var active: Bool { own || (match && Studio.on) }

    // MARK: Keys

    /// Theme values the Touch Bar's own look keeps, under "tb." + the app's key.
    static let mirroredText = ["st.base", "st.cardHex", "st.glowHex", "st.navHex", "st.pillHex", "st.pillTextHex",
                               "st.frameHex", "st.top"] + ["cpu", "gpu", "mem", "net", "disk", "fan", "bat", "other"].map { "stat.\($0)" }
    static let mirroredNumbers = ["st.cardAmt", "st.border", "st.cardTint"]
    static let mirroredFlags = ["st.band", "st.glow", "st.bottom"]

    /// Settings only the Touch Bar has (used with "match" and "own").
    static let ownText = ["tbLook", "tbLavender", "tb.bgStyle", "tb.bgHex", "tb.bg2Hex", "tb.inside", "tb.iconColor",
                          "tb.number", "tb.tabStyle", "tb.text"]
    static let ownFlags = ["tb.sameColors", "viz.themed"]

    /// Everything saved with a theme (Settings ▸ Themes ▸ Your themes).
    static var themeTextKeys: [String] { ownText + mirroredText.map { "tb." + $0 } }
    static var themeNumberKeys: [String] { mirroredNumbers.map { "tb." + $0 } }
    static var themeFlagKeys: [String] { ownFlags + mirroredFlags.map { "tb." + $0 } }

    static var defaults: [String: Any] {
        var out: [String: Any] = [
            "tbLook": "match", "tbLavender": "follow", "tb.bgStyle": "look", "tb.bgHex": "1C1C1D", "tb.bg2Hex": "2E2440",
            "tb.inside": "both", "tb.iconColor": "card", "tb.number": "text", "tb.tabStyle": "auto", "tb.text": "auto",
            "tb.sameColors": true, "viz.themed": true,
        ]
        // The Touch Bar's own look starts as Dusk Glass.
        for (key, value) in Studio.dusk.values {
            if mirroredText.contains(key) { out["tb." + key] = value }
            if mirroredNumbers.contains(key) { out["tb." + key] = Double(value) ?? 0 }
            if mirroredFlags.contains(key) { out["tb." + key] = value == "1" }
        }
        return out
    }

    /// Copies a look into the Touch Bar's own theme ("Start from…").
    static func start(from values: [String: String]) {
        for key in mirroredText { if let v = values[key] { d.set(v, forKey: "tb." + key) } }
        for key in mirroredNumbers { if let v = values[key] { d.set(Double(v) ?? 0, forKey: "tb." + key) } }
        for key in mirroredFlags { if let v = values[key] { d.set(v == "1" || v == "true", forKey: "tb." + key) } }
        d.set("own", forKey: "tbLook")
        scheduleReload()
    }

    /// The app's current studio values, for "Start from the app's look".
    static var appValues: [String: String] {
        var out: [String: String] = [:]
        for key in mirroredText + mirroredNumbers + mirroredFlags { out[key] = d.string(forKey: key) }
        return out
    }

    /// "dusk", "smoke" or "lavender".
    static var kind: String {
        switch value("st.base") ?? "dusk" {
        case "smoke": return "smoke"
        case "lavender", "lavenderDark": return "lavender"
        default: return "dusk"
        }
    }

    /// Lavender on the Touch Bar: "follow" (the app's Light or Dark version), "light" or "dark".
    static var lavenderMode: String { d.string(forKey: "tbLavender") ?? "follow" }

    /// True when the Touch Bar shows Lavender's light version.
    static var lightBase: Bool {
        guard kind == "lavender" else { return false }
        if own { return value("st.base") == "lavender" }
        switch lavenderMode {
        case "light": return true
        case "dark": return false
        default: return Studio.base == "lavender"
        }
    }

    /// True when the bar uses dark text (Settings ▸ Touch Bar ▸ Text, or Lavender's light version).
    static var light: Bool {
        switch d.string(forKey: "tb.text") ?? "auto" {
        case "light": return false      // light text
        case "dark": return true        // dark text
        default: return lightBase
        }
    }

    /// A theme value: the Touch Bar's own, your live app settings, or the other Lavender
    /// version's when the Touch Bar shows a different version than the app.
    private static func value(_ key: String) -> String? {
        if own { return d.string(forKey: "tb." + key) }
        if Studio.base == "lavender" || Studio.base == "lavenderDark", key != "st.base" {
            let wanted: String
            switch lavenderMode {
            case "light": wanted = "lavender"
            case "dark": wanted = "lavenderDark"
            default: wanted = Studio.base
            }
            if Studio.base != wanted {
                return (wanted == "lavender" ? Studio.lavender : Studio.lavenderDark).values[key] ?? d.string(forKey: key)
            }
        }
        return d.string(forKey: key)
    }
    private static func num(_ key: String) -> Double { Double(value(key) ?? "") ?? 0 }
    private static func flag(_ key: String) -> Bool { ["1", "true", "YES"].contains(value(key) ?? "") }
    private static func color(_ key: String, _ fallback: NSColor) -> NSColor { NSColor(hex: value(key) ?? "") ?? fallback }

    /// A card's own color: the app's card colors, or the Touch Bar's own.
    static func statColor(_ key: String) -> NSColor {
        if own && !d.bool(forKey: "tb.sameColors"), let c = NSColor(hex: d.string(forKey: "tb.stat.\(key)") ?? "") {
            return c
        }
        return NSColor(Studio.color(key))
    }

    /// A mini graph's color: the card color when the Touch Bar keeps its own card colors.
    static func graph(_ key: String, _ fallback: NSColor) -> NSColor {
        (active && own && !d.bool(forKey: "tb.sameColors")) ? statColor(key) : fallback
    }

    // MARK: Colors

    /// Text and icons on the bar.
    static var ink: NSColor { light ? (NSColor(hex: "2B2350") ?? .black) : .white }

    static var background: NSColor {
        switch kind {
        case "lavender": return color("st.frameHex", NSColor(srgbRed: 23 / 255, green: 20 / 255, blue: 42 / 255, alpha: 1))
        case "smoke": return NSColor(srgbRed: 28 / 255, green: 28 / 255, blue: 29 / 255, alpha: 1)
        default: return NSColor(srgbRed: 14 / 255, green: 12 / 255, blue: 11 / 255, alpha: 1)
        }
    }

    /// Card fill: Lavender's solid cards, or the glass cards made a little stronger, since
    /// there's no desktop behind the Touch Bar to show through.
    static var card: NSColor {
        let base = color("st.cardHex", .darkGray)
        if kind == "lavender" { return base }
        let lifted = base.blended(withFraction: 0.14, of: .white) ?? base
        return lifted.withAlphaComponent(min(1, max(0.1, num("st.cardAmt") * 1.8)))
    }

    static var outline: NSColor {
        light ? NSColor.white.withAlphaComponent(0.85)
              : NSColor.white.withAlphaComponent(max(0.08, num("st.border") * 0.75))
    }

    /// The selected button (the chevron, the current tab): brighter glass, or Lavender's purple.
    static var selected: NSColor {
        kind == "lavender" ? color("st.navHex", .systemPurple) : NSColor.white.withAlphaComponent(0.24)
    }
    /// Icons and text on a selected button.
    static var onSelected: NSColor { kind == "lavender" ? .white : ink }

    static var nav: NSColor { color("st.navHex", .systemPurple) }
    static var pill: NSColor { color("st.pillHex", .white) }
    static var pillText: NSColor { color("st.pillTextHex", .black) }

    /// How the tab list looks: "pill" (Lavender's sliding pill), "under" (Smoke's underlined
    /// text) or "pills" (Dusk Glass's glass buttons), following the app's navigation.
    static var tabStyle: String {
        let chosen = d.string(forKey: "tb.tabStyle") ?? "auto"
        if chosen != "auto" { return chosen }
        if flag("st.bottom") { return "pill" }
        if value("st.top") == "tabs" { return "under" }
        return "pills"
    }

    // MARK: Card decorations

    /// The color key for a Touch Bar card title.
    static func statKey(_ title: String) -> String {
        switch title.uppercased() {
        case "CPU": return "cpu"
        case "GPU": return "gpu"
        case "MEM": return "mem"
        case "NET", "WI-FI", "WIFI": return "net"
        case "DISK": return "disk"
        case "FAN", "FANS", "THERMAL", "TEMP": return "fan"
        case "BAT", "BATT", "PAD", "ACC": return "bat"
        default: return title.hasPrefix("C") && title.count <= 3 ? "cpu" : "other"
        }
    }

    /// Layers drawn behind a card's text and graph: Lavender's tint, Smoke's corner glow and
    /// Dusk Glass's color band, each only when the look uses it.
    static func decorations(key: String) -> [CALayer] {
        guard active else { return [] }
        let c = statColor(key)
        var layers: [CALayer] = []
        let tint = num("st.cardTint")
        if tint > 0.01 {
            let g = CAGradientLayer()
            g.name = "tint"
            g.colors = [c.withAlphaComponent(0.04).cgColor, c.withAlphaComponent(CGFloat(tint) * 0.5).cgColor]
            layers.append(g)
        }
        if flag("st.glow") {
            let g = CAGradientLayer()
            g.name = "glow"
            g.type = .radial
            g.colors = [color("st.glowHex", .systemBlue).withAlphaComponent(0.35).cgColor, NSColor.clear.cgColor]
            layers.append(g)
        }
        if flag("st.band") {
            let band = CALayer()
            band.name = "band"
            band.backgroundColor = c.cgColor
            layers.append(band)
        }
        return layers
    }

    /// Places the decorations; called from the card's layout.
    static func layout(_ layers: [CALayer], in bounds: NSRect, flipped: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for l in layers {
            switch l.name {
            case "band":
                let h: CGFloat = 2.5
                l.frame = NSRect(x: 0, y: flipped ? 0 : bounds.height - h, width: bounds.width, height: h)
            case "glow":
                l.frame = bounds
                if let g = l as? CAGradientLayer {
                    g.startPoint = CGPoint(x: 1, y: flipped ? 0 : 1)
                    g.endPoint = CGPoint(x: 0.45, y: flipped ? 1.3 : -0.3)
                }
            default:
                l.frame = bounds
                if let g = l as? CAGradientLayer {
                    g.startPoint = CGPoint(x: 0, y: flipped ? 0 : 1)
                    g.endPoint = CGPoint(x: 1, y: flipped ? 1 : 0)
                }
            }
        }
        CATransaction.commit()
    }

    /// Settings ▸ Touch Bar ▸ Background: "look" (the look's own), "solid", "gradient",
    /// "frost", or one of the animated backgrounds ("ember", "aurora", "pulse", "grid", "particles").
    static var bgStyle: String { d.string(forKey: "tb.bgStyle") ?? "look" }
    private static var bgColor: NSColor { NSColor(hex: d.string(forKey: "tb.bgHex") ?? "") ?? background }
    private static var bg2Color: NSColor { NSColor(hex: d.string(forKey: "tb.bg2Hex") ?? "") ?? background }

    /// The base color under the animated backgrounds in a studio look.
    static var baseColor: NSColor { bgStyle == "look" ? background : bgColor }

    /// Draws the bar's background. Returns false for the animated backgrounds, which the
    /// Touch Bar draws itself on top of `baseColor`.
    static func paint(_ root: CALayer) -> Bool {
        switch bgStyle {
        case "solid":
            root.backgroundColor = bgColor.cgColor
        case "gradient":
            root.backgroundColor = bgColor.cgColor
            let g = CAGradientLayer()
            g.colors = [bgColor.cgColor, bg2Color.cgColor]
            g.startPoint = CGPoint(x: 0, y: 0.5)
            g.endPoint = CGPoint(x: 1, y: 0.5)
            root.addSublayer(g)
        case "frost":
            // Imitated frosted glass: a soft sheen over the color, brighter along the top.
            root.backgroundColor = bgColor.cgColor
            let sheen = CAGradientLayer()
            sheen.colors = [NSColor.white.withAlphaComponent(0.14).cgColor, NSColor.white.withAlphaComponent(0.03).cgColor]
            sheen.startPoint = CGPoint(x: 0.5, y: 1)
            sheen.endPoint = CGPoint(x: 0.5, y: 0)
            root.addSublayer(sheen)
            let haze = CAGradientLayer()
            haze.type = .radial
            haze.colors = [NSColor.white.withAlphaComponent(0.1).cgColor, NSColor.clear.cgColor]
            haze.startPoint = CGPoint(x: 0.65, y: 0.5)
            haze.endPoint = CGPoint(x: 1.1, y: 1.6)
            root.addSublayer(haze)
        case "look":
            root.backgroundColor = background.cgColor
            if kind == "dusk" {
                // A faint warm glow, standing in for the room light of the Dusk Glass desktop.
                let g = CAGradientLayer()
                g.type = .radial
                g.colors = [NSColor(srgbRed: 233 / 255, green: 165 / 255, blue: 74 / 255, alpha: 0.22).cgColor,
                            NSColor.clear.cgColor]
                g.startPoint = CGPoint(x: 0.3, y: -0.4)
                g.endPoint = CGPoint(x: 0.75, y: 1.3)
                root.addSublayer(g)
            }
        default:
            return false
        }
        return true
    }

    // MARK: Inside each card

    /// "both" (name over number), "icon" (icon over number) or "value" (number only).
    static var inside: String { d.string(forKey: "tb.inside") ?? "both" }

    static func symbol(_ key: String) -> String {
        switch key {
        case "cpu": return "cpu"
        case "gpu": return "display"
        case "mem": return "memorychip"
        case "net": return "wifi"
        case "disk": return "internaldrive"
        case "fan": return "fanblades"
        case "bat": return "battery.75percent"
        default: return "circle.grid.2x2"
        }
    }

    /// A card's icon as text, so it sits where the name was.
    static func iconTitle(_ title: String, size: CGFloat) -> NSAttributedString {
        let key = statKey(title)
        let tint = (d.string(forKey: "tb.iconColor") ?? "card") == "card" ? statColor(key) : ink
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [tint]))
        guard let image = NSImage(systemSymbolName: symbol(key), accessibilityDescription: title)?
            .withSymbolConfiguration(config) else {
            return NSAttributedString(string: title)
        }
        let attachment = NSTextAttachment()
        attachment.image = image
        return NSAttributedString(attachment: attachment)
    }

    /// The number's color: "text", "card" (the card's own color) or "accent".
    static func numberColor(_ title: String) -> NSColor {
        switch d.string(forKey: "tb.number") ?? "text" {
        case "card": return statColor(statKey(title))
        case "accent": return Custom.accentNS
        default: return ink.withAlphaComponent(0.75)
        }
    }

    // MARK: Keeping the Touch Bar in step

    nonisolated(unsafe) private static var pending: DispatchWorkItem?

    /// Redraws the Touch Bar after Theme editor changes. Waits a little longer than the main
    /// window, since rebuilding the Touch Bar is heavier.
    static func scheduleReload() {
        pending?.cancel()
        let work = DispatchWorkItem {
            Task { @MainActor in TouchBarController.shared.reloadBar() }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }
}

// MARK: - Settings ▸ Touch Bar ▸ Theme and Theme editor

struct TouchBarThemeSection: View {
    @AppStorage("tbLook") private var look = "match"
    @AppStorage("tbLavender") private var lavender = "follow"
    @AppStorage("studio") private var studio = false
    @AppStorage("glass") private var glass = false
    @AppStorage("soft") private var soft = false
    @AppStorage("st.base") private var base = "dusk"
    @AppStorage("tb.st.base") private var ownBase = "dusk"

    // Background
    @AppStorage("tb.bgStyle") private var bgStyle = "look"
    @AppStorage("tb.bgHex") private var bgHex = "1C1C1D"
    @AppStorage("tb.bg2Hex") private var bg2Hex = "2E2440"
    // Cards (own look)
    @AppStorage("tb.st.cardHex") private var cardHex = "2A2A2E"
    @AppStorage("tb.st.cardAmt") private var cardAmt = 0.32
    @AppStorage("tb.st.border") private var border = 0.22
    @AppStorage("tb.st.band") private var band = true
    @AppStorage("tb.st.glow") private var glow = false
    @AppStorage("tb.st.glowHex") private var glowHex = "508CFF"
    @AppStorage("tb.st.cardTint") private var tint = 0.0
    @AppStorage("tbCorner") private var corner = 6.0
    // Inside each card
    @AppStorage("tb.inside") private var inside = "both"
    @AppStorage("tb.iconColor") private var iconColor = "card"
    @AppStorage("tb.number") private var number = "text"
    // Tabs and text
    @AppStorage("tb.tabStyle") private var tabStyle = "auto"
    @AppStorage("tb.st.navHex") private var navHex = "8070DA"
    @AppStorage("tb.st.pillHex") private var pillHex = "FBF6F3"
    @AppStorage("tb.st.pillTextHex") private var pillTextHex = "5B4BC4"
    @AppStorage("tb.text") private var text = "auto"
    // Card colors (own look)
    @AppStorage("tb.sameColors") private var sameColors = true
    @AppStorage("tb.stat.cpu") private var cCPU = "5B8DEF"
    @AppStorage("tb.stat.gpu") private var cGPU = "9A7BEA"
    @AppStorage("tb.stat.mem") private var cMem = "E9B44C"
    @AppStorage("tb.stat.net") private var cNet = "3FB8AF"
    @AppStorage("tb.stat.disk") private var cDisk = "7AA7F0"
    @AppStorage("tb.stat.fan") private var cFan = "EF7B6B"
    @AppStorage("tb.stat.bat") private var cBat = "4DBB7F"
    @AppStorage("tb.stat.other") private var cOther = "A0A0A8"

    private var appStudio: Bool { studio && !glass && !soft }
    private var editing: Bool { look == "own" || (look == "match" && appStudio) }

    private var signature: String {
        [look, lavender, ownBase, bgStyle, bgHex, bg2Hex, cardHex, "\(cardAmt)", "\(border)", "\(band)", "\(glow)", glowHex,
         "\(tint)", "\(corner)", inside, iconColor, number, tabStyle, navHex, pillHex, pillTextHex, text, "\(sameColors)",
         cCPU, cGPU, cMem, cNet, cDisk, cFan, cBat, cOther].joined(separator: "|")
    }

    private func color(_ hex: Binding<String>) -> Binding<Color> {
        Binding(get: { Color(nsColor: NSColor(hex: hex.wrappedValue) ?? .gray) },
                set: { hex.wrappedValue = NSColor($0).hexString })
    }

    private func percent(_ label: String, _ value: Binding<Double>) -> some View {
        HStack {
            Text(label)
            Slider(value: value, in: 0...1, step: 0.01)
            Text("\(Int((value.wrappedValue * 100).rounded()))%")
                .monospacedDigit().foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
        }
    }

    var body: some View {
        Section {
            Picker("Look", selection: $look) {
                Text("Match the app").tag("match")
                Text("Its own look").tag("own")
                Text("Moxa's standard bar").tag("standard")
            }
            if look == "match" && (base == "lavender" || base == "lavenderDark") && appStudio {
                Picker("Lavender on the Touch Bar", selection: $lavender) {
                    Text("Same as the app").tag("follow")
                    Text("Always light").tag("light")
                    Text("Always dark").tag("dark")
                }
            }
            if look == "own" {
                Menu("Start from…") {
                    ForEach(Studio.presets) { preset in
                        Button(preset.name) { TBTheme.start(from: preset.values) }
                    }
                    if appStudio {
                        Divider()
                        Button("The app's current look") { TBTheme.start(from: TBTheme.appValues) }
                    }
                }
                .fixedSize()
            }
        } header: {
            Text("Theme")
        } footer: {
            Text(look == "match"
                 ? (appStudio ? "Follows Dusk Glass, Smoke or Lavender, including changes in the app's Theme editor. The Touch Bar can't show your desktop, so glass is imitated."
                              : "Pick Dusk Glass, Smoke or Lavender under Settings ▸ Themes and the Touch Bar follows. With Classic, Liquid Glass and Soft it stays Moxa's standard bar.")
                 : (look == "own" ? "The Touch Bar keeps its own look whatever the app uses. Change every part of it below."
                                  : "Moxa's usual Touch Bar, with the background and card settings further down."))
        }
        // One place that notices every change below, whichever sections are showing.
        .onChange(of: signature) { TBTheme.scheduleReload() }

        if editing {
            Section("Touch Bar background") {
                Picker("Style", selection: $bgStyle) {
                    Text("The look's own").tag("look")
                    Text("Solid").tag("solid")
                    Text("Gradient").tag("gradient")
                    Text("Frosted").tag("frost")
                    Divider()
                    Text("Ember").tag("ember")
                    Text("Aurora").tag("aurora")
                    Text("Pulse").tag("pulse")
                    Text("Grid").tag("grid")
                    Text("Particles").tag("particles")
                }
                if bgStyle != "look" {
                    ColorPicker(bgStyle == "gradient" ? "From" : "Color", selection: color($bgHex), supportsOpacity: false)
                }
                if bgStyle == "gradient" {
                    ColorPicker("To", selection: color($bg2Hex), supportsOpacity: false)
                }
            }

            if look == "own" {
                Section("Touch Bar cards") {
                    ColorPicker("Card color", selection: color($cardHex), supportsOpacity: false)
                    percent("Card fill", $cardAmt)
                    percent("Outline", $border)
                    percent("Tint with card color", $tint)
                    HStack {
                        Text("Corner roundness")
                        Slider(value: $corner, in: 0...13, step: 1)
                        Text("\(Int(corner))").monospacedDigit().foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
                    }
                    Toggle("Color band across the top", isOn: $band)
                    Toggle("Corner glow", isOn: $glow)
                    if glow {
                        ColorPicker("Glow color", selection: color($glowHex), supportsOpacity: false)
                    }
                }
            }

            Section("Inside each card") {
                Picker("Show", selection: $inside) {
                    Text("Name and number").tag("both")
                    Text("Icon and number").tag("icon")
                    Text("Number only").tag("value")
                }
                if inside == "icon" {
                    Picker("Icon color", selection: $iconColor) {
                        Text("The card's color").tag("card")
                        Text("Text color").tag("text")
                    }
                    .pickerStyle(.segmented)
                }
                Picker("Number color", selection: $number) {
                    Text("Text color").tag("text")
                    Text("The card's color").tag("card")
                    Text("Accent color").tag("accent")
                }
            }

            Section {
                Picker("Tab list", selection: $tabStyle) {
                    Text("Follow the look").tag("auto")
                    Text("Glass buttons").tag("pills")
                    Text("Underlined text").tag("under")
                    Text("Sliding pill").tag("pill")
                }
                if look == "own" {
                    ColorPicker("Tab and chevron color", selection: color($navHex), supportsOpacity: false)
                    ColorPicker("Selected tab", selection: color($pillHex), supportsOpacity: false)
                    ColorPicker("Selected tab text", selection: color($pillTextHex), supportsOpacity: false)
                }
                Picker("Text", selection: $text) {
                    Text("Follow the look").tag("auto")
                    Text("Light text").tag("light")
                    Text("Dark text").tag("dark")
                }
            } header: {
                Text("Tabs and text")
            } footer: {
                Text("The › close button, the chevron and your tabs stay where they are; only their look changes.")
            }

            if look == "own" {
                Section("Touch Bar card colors") {
                    Toggle("Same as the app", isOn: $sameColors)
                    if !sameColors {
                        ColorPicker("Processor", selection: color($cCPU), supportsOpacity: false)
                        ColorPicker("Graphics", selection: color($cGPU), supportsOpacity: false)
                        ColorPicker("Memory", selection: color($cMem), supportsOpacity: false)
                        ColorPicker("Network", selection: color($cNet), supportsOpacity: false)
                        ColorPicker("Disk", selection: color($cDisk), supportsOpacity: false)
                        ColorPicker("Fans and temperature", selection: color($cFan), supportsOpacity: false)
                        ColorPicker("Battery", selection: color($cBat), supportsOpacity: false)
                        ColorPicker("Everything else", selection: color($cOther), supportsOpacity: false)
                    }
                }
            }
        }
    }
}
