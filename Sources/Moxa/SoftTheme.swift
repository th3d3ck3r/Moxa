import SwiftUI
import AppKit

extension Notification.Name {
    /// Asks the main window to show a page; the object is the page's name.
    static let moxaGoTo = Notification.Name("MoxaGoTo")
}

/// The Soft theme: a pale wash of your accent color fading to a warm tone, a dark pill-shaped
/// side rail, white cards with no outlines, rounded graphs and gentle motion.
enum Soft {
    private static var d: UserDefaults { .standard }

    static let defaults: [String: Any] = [
        "soft": false, "softWarmHex": "F29A4A", "softWash": 0.35, "softHero": true, "softShadow": true,
        "softOpening": true, "softGrow": true, "softBlur": true, "softSpeed": 1.0,
        "capsuleCount": 9, "tickCount": 26,
    ]

    static var on: Bool { d.bool(forKey: "soft") }
    static var hero: Bool { d.bool(forKey: "softHero") }
    static var shadow: Bool { d.bool(forKey: "softShadow") }
    static var opening: Bool { d.bool(forKey: "softOpening") }
    static var grow: Bool { d.bool(forKey: "softGrow") }
    static var blur: Bool { d.bool(forKey: "softBlur") }
    /// 1 is normal; higher is faster.
    static var speed: Double { max(0.4, d.double(forKey: "softSpeed")) }
    static var wash: CGFloat { CGFloat(min(1, max(0, d.double(forKey: "softWash")))) }
    static var capsules: Int { min(24, max(4, d.integer(forKey: "capsuleCount"))) }
    static var ticks: Int { min(60, max(12, d.integer(forKey: "tickCount"))) }

    // The palette is three colors: your accent (the tint), a dark version of it, and a warm second color.
    static var tintNS: NSColor { Custom.accentNS.usingColorSpace(.sRGB) ?? NSColor(srgbRed: 0.88, green: 0.14, blue: 0.25, alpha: 1) }
    static var warmNS: NSColor { NSColor(hex: d.string(forKey: "softWarmHex") ?? "") ?? NSColor(srgbRed: 0.95, green: 0.6, blue: 0.29, alpha: 1) }

    private static func mix(_ a: NSColor, _ fraction: CGFloat, _ b: NSColor) -> NSColor {
        a.blended(withFraction: fraction, of: b) ?? a
    }

    static var deepNS: NSColor {
        Look.dynamic(light: mix(tintNS, 0.70, .black), dark: mix(tintNS, 0.52, .black))
    }
    static var deep: Color { Color(nsColor: deepNS) }
    static var warm: Color { Color(nsColor: warmNS) }
    static var onDeep: Color { Color(white: 0.97) }
    /// The window background fades from this (a wash of the accent)...
    static var wash1: Color {
        Color(nsColor: Look.dynamic(light: mix(.white, 0.10 + wash * 0.40, tintNS), dark: mix(.black, 0.08 + wash * 0.30, tintNS)))
    }
    /// ...to this (a wash of the warm color).
    static var wash2: Color {
        Color(nsColor: Look.dynamic(light: mix(.white, 0.08 + wash * 0.28, warmNS), dark: mix(.black, 0.06 + wash * 0.18, warmNS)))
    }
    static var card: Color {
        Color(nsColor: Look.dynamic(light: .white, dark: mix(NSColor(white: 0.13, alpha: 1), 0.12, tintNS)))
    }

    /// Pages cross over with a blur in this theme.
    static var pageTransition: AnyTransition {
        if Studio.on && !Motion.reduce {
            // Theme editor ▸ Text and motion ▸ Page changes.
            switch Studio.pages {
            case "off":
                return .identity
            case "slide":
                return .asymmetric(insertion: .opacity.combined(with: .offset(x: 28)),
                                   removal: .opacity.combined(with: .offset(x: -28)))
            default:
                return .modifier(active: BlurFade(radius: 10, opacity: 0), identity: BlurFade(radius: 0, opacity: 1))
            }
        }
        guard on, blur, !Motion.reduce else {
            return .asymmetric(insertion: .opacity.combined(with: .offset(y: 14)), removal: .opacity)
        }
        return .modifier(active: BlurFade(radius: 10, opacity: 0), identity: BlurFade(radius: 0, opacity: 1))
    }

    /// Bars rise one after another when a graph first appears.
    /// True when graphs should rise as they appear: Soft with Grow on, or a studio look
    /// with "Graphs rise" on.
    static var growsBars: Bool { !Motion.reduce && ((on && grow) || (Studio.on && Studio.bars)) }

    static func growAnimation(_ index: Int, pill: Bool, opening: Bool = false) -> Animation? {
        guard growsBars else { return nil }
        let s = Studio.on ? Studio.buildSpeed : speed
        // During a studio opening, graphs wait until their cards arrive.
        let wait = Studio.on && opening ? Studio.openingCardDelay + 0.12 / s : 0
        return .spring(response: 0.7 / s, dampingFraction: 0.82).delay(wait + Double(index) * (pill ? 0.06 : 0.018) / s)
    }
}

struct BlurFade: ViewModifier {
    let radius: CGFloat
    let opacity: Double
    func body(content: Content) -> some View { content.blur(radius: radius).opacity(opacity) }
}

// MARK: - Side rail

/// A dark pill down the left edge with one icon per page. The marker slides to the page you pick.
struct SoftRail: View {
    @Binding var pane: Pane
    @Namespace private var marker
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(spacing: 6) {
            ForEach(Array(Pane.allCases.enumerated()), id: \.element) { index, p in
                Button {
                    withAnimation(Motion.spring) { pane = p }
                } label: {
                    ZStack {
                        if pane == p {
                            Circle().fill(Color.crimson).matchedGeometryEffect(id: "marker", in: marker)
                        }
                        Image(systemName: p.icon)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(pane == p ? Color.white : Soft.onDeep.opacity(0.72))
                    }
                    .frame(width: 30, height: 30)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(p.rawValue)
                .modifier(RailShortcut(index: index))
            }
            Spacer(minLength: 0)
            Button { openSettings() } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Soft.onDeep.opacity(0.72))
                    .frame(width: 30, height: 30)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Settings")
        }
        .padding(.vertical, 10)
        .frame(width: 44)
        .background(Capsule().fill(Soft.deep))
        .padding(.leading, 12)
        .padding(.bottom, 12)
        .padding(.top, 40)          // clear of the window's close, minimise and zoom buttons
    }
}

/// ⌘1 to ⌘9 for the first nine pages.
private struct RailShortcut: ViewModifier {
    let index: Int
    func body(content: Content) -> some View {
        if index < 9 {
            content.keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
        } else {
            content
        }
    }
}

// MARK: - Opening sequence

/// A full rectangle with a round hole that grows from a corner.
struct RevealHole: Shape {
    var radius: CGFloat
    var center: CGPoint
    var animatableData: CGFloat {
        get { radius }
        set { radius = newValue }
    }
    func path(in rect: CGRect) -> Path {
        var p = Path(rect)
        p.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        return p
    }
}

/// Whether the opening has already played since Moxa launched.
nonisolated(unsafe) private var softOpeningPlayed = false

/// Played once when the window first opens: the logo moves from the middle to the corner,
/// then the app is revealed through a circle growing out from it.
struct SoftOpening: View {
    @Local private var stage = softOpeningPlayed || !Soft.opening || Motion.reduce ? 3 : 0

    var body: some View {
        GeometryReader { geo in
            if stage < 3 {
                let corner = CGPoint(x: 34, y: 58)
                let middle = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
                ZStack {
                    RevealHole(radius: stage >= 2 ? hypot(geo.size.width, geo.size.height) : 0, center: corner)
                        .fill(Soft.deep, style: FillStyle(eoFill: true))
                    Image(systemName: "bolt.fill")
                        .font(.system(size: stage == 0 ? 34 : 15, weight: .bold))
                        .foregroundStyle(Soft.onDeep)
                        .position(stage == 0 ? middle : corner)
                        .opacity(stage >= 2 ? 0 : 1)
                }
            }
        }
        .allowsHitTesting(false)
        .onAppear {
            guard stage == 0 else { return }
            softOpeningPlayed = true
            let s = Soft.speed
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35 / s) {
                withAnimation(.spring(response: 0.55 / s, dampingFraction: 0.85)) { stage = 1 }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.95 / s) {
                withAnimation(.easeOut(duration: 0.85 / s)) { stage = 2 }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.9 / s) { stage = 3 }
        }
    }
}

// MARK: - Headline card

/// The dark card at the top of the Status page: one sentence on how the Mac is doing, with
/// the key word in italic, and one action that fits.
struct SoftHero: View {
    @ObservedObject var model: StatusModel

    var state: (lead: String, word: String, detail: String, action: String?, page: String?) {
        let total = max(model.diskTotal, 1)
        if model.diskTotal > 0, Double(model.diskFree) / Double(total) < 0.1 {
            return ("Your Mac is", "low on space", "Only \(formatBytes(model.diskFree)) is free on your startup disk.", "Free up space", "Clean")
        }
        if let temp = model.cpuTemp, temp >= 90 {
            return ("Your Mac is running", "hot", "The processor is at \(formatTemp(temp)).", nil, nil)
        }
        if (model.cpu.last ?? 0) >= 0.85 {
            let top = model.processes.max { $0.cpu < $1.cpu }?.name
            return ("Your Mac is working", "hard", top.map { "\($0) is using the most right now." } ?? "The processor is busy.", nil, nil)
        }
        if model.memTotal > 0, Double(model.memUsed) / Double(model.memTotal) >= 0.9 {
            return ("Your Mac is", "short on memory", "Closing an app or two will help.", nil, nil)
        }
        return ("Your Mac is running", "smoothly", "Nothing is slowing it down right now.", "Free up space", "Clean")
    }

    var body: some View {
        let s = state
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                (Text(s.lead + " ").font(.system(size: 20, weight: .medium))
                 + Text(s.word).font(.system(size: 21, design: .serif).italic()).foregroundColor(Soft.warm))
                Text(s.detail).font(.callout).opacity(0.78)
            }
            Spacer(minLength: 12)
            if let action = s.action, let page = s.page {
                Button(action) {
                    NotificationCenter.default.post(name: .moxaGoTo, object: page)
                }
                .buttonStyle(.plain)
                .font(.callout.weight(.medium))
                .foregroundStyle(Soft.deep)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(Capsule().fill(Soft.warm))
            }
        }
        .foregroundStyle(Soft.onDeep)
        .padding(.horizontal, 20).padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Custom.cornerRadius).fill(Soft.deep))
    }
}

// MARK: - Capsule bars and tick strips

/// A graph made of rounded bars: wide capsules, or a strip of thin ticks. Readings are
/// grouped so the newest bar is on the right and drawn at full strength; older bars are pale.
struct SparkPills: View {
    let values: [Double]
    let capacity: Int
    let count: Int
    let color: Color
    let pill: Bool
    @Local private var grown = !Soft.growsBars
    @Environment(\.studioOpening) private var opening
    @Environment(\.cardLive) private var live

    private var bars: [Double] {
        let window = Array(values.suffix(max(capacity, 1)))
        let per = max(1, capacity / max(count, 1))          // readings per bar
        var out: [Double] = []
        var end = window.count
        while out.count < count {
            if end <= 0 {
                out.append(0)
            } else {
                let start = max(0, end - per)
                let slice = window[start..<end]
                out.append(slice.reduce(0, +) / Double(slice.count))
                end = start
            }
        }
        return out.reversed()
    }

    var body: some View {
        GeometryReader { geo in
            let gap: CGFloat = pill ? 4 : 2
            let width = max(1, (geo.size.width - gap * CGFloat(count - 1)) / CGFloat(count))
            HStack(alignment: .bottom, spacing: gap) {
                ForEach(Array(bars.enumerated()), id: \.offset) { index, value in
                    RoundedRectangle(cornerRadius: pill ? width / 2 : 1.5)
                        .fill(index == count - 1 ? color : color.opacity(0.3))
                        .frame(width: width,
                               height: max(pill ? min(width, geo.size.height) : 2,
                                           geo.size.height * min(max(value, 0), 1) * (grown ? 1 : 0)))
                        .animation(Soft.growAnimation(index, pill: pill, opening: opening), value: grown)
                        .animation(live && !VizEngine.shared.hasPriority ? Motion.smooth : nil, value: value)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
        }
        .onAppear { grown = true }
    }
}

// MARK: - Settings ▸ Themes ▸ Soft

struct SoftSettings: View {
    @AppStorage("softWarmHex") private var warmHex = "F29A4A"
    @AppStorage("softWash") private var wash = 0.35
    @AppStorage("softHero") private var hero = true
    @AppStorage("softShadow") private var shadow = true
    @AppStorage("softOpening") private var opening = true
    @AppStorage("softGrow") private var grow = true
    @AppStorage("softBlur") private var blur = true
    @AppStorage("softSpeed") private var speed = 1.0
    @AppStorage("graphStyle") private var graphStyle = "fill"
    @AppStorage("capsuleCount") private var capsules = 9
    @AppStorage("tickCount") private var ticks = 26

    var body: some View {
        Group {
            Section {
                ColorPicker("Second color", selection: Binding(
                    get: { Color(nsColor: NSColor(hex: warmHex) ?? .systemOrange) },
                    set: { warmHex = NSColor($0).hexString }), supportsOpacity: false)
                HStack {
                    Text("Background color strength")
                    Slider(value: $wash, in: 0...1, step: 0.05)
                }
                Toggle("Headline card on the Status page", isOn: $hero)
                Toggle("Soft shadow under cards", isOn: $shadow)
            } header: {
                Text("Soft theme")
            } footer: {
                Text("The main color is your accent color, set above. The side rail and headline card use a dark version of it; the second color is used for highlights and buttons.")
            }
            Section {
                Picker("Graphs", selection: $graphStyle) {
                    Text("Capsules").tag("capsules")
                    Text("Ticks").tag("ticks")
                    Text("Line").tag("line")
                    Text("Line + fill").tag("fill")
                    Text("Bars").tag("bars")
                }
                if graphStyle == "capsules" {
                    Stepper("\(capsules) capsules", value: $capsules, in: 4...24)
                }
                if graphStyle == "ticks" {
                    Stepper("\(ticks) ticks", value: $ticks, in: 12...60, step: 2)
                }
            } header: {
                Text("Graphs")
            } footer: {
                Text("One choice for every graph in the app, so they always match. It's the same setting as Settings ▸ Graphs.")
            }
            Section {
                Toggle("Opening: logo, then a circle reveals the app", isOn: $opening)
                Toggle("Bars rise one after another", isOn: $grow)
                Toggle("Pages change with a blur", isOn: $blur)
                Picker("Speed", selection: $speed) {
                    Text("Slow").tag(0.6)
                    Text("Normal").tag(1.0)
                    Text("Fast").tag(1.6)
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Motion")
            } footer: {
                Text("The opening plays once, when Moxa's window first opens. Turning off Animations, or Reduce Motion in System Settings, switches all of this off.")
            }
        }
    }
}
