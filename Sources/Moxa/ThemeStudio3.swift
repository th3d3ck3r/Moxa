import SwiftUI
import AppKit

// MARK: - Motion settings

extension Studio {
    private static var ux: UserDefaults { .standard }

    /// "own" (the look's own opening), "bolt" (Moxa's bolt, like Soft) or "off".
    static var opening: String { ux.string(forKey: "st.opening") ?? "own" }
    /// Page changes: "blur", "slide" or "off".
    static var pages: String { ux.string(forKey: "st.pages") ?? "blur" }
    /// Graphs rise when a card appears.
    static var bars: Bool { ux.bool(forKey: "st.bars") }

    static let motionTextKeys = ["st.opening", "st.pages"]
    static let motionFlagKeys = ["st.bars"]
    static let motionDefaults: [String: Any] = ["st.opening": "own", "st.pages": "blur", "st.bars": true]
    static let motionPreset: [String: String] = ["st.opening": "own", "st.pages": "blur", "st.bars": "1"]

    /// Set once this launch's opening has played (or was skipped). "Replay opening" clears it.
    nonisolated(unsafe) static var openingPlayed = false

    /// Which opening plays: "bolt", "dusk", "smoke" or "lavender".
    static var openingKind: String {
        if opening == "bolt" { return "bolt" }
        switch base {
        case "smoke": return "smoke"
        case "lavender", "lavenderDark": return "lavender"
        default: return "dusk"
        }
    }

    /// True while an opening is due or playing in this launch.
    static var openingNow: Bool { !openingPlayed && on && opening != "off" && !Motion.reduce }

    /// How long cards wait so they arrive as the opening finishes, in seconds.
    static var openingCardDelay: Double {
        guard openingNow else { return 0 }
        let wait: Double
        switch openingKind {
        case "bolt": wait = 1.4
        case "smoke": wait = 1.2
        default: wait = 0.9
        }
        return wait / buildSpeed
    }

    /// How long the whole opening lasts, in seconds.
    static var openingLength: Double {
        let total: Double
        switch openingKind {
        case "bolt": total = 1.9
        case "smoke": total = 2.0
        case "lavender": total = 1.9
        default: total = 1.5
        }
        return total / buildSpeed
    }

    /// Lavender's opening is played by its side panel and tab bar themselves.
    static var lavenderOpening: Bool { openingNow && openingKind == "lavender" }

    /// The color behind Moxa's bolt in the studio looks.
    static var boltColor: Color { navStyle == "color" ? navColor : Color(nsColor: frameNS.blended(withFraction: 0.35, of: .black) ?? frameNS) }

    /// Plays the opening again (Theme editor ▸ Replay opening).
    static func replayOpening() {
        openingPlayed = false
        bump()
    }
}

// MARK: - The openings

/// Played over the main window once per launch in the studio looks.
struct StudioOpening: View {
    @Local private var stage = Studio.openingNow ? 0 : 3
    private let kind = Studio.openingKind

    var body: some View {
        GeometryReader { geo in
            if stage < 3 {
                switch kind {
                case "bolt": bolt(geo.size)
                case "smoke": smoke(geo.size)
                case "dusk": frost
                default: EmptyView()    // Lavender: the side panel and tab bar move by themselves
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onAppear(perform: start)
    }

    /// Dusk Glass: the window starts fully frosted, then clears to show your desktop.
    private var frost: some View {
        ZStack {
            StudioBlur(alpha: 1)
            Color.black.opacity(0.3)
        }
        .opacity(stage == 0 ? 1 : 0)
    }

    /// Smoke: grey clouds swell and drift across, then thin out over the frosted window.
    private func smoke(_ size: CGSize) -> some View {
        let spots: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (0.15, 0.25, 0.45, 1), (0.55, 0.15, 0.55, -1), (0.8, 0.65, 0.5, 1), (0.3, 0.75, 0.5, -1), (0.5, 0.48, 0.6, 1),
        ]
        return ZStack {
            Color(white: 0.42).opacity(stage == 1 ? 0.55 : 0)
            ForEach(Array(spots.enumerated()), id: \.offset) { _, s in
                let r = max(size.width, size.height) * s.2
                Circle()
                    .fill(RadialGradient(colors: [Color(white: 0.78).opacity(0.95), Color(white: 0.6).opacity(0)],
                                         center: .center, startRadius: 0, endRadius: r / 2))
                    .frame(width: r, height: r)
                    .blur(radius: 18)
                    .scaleEffect(stage == 0 ? 0.5 : 1.5)
                    .position(x: size.width * s.0 + (stage == 0 ? -40 : 40) * s.3,
                              y: size.height * s.1 + (stage == 0 ? 20 : -14))
                    .opacity(stage == 1 ? 1 : 0)
            }
        }
    }

    /// Moxa's bolt (as in Soft), in the look's own color.
    private func bolt(_ size: CGSize) -> some View {
        let corner = CGPoint(x: 34, y: 58)
        let middle = CGPoint(x: size.width / 2, y: size.height / 2)
        return ZStack {
            RevealHole(radius: stage >= 2 ? hypot(size.width, size.height) : 0, center: corner)
                .fill(Studio.boltColor, style: FillStyle(eoFill: true))
            Image(systemName: "bolt.fill")
                .font(.system(size: stage == 0 ? 34 : 15, weight: .bold))
                .foregroundStyle(.white)
                .position(stage == 0 ? middle : corner)
                .opacity(stage >= 2 ? 0 : 1)
        }
    }

    private func start() {
        guard stage == 0 else { return }
        let s = Studio.buildSpeed
        let total = Studio.openingLength
        switch kind {
        case "bolt":
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35 / s) {
                withAnimation(.spring(response: 0.55 / s, dampingFraction: 0.85)) { stage = 1 }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.95 / s) {
                withAnimation(.easeOut(duration: 0.85 / s)) { stage = 2 }
            }
        case "smoke":
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                withAnimation(.easeOut(duration: 1.2 / s)) { stage = 1 }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2 / s) {
                withAnimation(.easeInOut(duration: 0.75 / s)) { stage = 2 }
            }
        case "dusk":
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15 / s) {
                withAnimation(.easeOut(duration: 1.2 / s)) { stage = 1 }
            }
        default:
            break
        }
        // Marked as played at the end, so cards and graphs know to wait until then.
        DispatchQueue.main.asyncAfter(deadline: .now() + total) {
            Studio.openingPlayed = true
            stage = 3
        }
    }
}

/// True inside the main window while its opening is due, so only its cards and graphs wait
/// for it (not the menu bar panel or Settings).
struct StudioOpeningEnv: EnvironmentKey {
    static var defaultValue: Bool { false }
}

extension EnvironmentValues {
    var studioOpening: Bool {
        get { self[StudioOpeningEnv.self] }
        set { self[StudioOpeningEnv.self] = newValue }
    }
}

// MARK: - Keeping Settings and the menu bar panel in step with the look

struct LookKeyEnv: EnvironmentKey {
    static var defaultValue: String { "" }
}

extension EnvironmentValues {
    /// Changes whenever the look changes, so views that read it redraw with the new look.
    var lookKey: String {
        get { self[LookKeyEnv.self] }
        set { self[LookKeyEnv.self] = newValue }
    }
}

/// Watches every look setting. Windows that aren't rebuilt on their own (Settings and the
/// menu bar panel) use it so a new theme shows straight away, without restarting Moxa.
/// `rebuild` redraws everything inside (fine for the menu bar panel); without it only the
/// parts that draw the look redraw, so Settings keeps your page and anything you're dragging.
struct LookRefresh: ViewModifier {
    var rebuild: Bool
    @AppStorage("glass") private var glass = false
    @AppStorage("soft") private var soft = false
    @AppStorage("studio") private var studio = false
    @AppStorage("st.rev") private var rev = 0
    @AppStorage("accentHex") private var accentHex = Custom.defaultAccent
    @AppStorage("accentSource") private var accentSource = "custom"
    @AppStorage("appearance") private var appearance = "dark"
    @AppStorage("background") private var background = "maroon"
    @AppStorage("bgHex") private var bgHex = "1D1316"
    @AppStorage("cardTransparency") private var cardTransparency = 0.3
    @AppStorage("cornerRadius") private var cornerRadius = 12.0
    @AppStorage("softWash") private var softWash = 0.35
    @AppStorage("softWarmHex") private var softWarmHex = "F29A4A"
    @AppStorage("softShadow") private var softShadow = true

    private var key: String {
        "\(glass)|\(soft)|\(studio)|\(rev)|\(accentHex)|\(accentSource)|\(appearance)|\(background)|\(bgHex)|\(cardTransparency)|\(cornerRadius)|\(softWash)|\(softWarmHex)|\(softShadow)"
    }

    @ViewBuilder func body(content: Content) -> some View {
        if rebuild {
            content
                .id(key)
                .environment(\.lookKey, key)
                .tint(Color.crimson)
        } else {
            content
                .environment(\.lookKey, key)
                .tint(Color.crimson)
        }
    }
}

// MARK: - Theme editor: motion

struct StudioMotionEditor: View {
    @AppStorage("st.opening") private var opening = "own"
    @AppStorage("st.pages") private var pages = "blur"
    @AppStorage("st.bars") private var bars = true

    var body: some View {
        Picker("Opening", selection: $opening) {
            Text("The look's own").tag("own")
            Text("Moxa's bolt").tag("bolt")
            Text("Off").tag("off")
        }
        Picker("Page changes", selection: $pages) {
            Text("Blur").tag("blur")
            Text("Slide").tag("slide")
            Text("Instant").tag("off")
        }
        .pickerStyle(.segmented)
        Toggle("Graphs rise when a card appears", isOn: $bars)
        Button("Replay Opening") { Studio.replayOpening() }
            .disabled(opening == "off")
            .onChange(of: "\(opening)|\(pages)|\(bars)") { Studio.bump() }
    }
}
