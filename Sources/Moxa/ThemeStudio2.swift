import SwiftUI
import AppKit

// MARK: - Round 2 settings: navigation, panel, headline, text and motion

extension Studio {
    private static var ud: UserDefaults { .standard }

    private static func ns(_ key: String, _ fallback: NSColor) -> NSColor {
        NSColor(hex: ud.string(forKey: key) ?? "") ?? fallback
    }

    // Navigation
    /// Side navigation: "list" (Moxa's page list), "rail" (floating icons), "block" (colored
    /// panel with avatar and greeting), "slim" (thin icon column) or "none".
    static var side: String { ud.string(forKey: "st.side") ?? "rail" }
    /// Top navigation: "none", "pills" (glass buttons) or "tabs" (text with an underline).
    static var top: String { ud.string(forKey: "st.top") ?? "none" }
    /// The floating tab bar along the bottom.
    static var bottom: Bool { ud.bool(forKey: "st.bottom") }
    /// The side navigation actually shown: if every navigation is off, the icon rail stays.
    static var sideNav: String { (side == "none" && top == "none" && !bottom) ? "rail" : side }
    /// Which navigation owns the ⌘1…⌘9 shortcuts, so they are never set twice.
    static var shortcutsOn: String { sideNav != "none" ? "side" : (top != "none" ? "top" : "bottom") }
    /// "glass" (same glass as the cards) or "color" (a solid color).
    static var navStyle: String { ud.string(forKey: "st.navStyle") ?? "glass" }
    static var navNS: NSColor { ns("st.navHex", .systemPurple) }
    static var pillNS: NSColor { ns("st.pillHex", .white) }
    static var pillTextNS: NSColor { ns("st.pillTextHex", .black) }
    static var greet: Bool { ud.bool(forKey: "st.greet") }

    /// The name used in greetings: your choice, or the first name of this Mac's user.
    static var name: String {
        let chosen = (ud.string(forKey: "st.name") ?? "").trimmingCharacters(in: .whitespaces)
        if !chosen.isEmpty { return chosen }
        return NSFullUserName().split(separator: " ").first.map(String.init) ?? "there"
    }
    static var initials: String {
        let chosen = (ud.string(forKey: "st.name") ?? "").trimmingCharacters(in: .whitespaces)
        let parts = (chosen.isEmpty ? NSFullUserName() : chosen).split(separator: " ")
        let letters = parts.prefix(2).compactMap { $0.first }.map(String.init).joined().uppercased()
        return letters.isEmpty ? "M" : letters
    }

    // Inner panel (Lavender's cream page)
    static var panel: Bool { ud.bool(forKey: "st.panel") }
    static var panelNS: NSColor { ns("st.panelHex", .white) }

    // Headline card on the Status page
    /// "off", "solid", "glass" or "banner".
    static var hero: String { ud.string(forKey: "st.hero") ?? "glass" }
    static var heroNS: NSColor { ns("st.heroHex", .systemPurple) }
    static var heroButton: Bool { ud.bool(forKey: "st.heroButton") }

    // Text and motion
    static var rounded: Bool { ud.bool(forKey: "st.rounded") }
    /// "auto" (follows Light/Dark), "light" or "dark" text.
    static var text: String { ud.string(forKey: "st.text") ?? "auto" }
    /// How cards arrive when a page opens: "off", "fade", "rise" or "blur".
    static var build: String { ud.string(forKey: "st.build") ?? "rise" }
    static var buildSpeed: Double { min(max(ud.double(forKey: "st.buildSpeed"), 0.4), 2.5) }

    /// How much each card is tinted with its own color (Lavender's pastel cards).
    static var cardTint: Double { min(max(ud.double(forKey: "st.cardTint"), 0), 1) }

    static let numberKeys2 = ["st.cardTint", "st.buildSpeed"]
    static let flagKeys2 = ["st.bottom", "st.greet", "st.panel", "st.heroButton", "st.rounded"]
    static let textKeys2 = ["st.side", "st.top", "st.navStyle", "st.navHex", "st.pillHex", "st.pillTextHex", "st.name",
                            "st.panelHex", "st.hero", "st.heroHex", "st.text", "st.build"]

    static let defaults2: [String: Any] = [
        "st.side": "rail", "st.top": "pills", "st.bottom": false, "st.navStyle": "glass", "st.navHex": "2A2A2E",
        "st.pillHex": "FFFFFF", "st.pillTextHex": "1E1E20", "st.greet": true, "st.name": "",
        "st.panel": false, "st.panelHex": "FBF4F1", "st.hero": "glass", "st.heroHex": "3A3A40", "st.heroButton": false,
        "st.rounded": false, "st.text": "auto", "st.build": "rise", "st.buildSpeed": 1.0, "st.cardTint": 0.0,
    ]

    /// Round 2 values for Dusk Glass and Smoke (added to their presets).
    static let duskMore: [String: String] = [
        "st.side": "rail", "st.top": "pills", "st.bottom": "0", "st.navStyle": "glass", "st.navHex": "2A2A2E",
        "st.pillHex": "FFFFFF", "st.pillTextHex": "1E1E20", "st.greet": "1", "st.panel": "0", "st.panelHex": "FBF4F1",
        "st.hero": "glass", "st.heroHex": "3A3A40", "st.heroButton": "0", "st.rounded": "0", "st.text": "auto",
        "st.build": "rise", "st.buildSpeed": "1", "st.cardTint": "0",
    ]
    static let smokeMore: [String: String] = [
        "st.side": "slim", "st.top": "tabs", "st.bottom": "0", "st.navStyle": "glass", "st.navHex": "3A3938",
        "st.pillHex": "FFFFFF", "st.pillTextHex": "1E1E20", "st.greet": "0", "st.panel": "0", "st.panelHex": "FBF4F1",
        "st.hero": "glass", "st.heroHex": "3A3938", "st.heroButton": "0", "st.rounded": "0", "st.text": "auto",
        "st.build": "fade", "st.buildSpeed": "1", "st.cardTint": "0",
    ]

    private static let lavenderShared: [String: String] = [
        "studio": "1", "glass": "0", "soft": "0", "accentSource": "custom", "accentHex": "7464D0", "colorMode": "stat",
        "stat.cpu": "7AA7F0", "stat.gpu": "9A7BEA", "stat.mem": "F2B33D", "stat.net": "F08AA6",
        "stat.disk": "5DC2A8", "stat.fan": "EF7B6B", "stat.bat": "4DBB7F", "stat.other": "A49DC0",
        "graphStyle": "fill", "smoothCurves": "1", "cornerRadius": "18", "cardTransparency": "0",
        "st.see": "0", "st.frost": "0", "st.tintHex": "000000", "st.tintAmt": "0",
        "st.cardAmt": "1", "st.cardFrost": "0", "st.shadow": "puffy", "st.glow": "0", "st.glowHex": "8E80E2",
        "st.band": "0", "st.bandH": "24", "st.order": "iconBeside", "st.icons": "glossy", "st.number": "text",
        "st.side": "block", "st.top": "none", "st.bottom": "1", "st.navStyle": "color", "st.greet": "1",
        "st.panel": "1", "st.hero": "banner", "st.heroButton": "1", "st.rounded": "1", "st.text": "auto",
        "st.build": "rise", "st.buildSpeed": "1", "st.opening": "own", "st.pages": "blur", "st.bars": "1",
    ]

    /// Lavender: soft purple frame, cream page, pastel cards with glossy icons, a purple side
    /// panel with your initials and a greeting, and a floating tab bar along the bottom.
    static let lavender = MoxaTheme(name: "Lavender", values: lavenderShared.merging([
        "st.base": "lavender", "appearance": "light",
        "st.frameHex": "D3C9F2", "st.panelHex": "FBF4F1", "st.cardHex": "FFFFFF", "st.border": "0.08",
        "st.cardTint": "0.55", "st.navHex": "8070DA", "st.pillHex": "FBF6F3", "st.pillTextHex": "5B4BC4",
        "st.heroHex": "C4B8F0",
    ]) { _, new in new })

    /// Lavender's dark version: the same shapes on deep violet.
    static let lavenderDark = MoxaTheme(name: "Lavender Dark", values: lavenderShared.merging([
        "st.base": "lavenderDark", "appearance": "dark",
        "st.frameHex": "17142A", "st.panelHex": "211C36", "st.cardHex": "2B2546", "st.border": "0.1",
        "st.cardTint": "0.4", "st.navHex": "5E50C0", "st.pillHex": "EDE8FF", "st.pillTextHex": "4A3CB0",
        "st.heroHex": "4A3F86",
    ]) { _, new in new })

    static var navColor: Color { Color(nsColor: navNS) }
    static var pillColor: Color { Color(nsColor: pillNS) }
    static var pillTextColor: Color { Color(nsColor: pillTextNS) }
    /// Text on the navigation: white on a colored panel, normal text on glass.
    static var navText: Color { navStyle == "color" ? .white : .primary }
}

// MARK: - Shared pieces

/// The background of a navigation panel or bar: glass like the cards, or a solid color.
/// `corner` nil means fully rounded ends (a capsule).
struct StudioNavFill: View {
    var corner: CGFloat?

    var body: some View {
        GeometryReader { geo in
            let r = corner ?? min(geo.size.width, geo.size.height) / 2
            let shape = RoundedRectangle(cornerRadius: r, style: .continuous)
            if Studio.navStyle == "color" {
                shape
                    .fill(LinearGradient(colors: [Color(nsColor: Studio.navNS.blended(withFraction: 0.18, of: .white) ?? Studio.navNS),
                                                  Studio.navColor],
                                         startPoint: .top, endPoint: .bottom))
                    .shadow(color: Studio.navColor.opacity(0.35), radius: 12, y: 6)
            } else {
                ZStack {
                    if Studio.cardFrost > 0.01 { StudioBlur(alpha: Studio.cardFrost, radius: r) }
                    shape.fill(Color(nsColor: Studio.cardNS).opacity(Studio.cardAmount))
                }
                .clipShape(shape)
                .overlay(shape.stroke(Color.moxaOutline, lineWidth: 1))
            }
        }
    }
}

/// Text color and font for the studio looks.
struct StudioText: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        let styled = content.fontDesign(Studio.rounded ? Font.Design.rounded : Font.Design.default)
        switch Studio.text {
        case "light": styled.environment(\.colorScheme, .dark)
        case "dark": styled.environment(\.colorScheme, .light)
        default: styled
        }
    }
}

/// One navigation button's action, shared by every navigation style.
private func go(_ pane: Binding<Pane>, _ p: Pane) {
    withAnimation(Motion.spring) { pane.wrappedValue = p }
}

// MARK: - Side navigation

struct StudioSideNav: View {
    @Binding var pane: Pane
    let style: String
    @Namespace private var selection
    /// Lavender's opening: the panel slides in, then your initials pop in.
    @Local private var arrived = !Studio.lavenderOpening
    @Local private var popped = !Studio.lavenderOpening
    /// Top gap that clears the window buttons.
    static let belowWindowButtons: CGFloat = 36

    private func playOpening() {
        guard !arrived else { return }
        let s = Studio.buildSpeed
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12 / s) {
            withAnimation(.spring(response: 0.6 / s, dampingFraction: 0.78)) { arrived = true }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6 / s) {
            withAnimation(.spring(response: 0.45 / s, dampingFraction: 0.5)) { popped = true }
        }
    }

    var body: some View {
        switch style {
        case "block": block
        case "slim": slim
        default: rail
        }
    }

    /// Lavender: a colored panel with your initials, a greeting and the page list.
    private var block: some View {
        VStack(alignment: .leading, spacing: 3) {
            Color.clear.frame(height: 8)
            VStack(spacing: 6) {
                ZStack(alignment: .bottomTrailing) {
                    Circle().fill(Studio.navColor.opacity(0.6))
                        .overlay(Circle().stroke(Color.white.opacity(0.55), lineWidth: 3))
                        .overlay(Text(Studio.initials).font(.system(size: 18, weight: .semibold)))
                        .frame(width: 58, height: 58)
                    Circle().fill(Color.green).frame(width: 13, height: 13)
                        .overlay(Circle().stroke(Color.white, lineWidth: 2))
                }
                .scaleEffect(popped ? 1 : 0.01)
                if Studio.greet {
                    Text("Hi, \(Studio.name)!").font(.system(size: 13, weight: .semibold))
                        .opacity(popped ? 1 : 0)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 12)
            ForEach(Array(Pane.allCases.enumerated()), id: \.element) { i, p in
                Button { go($pane, p) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: p.icon).frame(width: 18)
                        Text(p.rawValue)
                        Spacer(minLength: 0)
                    }
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(pane == p ? Studio.pillTextColor : Studio.navText)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background {
                        if pane == p {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Studio.pillColor)
                                .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
                                .matchedGeometryEffect(id: "pill", in: selection)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .modifier(PaneShortcut(index: Studio.shortcutsOn == "side" ? i : 99))
                .help(p.rawValue)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Studio.navText)
        .padding(.horizontal, 10)
        .padding(.bottom, 12)
        .frame(width: 176)
        .frame(maxHeight: .infinity)
        .background(StudioNavFill(corner: 20))
        // Starts below the window's red, yellow and green buttons, so they sit on the
        // frame instead of across the panel's rounded corner.
        .padding(.top, StudioSideNav.belowWindowButtons)
        .padding(.bottom, 12)
        .padding(.leading, 12)
        .offset(x: arrived ? 0 : -230)
        .onAppear(perform: playOpening)
    }

    private func icons(circle: Bool) -> some View {
        ForEach(Array(Pane.allCases.enumerated()), id: \.element) { i, p in
            Button { go($pane, p) } label: {
                Image(systemName: p.icon)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(pane == p ? Studio.pillTextColor : Studio.navText)
                    .frame(width: 30, height: 30)
                    .background {
                        if pane == p {
                            Group {
                                if circle { Circle().fill(Studio.pillColor) }
                                else { RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Studio.pillColor) }
                            }
                            .matchedGeometryEffect(id: "pill", in: selection)
                        }
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .modifier(PaneShortcut(index: Studio.shortcutsOn == "side" ? i : 99))
            .help(p.rawValue)
        }
    }

    /// Dusk Glass: a floating capsule of icons, the current page in a white circle.
    private var rail: some View {
        VStack(spacing: 6) { icons(circle: true) }
            .padding(.vertical, 8)
            .padding(.horizontal, 5)
            .background(StudioNavFill(corner: nil))
            .padding(.leading, 12)
            .frame(maxHeight: .infinity)
    }

    /// Smoke: a slim full-height column of icons, with Settings at the bottom.
    private var slim: some View {
        VStack(spacing: 6) {
            icons(circle: false)
            Spacer(minLength: 0)
            SettingsLink {
                Image(systemName: "gearshape")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Studio.navText)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .help("Settings")
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 5)
        .frame(maxHeight: .infinity)
        .background(StudioNavFill(corner: 14))
        .padding(.top, 38)
        .padding(.bottom, 12)
        .padding(.leading, 12)
    }
}

// MARK: - Top navigation

struct StudioTopNav: View {
    @Binding var pane: Pane
    @Namespace private var selection

    var body: some View {
        if Studio.top == "tabs" {
            ViewThatFits(in: .horizontal) {
                tabs
                ScrollView(.horizontal, showsIndicators: false) { tabs }
            }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack { Spacer(minLength: 0); pills; Spacer(minLength: 0) }
                ScrollView(.horizontal, showsIndicators: false) { pills }
            }
        }
    }

    /// Dusk Glass: glass buttons with an icon and the page name.
    private var pills: some View {
        HStack(spacing: 6) {
            ForEach(Array(Pane.allCases.enumerated()), id: \.element) { i, p in
                Button { go($pane, p) } label: {
                    HStack(spacing: 4) {
                        Image(systemName: p.icon).font(.system(size: 10.5))
                        Text(p.rawValue)
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background {
                        Capsule().fill(Color.primary.opacity(pane == p ? 0.22 : 0.07))
                        Capsule().stroke(Color.primary.opacity(pane == p ? 0.4 : 0.15), lineWidth: 1)
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .modifier(PaneShortcut(index: Studio.shortcutsOn == "top" ? i : 99))
            }
        }
        .fixedSize()
    }

    /// Smoke: plain text tabs, the current page underlined.
    private var tabs: some View {
        HStack(spacing: 18) {
            ForEach(Array(Pane.allCases.enumerated()), id: \.element) { i, p in
                Button { go($pane, p) } label: {
                    VStack(spacing: 4) {
                        Text(p.rawValue)
                            .font(.system(size: 12.5, weight: pane == p ? .semibold : .regular))
                            .foregroundStyle(pane == p ? Color.primary : Color.secondary)
                        ZStack {
                            Rectangle().fill(Color.clear).frame(height: 2)
                            if pane == p {
                                Capsule().fill(Color.primary).frame(height: 2)
                                    .matchedGeometryEffect(id: "line", in: selection)
                            }
                        }
                    }
                    .fixedSize()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .modifier(PaneShortcut(index: Studio.shortcutsOn == "top" ? i : 99))
            }
        }
        .fixedSize()
        .padding(.horizontal, 4)
    }
}

// MARK: - Bottom tab bar

/// Lavender: a floating bar along the bottom; the current page sits in a pill that slides.
struct StudioBottomNav: View {
    @Binding var pane: Pane
    @Namespace private var selection
    /// Lavender's opening: the tab bar springs up last.
    @Local private var arrived = !Studio.lavenderOpening

    var body: some View {
        ViewThatFits(in: .horizontal) {
            bar(labels: true)
            bar(labels: false)
        }
        .offset(y: arrived ? 0 : 110)
        .onAppear {
            guard !arrived else { return }
            let s = Studio.buildSpeed
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4 / s) {
                withAnimation(.spring(response: 0.55 / s, dampingFraction: 0.7)) { arrived = true }
            }
        }
    }

    private func bar(labels: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(Array(Pane.allCases.enumerated()), id: \.element) { i, p in
                Button { go($pane, p) } label: {
                    Group {
                        if labels { Text(p.rawValue) } else { Image(systemName: p.icon) }
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(pane == p ? Studio.pillTextColor : Studio.navText)
                    .padding(.horizontal, labels ? 11 : 9)
                    .padding(.vertical, 6)
                    .background {
                        if pane == p {
                            Capsule().fill(Studio.pillColor)
                                .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                                .matchedGeometryEffect(id: "pill", in: selection)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .modifier(PaneShortcut(index: Studio.shortcutsOn == "bottom" ? i : 99))
                .help(p.rawValue)
            }
        }
        .padding(4)
        .background(StudioNavFill(corner: nil))
        .fixedSize()
    }
}

// MARK: - Headline card

/// The card at the top of the Status page in the studio looks.
struct StudioHero: View {
    @ObservedObject var model: StatusModel

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        let part = hour < 12 ? "morning" : (hour < 17 ? "afternoon" : "evening")
        return "Good \(part), \(Studio.name)!"
    }

    var body: some View {
        let s = SoftHero(model: model).state
        let style = Studio.hero
        let onColor = style == "solid"
        HStack(alignment: .center, spacing: 16) {
            if style == "banner" { picture }
            VStack(alignment: .leading, spacing: 4) {
                if Studio.greet {
                    Text(greeting).font(.system(size: 18, weight: .semibold))
                }
                (Text(s.lead + " ") + Text(s.word).bold())
                    .font(Studio.greet ? Font.callout : Font.system(size: 18, weight: .semibold))
                Text(s.detail).font(.callout).opacity(0.75)
                if style == "banner", Studio.heroButton, let action = s.action, let page = s.page {
                    actionButton(action, page).padding(.top, 4)
                }
            }
            Spacer(minLength: 12)
            if style != "banner", Studio.heroButton, let action = s.action, let page = s.page {
                actionButton(action, page)
            }
        }
        .foregroundStyle(onColor ? Color.white : Color.primary)
        .padding(.horizontal, 18).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { background(style) }
    }

    @ViewBuilder private func background(_ style: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: Custom.cornerRadius, style: .continuous)
        let hero = Color(nsColor: Studio.heroNS)
        switch style {
        case "solid":
            shape.fill(hero)
        case "banner":
            shape.fill(LinearGradient(colors: [Color(nsColor: Studio.heroNS.blended(withFraction: 0.25, of: .white) ?? Studio.heroNS), hero],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(shape.stroke(Color.white.opacity(0.35), lineWidth: 1))
                .shadow(color: hero.opacity(0.3), radius: 10, y: 5)
        default:
            StudioCardSurface(radius: Custom.cornerRadius)
                .overlay(shape.stroke(Color.moxaOutline, lineWidth: 1))
        }
    }

    /// A small chart card, like the illustration in the Lavender video, in the card colors.
    private var picture: some View {
        HStack(alignment: .bottom, spacing: 5) {
            ForEach(Array(["cpu", "net", "mem", "disk"].enumerated()), id: \.offset) { i, key in
                Capsule().fill(Studio.color(key)).frame(width: 8, height: CGFloat([22, 34, 16, 28][i]))
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.85))
            .shadow(color: .black.opacity(0.12), radius: 6, y: 3))
    }

    private func actionButton(_ title: String, _ page: String) -> some View {
        Button {
            NotificationCenter.default.post(name: .moxaGoTo, object: page)
        } label: {
            Label(title, systemImage: "sparkles")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(Capsule().fill(LinearGradient(colors: [Color.crimson.opacity(0.85), Color.crimson],
                                                          startPoint: .top, endPoint: .bottom))
                    .shadow(color: Color.crimson.opacity(0.35), radius: 6, y: 3))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Theme editor: layout, headline, text and motion

struct StudioEditorMore: View {
    @AppStorage("st.side") private var side = "rail"
    @AppStorage("st.top") private var top = "pills"
    @AppStorage("st.bottom") private var bottom = false
    @AppStorage("st.navStyle") private var navStyle = "glass"
    @AppStorage("st.navHex") private var navHex = "2A2A2E"
    @AppStorage("st.pillHex") private var pillHex = "FFFFFF"
    @AppStorage("st.pillTextHex") private var pillTextHex = "1E1E20"
    @AppStorage("st.greet") private var greet = true
    @AppStorage("st.name") private var name = ""
    @AppStorage("st.panel") private var panel = false
    @AppStorage("st.panelHex") private var panelHex = "FBF4F1"
    @AppStorage("st.hero") private var hero = "glass"
    @AppStorage("st.heroHex") private var heroHex = "3A3A40"
    @AppStorage("st.heroButton") private var heroButton = false
    @AppStorage("st.rounded") private var rounded = false
    @AppStorage("st.text") private var text = "auto"
    @AppStorage("st.build") private var build = "rise"
    @AppStorage("st.buildSpeed") private var buildSpeed = 1.0

    private var signature: String {
        "\(side)|\(top)|\(bottom)|\(navStyle)|\(navHex)|\(pillHex)|\(pillTextHex)|\(greet)|\(name)|\(panel)|\(panelHex)|\(hero)|\(heroHex)|\(heroButton)|\(rounded)|\(text)|\(build)|\(buildSpeed)"
    }

    private func color(_ hex: Binding<String>) -> Binding<Color> {
        Binding(get: { Color(nsColor: NSColor(hex: hex.wrappedValue) ?? .gray) },
                set: { hex.wrappedValue = NSColor($0).hexString })
    }

    var body: some View {
        Section {
            Picker("Side", selection: $side) {
                Text("Page list").tag("list")
                Text("Floating icons").tag("rail")
                Text("Colored panel").tag("block")
                Text("Slim column").tag("slim")
                Text("None").tag("none")
            }
            Picker("Top", selection: $top) {
                Text("None").tag("none")
                Text("Glass buttons").tag("pills")
                Text("Text tabs").tag("tabs")
            }
            Toggle("Floating tab bar at the bottom", isOn: $bottom)
            Picker("Navigation style", selection: $navStyle) {
                Text("Glass").tag("glass")
                Text("Solid color").tag("color")
            }
            .pickerStyle(.segmented)
            if navStyle == "color" {
                ColorPicker("Navigation color", selection: color($navHex), supportsOpacity: false)
            }
            ColorPicker("Selected page", selection: color($pillHex), supportsOpacity: false)
            ColorPicker("Selected page text", selection: color($pillTextHex), supportsOpacity: false)
            Toggle("Page sits on a panel", isOn: $panel)
            if panel {
                ColorPicker("Panel color", selection: color($panelHex), supportsOpacity: false)
            }
        } header: {
            Text("Layout")
        } footer: {
            Text("Only the navigation and frames change; your card grid stays the same. If every navigation is off, the floating icons stay so you can still change pages.")
        }

        Section("Headline card") {
            Picker("Style", selection: $hero) {
                Text("Off").tag("off")
                Text("Glass").tag("glass")
                Text("Solid").tag("solid")
                Text("Banner").tag("banner")
            }
            .pickerStyle(.segmented)
            if hero == "solid" || hero == "banner" {
                ColorPicker("Color", selection: color($heroHex), supportsOpacity: false)
            }
            Toggle("Greeting", isOn: $greet)
            TextField("Name to greet", text: $name, prompt: Text(Studio.name))
            Toggle("Clean button when it helps", isOn: $heroButton)
        }

        Section {
            Toggle("Rounded font", isOn: $rounded)
            Picker("Text", selection: $text) {
                Text("Follow Light/Dark").tag("auto")
                Text("Light text").tag("light")
                Text("Dark text").tag("dark")
            }
            Picker("Cards arrive", selection: $build) {
                Text("Instantly").tag("off")
                Text("Fade in").tag("fade")
                Text("Rise in").tag("rise")
                Text("Come into focus").tag("blur")
            }
            StudioMotionEditor()
            HStack {
                Text("Motion speed")
                Slider(value: $buildSpeed, in: 0.4...2.5, step: 0.1)
                Text(String(format: "%.1f×", buildSpeed)).monospacedDigit().foregroundStyle(.secondary)
                    .frame(width: 40, alignment: .trailing)
            }
        } header: {
            Text("Text and motion")
        } footer: {
            Text("The opening plays once each time Moxa starts. Motion speed sets the pace of the opening, cards, graphs and page changes. Hover effects for cards are under Settings ▸ Appearance.")
        }
        .onChange(of: signature) { Studio.bump() }
    }
}
