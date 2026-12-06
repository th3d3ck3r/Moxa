import SwiftUI
import AppKit

func formatBytes(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

/// RAM in binary units, matching About This Mac and Activity Monitor.
func formatMemory(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .memory)
}

func tildePath(_ url: URL) -> String {
    url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
}

enum FileSizer {
    /// Total allocated size of a file or folder. Synchronous: call it off the main thread.
    static func size(of url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue {
            return Int64((try? url.resourceValues(forKeys: keys).totalFileAllocatedSize) ?? 0)
        }
        guard let walker = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: Array(keys), options: [],
            errorHandler: { _, _ in true }) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in walker {
            if let v = try? file.resourceValues(forKeys: keys), v.isRegularFile == true {
                total += Int64(v.totalFileAllocatedSize ?? 0)
            }
        }
        return total
    }
}

struct Header: View {
    let title: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 26, weight: .bold))
            Text(subtitle).foregroundStyle(.secondary)
        }
    }
}

struct LogView: View {
    let text: String
    let placeholder: String
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                Text(text.isEmpty ? placeholder : text)
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(text.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(12)
                Color.clear.frame(height: 1).id("end")
            }
            .moxaSurface(Custom.cornerRadius)
            .overlay(RoundedRectangle(cornerRadius: Custom.cornerRadius).stroke(Color.moxaOutline))
            .onChange(of: text) { proxy.scrollTo("end", anchor: .bottom) }
        }
    }
}

struct MissingCLIView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("The mo command isn’t installed", systemImage: "exclamationmark.triangle")
                .font(.headline)
            Text("This tab uses the free, open-source Mole CLI. Builds made with make-app.sh include it; otherwise install it with Homebrew, then switch tabs and come back.")
                .foregroundStyle(.secondary)
            HStack {
                Text("brew install mole")
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
                Button("Install in Terminal") { MoCLI.runInTerminal("brew install mole") }
            }
        }
        .padding(16)
        .moxaSurface(Custom.cornerRadius)
    }
}

/// A stand-in for SwiftUI's @State. With only the Command Line Tools installed (no full
/// Xcode), newer macOS SDKs can't expand the @State macro, so Moxa keeps view state
/// in a tiny observable box held by @StateObject instead. It behaves the same way.
final class LocalBox<Value>: ObservableObject {
    @Published var value: Value
    init(_ value: Value) { self.value = value }
}

@propertyWrapper
struct Local<Value>: DynamicProperty {
    @StateObject private var box: LocalBox<Value>

    init(wrappedValue: Value) {
        _box = StateObject(wrappedValue: LocalBox(wrappedValue))
    }

    var wrappedValue: Value {
        get { box.value }
        nonmutating set { box.value = newValue }
    }

    var projectedValue: Binding<Value> {
        Binding(get: { box.value }, set: { box.value = $0 })
    }
}

// MARK: - Moxa look: dark and crimson

extension Color {
    // Maroon colors sampled from the menu bar panel; near-black when Background is Black.
    // Every theme has a light and a dark version; these switch by themselves.
    private static func pair(dark: NSColor, light: NSColor) -> Color { Color(nsColor: Look.dynamic(light: light, dark: dark)) }

    static var moxaTop: Color {
        Custom.blackBackground ? pair(dark: NSColor(white: 0.075, alpha: 1), light: NSColor(white: 0.97, alpha: 1))
            : pair(dark: Look.rgb(36, 20, 24), light: Look.rgb(252, 245, 246))
    }
    static var moxaBottom: Color {
        Custom.blackBackground ? pair(dark: NSColor(white: 0.04, alpha: 1), light: NSColor(white: 0.93, alpha: 1))
            : pair(dark: Look.rgb(23, 18, 20), light: Look.rgb(241, 233, 235))
    }
    static var moxaBackground: Color {
        Custom.blackBackground ? pair(dark: NSColor(white: 0.055, alpha: 1), light: NSColor(white: 0.95, alpha: 1))
            : pair(dark: Look.rgb(29, 19, 22), light: Look.rgb(247, 239, 241))
    }
    static var moxaSidebar: Color {
        // Soft: the Settings sidebar is a translucent panel on the wash, not a solid block.
        if Look.soft { return Soft.card.opacity(0.55) }
        return Custom.blackBackground ? pair(dark: NSColor(white: 0.06, alpha: 1), light: NSColor(white: 0.92, alpha: 1))
            : pair(dark: Look.rgb(22, 15, 18), light: Look.rgb(238, 229, 231))
    }
    static var moxaCard: Color {
        let base = Custom.blackBackground ? pair(dark: NSColor(white: 0.12, alpha: 1), light: NSColor(white: 1, alpha: 1))
            : pair(dark: Look.rgb(44, 27, 31), light: Look.rgb(255, 251, 251))
        // Card transparency from Customize, so backgrounds show through behind the stats.
        return base.opacity(1 - Custom.cardTransparency)
    }
    /// Liquid Glass uses a faint system outline; other themes a soft accent outline.
    static var moxaOutline: Color {
        if Studio.on {
            let b = CGFloat(Studio.border)
            return Color(nsColor: Look.dynamic(light: NSColor.black.withAlphaComponent(b * 0.6),
                                               dark: NSColor.white.withAlphaComponent(b)))
        }
        return Look.glass ? Color.primary.opacity(0.1) : (Look.soft ? Color.clear : Color.crimson.opacity(0.32))
    }
}

/// Rounded dark card with a soft crimson outline, used on every screen.
struct MoxaCard: ViewModifier {
    var padding: CGFloat? = nil
    @Environment(\.lookKey) private var lookKey
    func body(content: Content) -> some View {
        let _ = lookKey
        return content
            .padding(padding ?? Custom.cardPadding)
            .moxaSurface(Custom.cornerRadius)
            .overlay(RoundedRectangle(cornerRadius: Custom.cornerRadius).stroke(Color.moxaOutline, lineWidth: 1))
    }
}

extension View {
    func moxaCard(padding: CGFloat? = nil) -> some View { modifier(MoxaCard(padding: padding)) }
}

/// The menu bar panel's background, used everywhere: warm maroon-black fading darker
/// toward the bottom, with a touch more warmth in the top-right corner.
struct MoxaBackground: View {
    /// Read so this redraws when the look changes (see LookRefresh).
    @Environment(\.lookKey) private var lookKey

    var body: some View {
        let _ = lookKey
        if Look.glass {
            // Glass shows the window (or the menu bar panel's own glass) behind it.
            Color.clear.ignoresSafeArea()
        } else if Studio.on {
            // The window itself draws the see-through glass (StudioWindowBackground).
            Color.clear.ignoresSafeArea()
        } else if Look.soft {
            // A wash of the accent fading to a wash of the second color.
            LinearGradient(colors: [Soft.wash1, Soft.wash2], startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
        } else {
            themed
        }
    }

    private var themed: some View {
        ZStack {
            LinearGradient(colors: [.moxaTop, .moxaBottom], startPoint: .top, endPoint: .bottom)
            switch Custom.background {
            case "black":
                EmptyView()
            case "solid":
                Color(nsColor: Look.dynamic(light: Custom.bgSolidNS.blended(withFraction: 0.85, of: .white) ?? .white,
                                            dark: Custom.bgSolidNS))
            case "ember", "aurora", "pulse", "grid", "particles":
                AnimatedBackdrop(style: Custom.background)
            default:
                RadialGradient(colors: [Color(nsColor: Look.dynamic(light: Look.rgb(255, 228, 232), dark: Look.rgb(40, 21, 24))).opacity(0.9), .clear],
                               center: .topTrailing, startRadius: 0, endRadius: 500)
            }
        }
        .ignoresSafeArea()
    }
}

/// One of the five animated backgrounds, redrawn about 30 times a second and tinted with
/// the accent color. Holds still when Reduce motion is on.
struct AnimatedBackdrop: View {
    let style: String

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: Motion.reduce)) { timeline in
            Canvas { context, size in
                let t = Motion.reduce ? 0 : timeline.date.timeIntervalSinceReferenceDate
                Backdrops.draw(style, &context, size: size, time: t, accent: Custom.accent)
            }
        }
    }
}

enum Backdrops {
    private static func fract(_ v: Double) -> Double { v - floor(v) }

    static func draw(_ style: String, _ gc: inout GraphicsContext, size: CGSize, time t: Double, accent: Color) {
        let w = Double(size.width), h = Double(size.height)
        guard w > 0, h > 0 else { return }
        let k = Custom.bgStrength
        switch style {
        case "ember":
            // Five soft glows drifting slowly around the window.
            for i in 0..<5 {
                let f = Double(i)
                let x = w * (0.5 + 0.38 * sin(t * 0.07 * (1 + f * 0.3) + f * 1.7))
                let y = h * (0.5 + 0.35 * cos(t * 0.05 * (1 + f * 0.25) + f * 2.3))
                let r = max(w, h) * (0.22 + 0.06 * sin(t * 0.3 + f))
                gc.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                        with: .radialGradient(Gradient(colors: [accent.opacity(0.55 * k), .clear]),
                                              center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r))
            }
        case "aurora":
            // Three flowing curtains of light, each moving at its own pace.
            for i in 0..<3 {
                let f = Double(i)
                let base = h * (0.25 + 0.2 * f)
                var p = Path()
                p.move(to: CGPoint(x: 0, y: h))
                for step in 0...60 {
                    let x = w * Double(step) / 60
                    let y = base + 40 * sin(x / w * 6 + t * (0.4 + f * 0.15) + f * 2)
                        + 20 * sin(x / w * 13 - t * 0.3)
                    p.addLine(to: CGPoint(x: x, y: y))
                }
                p.addLine(to: CGPoint(x: w, y: h))
                p.closeSubpath()
                gc.fill(p, with: .linearGradient(Gradient(colors: [accent.opacity(0.5 * k), .clear]),
                                                 startPoint: CGPoint(x: 0, y: base - 60),
                                                 endPoint: CGPoint(x: 0, y: base + 220)))
            }
        case "pulse":
            // A glow in the top corner that slowly breathes, with a softer echo opposite.
            let breathe = 0.5 + 0.5 * sin(t * 1.2)
            let all = Path(CGRect(x: 0, y: 0, width: w, height: h))
            gc.fill(all, with: .radialGradient(Gradient(colors: [accent.opacity((0.3 + 0.4 * breathe) * k), .clear]),
                                               center: CGPoint(x: w, y: 0), startRadius: 0,
                                               endRadius: max(w, h) * (0.55 + 0.1 * breathe)))
            gc.fill(all, with: .radialGradient(Gradient(colors: [accent.opacity((0.12 + 0.2 * (1 - breathe)) * k), .clear]),
                                               center: CGPoint(x: 0, y: h), startRadius: 0,
                                               endRadius: max(w, h) * 0.45))
        case "grid":
            // A faint grid drifting diagonally, fading toward the edges.
            let spacing = 28.0
            let shift = (t * 8).truncatingRemainder(dividingBy: spacing)
            var p = Path()
            var x = -spacing + shift
            while x < w + spacing {
                p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: h))
                x += spacing
            }
            var y = -spacing + shift
            while y < h + spacing {
                p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: w, y: y))
                y += spacing
            }
            gc.stroke(p, with: .color(accent.opacity(0.4 * k)), lineWidth: 1)
            gc.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)),
                    with: .radialGradient(Gradient(colors: [.clear, Color.moxaBottom.opacity(0.85)]),
                                          center: CGPoint(x: w / 2, y: h / 2),
                                          startRadius: min(w, h) * 0.2, endRadius: max(w, h) * 0.75))
        case "particles":
            // Fine glitter: many tiny specks twinkling in place with a slight drift.
            for i in 0..<220 {
                let f = Double(i)
                let a = fract(sin(f * 12.9898) * 43758.5453)
                let b = fract(sin(f * 78.233) * 12543.1234)
                let c = fract(sin(f * 39.425) * 24634.6345)
                let x = a * w + 6 * sin(t * 0.2 + f)
                let y = b * h + 6 * cos(t * 0.17 + f * 1.3)
                let twinkle = pow(0.5 + 0.5 * sin(t * (1.5 + 3 * c) + f * 2.1), 3)
                let r = 0.5 + 1.3 * c
                gc.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                        with: .color(accent.opacity(min(1, 1.2 * k) * twinkle)))
            }
        default:
            break
        }
    }
}

// MARK: - Motion

/// One set of animations for the whole app, so everything moves the same way.
/// Honours System Settings ▸ Accessibility ▸ Display ▸ Reduce motion.
enum Motion {
    /// True when Reduce motion is on in macOS, or Animations is off in Moxa's settings.
    static var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || !Custom.animationsOn }
    /// Springy but settled: tab switches, reordering, selections.
    static var spring: Animation {
        reduce ? .linear(duration: 0) : .spring(response: 0.42, dampingFraction: 0.86)
    }
    /// Gentle glide for live numbers and bars.
    static var smooth: Animation { reduce ? .linear(duration: 0) : .easeInOut(duration: 0.5) }
    /// Quick response to the pointer.
    static var quick: Animation { reduce ? .linear(duration: 0) : .easeOut(duration: 0.18) }
}

/// Fades a view up into place the first time it appears, with an optional stagger.
struct AppearIn: ViewModifier {
    var delay: Double = 0
    @Local var shown = false
    @Environment(\.studioOpening) private var opening

    /// "classic" outside the studio looks; there, the style chosen in the Theme editor.
    private var style: String { Studio.on ? Studio.build : "classic" }

    func body(content: Content) -> some View {
        let still = shown || Motion.reduce || style == "off"
        return content
            .opacity(shown || style == "off" ? 1 : 0)
            .offset(y: still || !(style == "classic" || style == "rise") ? 0 : 12)
            .scaleEffect(still || style != "classic" ? 1 : 0.985)
            .blur(radius: still || style != "blur" ? 0 : 8)
            .onAppear {
                guard !shown else { return }
                if style == "off" { shown = true; return }
                let speed = Studio.on ? Studio.buildSpeed : 1
                let base: Animation = Studio.on ? .easeOut(duration: 0.45 / speed) : Motion.spring
                // In a studio look's opening, cards arrive as the opening finishes.
                let wait = Studio.on && opening ? Studio.openingCardDelay : 0
                withAnimation(base.delay(Motion.reduce ? 0 : wait + delay / speed)) { shown = true }
            }
    }
}

extension View {
    func appearIn(delay: Double = 0) -> some View { modifier(AppearIn(delay: delay)) }

    /// Digits roll smoothly when a number changes (macOS 14 and later).
    @ViewBuilder func numericTransition() -> some View {
        if #available(macOS 14, *) { self.contentTransition(.numericText()) } else { self }
    }
}

// MARK: - Buttons in the Moxa look

/// Dark card button with an accent outline. `prominent` fills it with the accent color.
struct MoxaButtonStyle: ButtonStyle {
    var prominent = false
    var selected = false
    var stretch = false

    func makeBody(configuration: Configuration) -> some View {
        let filled = prominent || selected
        return configuration.label
            .font(.callout.weight(.medium))
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .frame(maxWidth: stretch ? .infinity : nil)
            .background(RoundedRectangle(cornerRadius: 7).fill(filled ? Color.crimson : Color.moxaCard))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(filled ? Color.clear : Color.moxaOutline, lineWidth: 1))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Rectangle())
            .animation(Motion.quick, value: selected)
    }
}


/// Graph line through every point. With Smooth curves on, it's a gentle curve that still
/// passes through each reading (nothing averaged away), kept between minY and maxY so it
/// never overshoots the graph.
func graphPath(_ pts: [NSPoint], minY: CGFloat, maxY: CGFloat) -> NSBezierPath {
    let path = NSBezierPath()
    guard let first = pts.first else { return path }
    path.move(to: first)
    guard Custom.smoothCurves, pts.count > 2 else {
        for p in pts.dropFirst() { path.line(to: p) }
        return path
    }
    func clamp(_ y: CGFloat) -> CGFloat { min(max(y, minY), maxY) }
    for i in 0..<(pts.count - 1) {
        let p0 = pts[max(i - 1, 0)], p1 = pts[i], p2 = pts[i + 1], p3 = pts[min(i + 2, pts.count - 1)]
        let c1 = NSPoint(x: p1.x + (p2.x - p0.x) / 6, y: clamp(p1.y + (p2.y - p0.y) / 6))
        let c2 = NSPoint(x: p2.x - (p3.x - p1.x) / 6, y: clamp(p2.y - (p3.y - p1.y) / 6))
        path.curve(to: p2, controlPoint1: c1, controlPoint2: c2)
    }
    return path
}


/// The small outlined plug shown next to a battery while it charges. Fits the symbol
/// inside `rect`, drawing correctly in flipped contexts too.
func drawPlugSymbol(in rect: NSRect, color: NSColor) {
    let config = NSImage.SymbolConfiguration(pointSize: rect.height, weight: .semibold)
        .applying(.init(paletteColors: [color]))
    guard let image = NSImage(systemSymbolName: "powerplug", accessibilityDescription: "Charging")?
        .withSymbolConfiguration(config), image.size.width > 0, image.size.height > 0 else { return }
    let scale = min(rect.width / image.size.width, rect.height / image.size.height)
    let w = image.size.width * scale, h = image.size.height * scale
    image.draw(in: NSRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h),
               from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
}


/// Text with any "⚡︎" (charging) shown as a small outlined plug, sized and colored to
/// match the surrounding text.
/// The Mac's own battery uses the "🔋" marker instead: while plugged in, the plug replaces
/// the percentage and is colored by charge (green, yellow, orange).
func withPlug(_ text: String, _ attrs: [NSAttributedString.Key: Any]) -> NSAttributedString {
    if text.contains("🔋") {
        let font = attrs[.font] as? NSFont ?? NSFont.systemFont(ofSize: 10)
        let digits = text.filter { $0.isNumber }
        let level = (Double(digits) ?? 100) / 100
        let config = NSImage.SymbolConfiguration(pointSize: font.pointSize, weight: .semibold)
            .applying(.init(paletteColors: [BatteryColors.ns(level: level, charging: false)]))
        guard let image = NSImage(systemSymbolName: "powerplug", accessibilityDescription: "Plugged in")?
            .withSymbolConfiguration(config) else {
            return NSAttributedString(string: text.replacingOccurrences(of: "🔋", with: ""), attributes: attrs)
        }
        let attachment = NSTextAttachment()
        attachment.image = image
        // Needed for the image to draw when text is drawn directly (Control Strip, menu bar).
        attachment.attachmentCell = NSTextAttachmentCell(imageCell: image)
        attachment.bounds = NSRect(x: 0, y: (font.capHeight - image.size.height) / 2,
                                   width: image.size.width, height: image.size.height)
        return NSAttributedString(attachment: attachment)
    }
    guard text.contains("⚡︎") else { return NSAttributedString(string: text, attributes: attrs) }
    let out = NSMutableAttributedString(string: text.replacingOccurrences(of: "⚡︎", with: ""), attributes: attrs)
    let font = attrs[.font] as? NSFont ?? NSFont.systemFont(ofSize: 10)
    let color = attrs[.foregroundColor] as? NSColor ?? .white
    let config = NSImage.SymbolConfiguration(pointSize: font.pointSize * 0.85, weight: .semibold)
        .applying(.init(paletteColors: [color]))
    if let image = NSImage(systemSymbolName: "powerplug", accessibilityDescription: "Charging")?
        .withSymbolConfiguration(config) {
        let attachment = NSTextAttachment()
        attachment.image = image
        // Needed for the image to draw when text is drawn directly (Control Strip, menu bar).
        attachment.attachmentCell = NSTextAttachmentCell(imageCell: image)
        attachment.bounds = NSRect(x: 0, y: (font.capHeight - image.size.height) / 2,
                                   width: image.size.width, height: image.size.height)
        out.append(NSAttributedString(string: " ", attributes: attrs))
        out.append(NSAttributedString(attachment: attachment))
    }
    return out
}


/// Color for core `i` of `count` in a combined graph: a rainbow spread, or shades of the
/// accent color (Settings ▸ Graphs ▸ Core colors).
func coreColorNS(_ i: Int, _ count: Int) -> NSColor {
    let n = CGFloat(max(count, 1))
    if UserDefaults.standard.string(forKey: "coreColors") == "accent" {
        return Custom.accentNS.blended(withFraction: CGFloat(i) / n * 0.75, of: .white) ?? Custom.accentNS
    }
    return NSColor(hue: CGFloat(i) / n, saturation: 0.65, brightness: 1, alpha: 1)
}

/// Several series as lines in one graph, each in its own core color. `flipped` is true
/// when y grows downward (Touch Bar images, menu bar).
func drawMultiLines(_ series: [[Double]], in rect: NSRect, slots: Int, flipped: Bool, template: Bool = false) {
    for (i, values) in series.enumerated() where values.count > 1 {
        let total = max(slots, values.count)
        let step = rect.width / CGFloat(max(total - 1, 1))
        let offset = total - values.count
        let pts = values.enumerated().map { j, v -> NSPoint in
            let h = rect.height * CGFloat(min(max(v, 0), 1))
            return NSPoint(x: rect.minX + CGFloat(j + offset) * step, y: flipped ? rect.maxY - h : rect.minY + h)
        }
        let path = graphPath(pts, minY: rect.minY, maxY: rect.maxY)
        path.lineWidth = 1
        (template ? NSColor.black.withAlphaComponent(0.85) : coreColorNS(i, series.count)).setStroke()
        path.stroke()
    }
}

/// Every core as its own colored line in one graph, with a small key underneath.
struct MultiCoreGraph: View {
    let cores: [[Double]]
    let samples: Int
    var showKey = true

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Canvas { context, size in
                for (i, all) in cores.enumerated() {
                    let values = Array(all.suffix(samples))
                    guard values.count > 1 else { continue }
                    let total = max(samples, values.count)
                    let step = size.width / CGFloat(max(total - 1, 1))
                    let offset = total - values.count
                    let pts = values.enumerated().map { j, v in
                        NSPoint(x: CGFloat(j + offset) * step, y: size.height - size.height * CGFloat(min(max(v, 0), 1)))
                    }
                    let path = graphPath(pts, minY: 0, maxY: size.height)
                    context.stroke(Path(path.cgPath), with: .color(Color(nsColor: coreColorNS(i, cores.count))),
                                   lineWidth: 1.4)
                }
            }
            if showKey && !cores.isEmpty {
                HStack(spacing: 8) {
                    ForEach(cores.indices, id: \.self) { i in
                        HStack(spacing: 3) {
                            Circle().fill(Color(nsColor: coreColorNS(i, cores.count))).frame(width: 6, height: 6)
                            Text("\(i + 1)").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}


/// Loading and saving Moxa's history files without losing them.
enum SafeFile {
    private static let queue = DispatchQueue(label: "moxa.save", qos: .utility)

    /// Packs and writes a history file off the main thread. Saves run one at a time, in order.
    static func save<T: Encodable>(_ value: T, to url: URL) {
        queue.async {
            guard let data = try? JSONEncoder().encode(value) else { return }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    /// Waits for any save still in progress (called as Moxa quits, so nothing is lost).
    static func flush() { queue.sync {} }

    /// Reads a saved file. If it exists but can't be read, it's moved aside (kept, with
    /// "unreadable" in its name) rather than silently replaced by an empty history.
    static func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        if let value = try? JSONDecoder().decode(type, from: data) { return value }
        let aside = url.deletingPathExtension()
            .appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: url, to: aside)
        return nil
    }
}
