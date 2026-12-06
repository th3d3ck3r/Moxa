import SwiftUI
import AppKit

/// Light/Dark, the Liquid Glass (Mac-style) look, and where the accent color comes from.
enum Look {
    private static var d: UserDefaults { .standard }

    static let defaults: [String: Any] = ["glass": false, "appearance": "dark", "accentSource": "custom"]

    /// The Liquid Glass theme: standard Mac sidebar, glass cards, system colors.
    static var glass: Bool { d.bool(forKey: "glass") }
    /// The Soft theme (only when Liquid Glass isn't on).
    static var soft: Bool { !glass && d.bool(forKey: "soft") }
    /// "system", "light" or "dark".
    static var appearance: String { d.string(forKey: "appearance") ?? "dark" }
    /// "system" uses your macOS accent color; "custom" uses the theme's (crimson by default).
    static var accentSource: String { d.string(forKey: "accentSource") ?? "custom" }

    /// New users start with Liquid Glass, following the system's Light/Dark and accent color.
    /// Anyone who already used Moxa keeps exactly the look they had. Runs once, before defaults
    /// are registered (registered defaults would hide whether a choice was ever made).
    static func migrate() {
        guard d.object(forKey: "glass") == nil else { return }
        if d.bool(forKey: "onboardingDone") {
            d.set(false, forKey: "glass")
            d.set("dark", forKey: "appearance")
            d.set("custom", forKey: "accentSource")
        } else {
            // Soft until the welcome's look choice says otherwise.
            d.set(false, forKey: "glass")
            d.set(true, forKey: "soft")
            d.set("system", forKey: "appearance")
            d.set("custom", forKey: "accentSource")
            d.set("E0243F", forKey: "accentHex")
            d.set(20.0, forKey: "cornerRadius")
            d.set(0.0, forKey: "cardTransparency")
            d.set("capsules", forKey: "graphStyle")
        }
    }

    /// Applies Light/Dark to every window and the menu bar panel.
    @MainActor static func apply() {
        switch appearance {
        case "light": NSApplication.shared.appearance = NSAppearance(named: .aqua)
        case "dark": NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        default: NSApplication.shared.appearance = nil
        }
    }

    /// A color with a light and a dark value; it switches by itself with the appearance.
    static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        }
    }

    static func rgb(_ r: Double, _ g: Double, _ b: Double) -> NSColor {
        NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: 1)
    }
}

// MARK: - Card surfaces

extension View {
    /// A card's background: Liquid Glass in the glass theme (frosted material before
    /// macOS 26), the theme's card color otherwise.
    @ViewBuilder func moxaSurface(_ radius: CGFloat) -> some View {
        if Look.glass {
            if #available(macOS 26, *) {
                self.glassEffect(.regular, in: RoundedRectangle(cornerRadius: radius))
            } else {
                self.background(.regularMaterial, in: RoundedRectangle(cornerRadius: radius))
            }
        } else if Look.soft {
            // Soft theme: a plain card with no outline and a faint shadow.
            self.background {
                ZStack {
                    if Soft.shadow {
                        RoundedRectangle(cornerRadius: radius).fill(Color.black.opacity(0.035)).offset(y: 3)
                        RoundedRectangle(cornerRadius: radius).fill(Color.black.opacity(0.05)).offset(y: 1)
                    }
                    RoundedRectangle(cornerRadius: radius).fill(Soft.card)
                }
            }
        } else if Studio.on {
            self.background { StudioCardSurface(radius: radius) }
        } else {
            self.background(RoundedRectangle(cornerRadius: radius).fill(Color.moxaCard))
        }
    }
}

// MARK: - Settings ▸ Themes ▸ Appearance

struct AppearanceSettings: View {
    @AppStorage("appearance") private var appearance = "dark"
    @AppStorage("glass") private var glass = false
    @AppStorage("soft") private var soft = false
    @AppStorage("studio") private var studio = false
    @AppStorage("st.base") private var studioBase = "dusk"
    @AppStorage("cornerRadius") private var cornerRadius = 14.0
    @AppStorage("accentSource") private var accentSource = "custom"
    @AppStorage("accentHex") private var accentHex = Custom.defaultAccent

    private var accentChoice: Binding<String> {
        Binding(get: {
            accentSource == "system" ? "system" : (accentHex.uppercased() == Custom.defaultAccent ? "crimson" : "custom")
        }, set: { choice in
            switch choice {
            case "system": accentSource = "system"
            case "crimson":
                accentSource = "custom"
                accentHex = Custom.defaultAccent
            default:
                accentSource = "custom"
                if accentHex.uppercased() == Custom.defaultAccent { accentHex = "0A84FF" }
            }
            TouchBarController.shared.reloadBar()
        })
    }

    var body: some View {
        Section {
            Picker("Appearance", selection: $appearance) {
                Text("Follow System").tag("system")
                Text("Light").tag("light")
                Text("Dark").tag("dark")
            }
            .pickerStyle(.segmented)
            Picker("Look", selection: Binding(
                get: {
                    if glass { return "glass" }
                    if soft { return "soft" }
                    if studio {
                        return Studio.presets.contains { $0.values["st.base"] == studioBase } ? studioBase : "studio"
                    }
                    return "classic"
                },
                set: { choice in
                    if let preset = Studio.presets.first(where: { $0.values["st.base"] == choice }) {
                        Themes.apply(preset)        // Dusk Glass or Smoke, with all their settings
                        return
                    }
                    if choice == "studio" { return }   // already showing your own version
                    studio = false
                    glass = choice == "glass"
                    soft = choice == "soft"
                    if choice == "soft", cornerRadius < 18 { cornerRadius = 20 }     // Soft suits rounder cards
                    TouchBarController.shared.reloadBar()
                })) {
                Text("Classic").tag("classic")
                Text("Liquid Glass").tag("glass")
                Text("Soft").tag("soft")
                Text("Dusk Glass").tag("dusk")
                Text("Smoke").tag("smoke")
                Text("Lavender").tag("lavender")
                Text("Lavender Dark").tag("lavenderDark")
                if studio && !glass && !soft && !Studio.presets.contains(where: { $0.values["st.base"] == studioBase }) {
                    Text("Your own").tag("studio")
                }
            }
            Picker("Accent color", selection: accentChoice) {
                Text("macOS accent").tag("system")
                Text("Moxa crimson").tag("crimson")
                Text("Custom").tag("custom")
            }
            .pickerStyle(.segmented)
            if accentChoice.wrappedValue == "custom" {
                ColorPicker("Custom accent", selection: Binding(
                    get: { Color(nsColor: NSColor(hex: accentHex) ?? .systemBlue) },
                    set: {
                        accentHex = NSColor($0).hexString
                        TouchBarController.shared.reloadBar()
                    }), supportsOpacity: false)
            }
        } header: {
            Text("Appearance")
        } footer: {
            Text("Every theme has a light and a dark version. Soft is a pale wash of color with a dark side rail, plain rounded cards and gentle motion. Liquid Glass looks like a standard Mac app: the system sidebar, glass cards that react to your pointer, and system colors. Animated backgrounds are off while it's on, since glass shows what's behind it. Dusk Glass and Smoke make the whole window see-through; Lavender is a soft solid look with a light and a dark version to your desktop; change every part of them in the Theme editor below.")
        }
        .onChange(of: appearance) { Look.apply() }
        .onChange(of: glass) { TouchBarController.shared.reloadBar() }
    }
}
