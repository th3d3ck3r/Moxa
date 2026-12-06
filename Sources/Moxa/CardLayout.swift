import SwiftUI
import AppKit

// MARK: - Settings

/// Settings ▸ Appearance ▸ Cards & Layout.
enum CardSettings {
    private static var d: UserDefaults { .standard }

    static let defaults: [String: Any] = [
        "scrollGutter": "auto", "cardHover": "grow", "cardResize": true, "cardHandle": true, "cardMenu": true,
        "cardMaxSpan": "3x3", "cardShrink": true, "cardPacking": "tight", "cardExtras": true,
        "hostResizable": true, "cardSizes": "", "hostCardSizes": "", "cardResizePreview": "live", "cardEdges": true,
        "graphsFrontOnly": false, "cardDescriptions": true, "cardBigNumber": "now", "cardFooter": true, "cardGrid": true,
    ]

    /// Room kept beside the scroll bar so it never covers cards.
    static var gutter: CGFloat {
        switch d.string(forKey: "scrollGutter") {
        case "extra": return 24
        case "none": return 0
        default: return 14
        }
    }
    static var hover: String { d.string(forKey: "cardHover") ?? "grow" }
    static var resizable: Bool { d.bool(forKey: "cardResize") }
    static var handle: Bool { d.bool(forKey: "cardHandle") }
    static var menu: Bool { d.bool(forKey: "cardMenu") }
    static var shrink: Bool { d.bool(forKey: "cardShrink") }
    static var dense: Bool { d.string(forKey: "cardPacking") != "strict" }
    static var extras: Bool { d.bool(forKey: "cardExtras") }
    static var maxW: Int { (d.string(forKey: "cardMaxSpan") ?? "3x3").hasPrefix("2") ? 2 : 3 }
    static var maxH: Int { (d.string(forKey: "cardMaxSpan") ?? "3x3") == "3x3" ? 3 : 2 }
}

// MARK: - Sizes

/// A card's size in grid columns × rows.
struct CardSpan: Equatable {
    var w = 1
    var h = 1
    var label: String { "\(w)×\(h)" }
}

/// Saved card sizes, as "id:WxH" pairs under one key (Status and Host each have their own).
enum CardSpans {
    static func load(_ raw: String) -> [String: CardSpan] {
        var map: [String: CardSpan] = [:]
        for pair in raw.split(separator: ",") {
            let parts = pair.split(separator: ":")
            guard parts.count == 2 else { continue }
            let wh = parts[1].split(separator: "x").compactMap { Int($0) }
            guard wh.count == 2 else { continue }
            map[String(parts[0])] = CardSpan(w: max(1, wh[0]), h: max(1, wh[1]))
        }
        return map
    }

    static func save(_ map: [String: CardSpan]) -> String {
        map.filter { $0.value != CardSpan() }
            .sorted { $0.key < $1.key }
            .map { "\($0.key):\($0.value.w)x\($0.value.h)" }
            .joined(separator: ",")
    }

    /// The size to use: resizing off means every card is 1×1; sizes are capped by the
    /// largest size allowed.
    static func span(_ id: String, in raw: String) -> CardSpan {
        guard CardSettings.resizable else { return CardSpan() }
        let s = load(raw)[id] ?? CardSpan()
        return CardSpan(w: min(s.w, CardSettings.maxW), h: min(s.h, CardSettings.maxH))
    }

    static func set(_ id: String, _ span: CardSpan, in raw: inout String) {
        var map = load(raw)
        map[id] = span
        raw = save(map)
    }
}

struct SpanKey: LayoutValueKey {
    static let defaultValue = CardSpan()
}

extension View {
    func cardSpan(_ span: CardSpan) -> some View { layoutValue(key: SpanKey.self, value: span) }
}

// MARK: - Grid

/// A grid where cards can span several columns and rows. Tight packing fills gaps with
/// later cards; strict keeps your exact order even if that leaves gaps.
struct SpanGrid: Layout {
    var columns: Int
    var spacing: CGFloat = 12
    var rowHeight: CGFloat
    var dense: Bool

    private func places(_ spans: [CardSpan]) -> [(c: Int, r: Int, w: Int, h: Int)] {
        let cols = max(columns, 1)
        var taken: [[Bool]] = []
        func free(_ r: Int, _ c: Int, _ w: Int, _ h: Int) -> Bool {
            for rr in r..<(r + h) where rr < taken.count {
                for cc in c..<(c + w) where taken[rr][cc] { return false }
            }
            return true
        }
        func mark(_ r: Int, _ c: Int, _ w: Int, _ h: Int) {
            while taken.count < r + h { taken.append(Array(repeating: false, count: cols)) }
            for rr in r..<(r + h) { for cc in c..<(c + w) { taken[rr][cc] = true } }
        }
        var result: [(c: Int, r: Int, w: Int, h: Int)] = []
        var cursor = (r: 0, c: 0)
        for span in spans {
            let w = min(max(span.w, 1), cols), h = max(span.h, 1)
            var r = dense ? 0 : cursor.r, c = dense ? 0 : cursor.c
            while true {
                if c + w > cols { c = 0; r += 1; continue }
                if free(r, c, w, h) { break }
                c += 1
            }
            mark(r, c, w, h)
            result.append((c: c, r: r, w: w, h: h))
            if !dense { cursor = (r, c + w) }
        }
        return result
    }

    private func columnWidth(_ width: CGFloat) -> CGFloat {
        max(1, (width - spacing * CGFloat(max(columns, 1) - 1)) / CGFloat(max(columns, 1)))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let p = places(subviews.map { $0[SpanKey.self] })
        let rows = p.map { $0.r + $0.h }.max() ?? 0
        let height = rows > 0 ? CGFloat(rows) * rowHeight + CGFloat(rows - 1) * spacing : 0
        return CGSize(width: proposal.width ?? 600, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let p = places(subviews.map { $0[SpanKey.self] })
        let colW = columnWidth(bounds.width)
        for (i, sub) in subviews.enumerated() where i < p.count {
            let s = p[i]
            let size = CGSize(width: CGFloat(s.w) * colW + CGFloat(s.w - 1) * spacing,
                              height: CGFloat(s.h) * rowHeight + CGFloat(s.h - 1) * spacing)
            sub.place(at: CGPoint(x: bounds.minX + CGFloat(s.c) * (colW + spacing),
                                  y: bounds.minY + CGFloat(s.r) * (rowHeight + spacing)),
                      anchor: .topLeading, proposal: ProposedViewSize(size))
        }
    }
}

// MARK: - Resizing tools

/// Resizing tools: a corner handle, optional edge dragging, and the right-click size menu,
/// each switchable in Settings. Drags are measured against the window (not the card), so a
/// card growing under the pointer never confuses them. By default an outline previews the
/// new size and the card snaps to it on release; "Live" resizes as you drag instead.
struct CardSizing: ViewModifier {
    let span: CardSpan
    let colStep: CGFloat          // one column plus the gap
    let rowStep: CGFloat          // one row plus the gap
    var spacing: CGFloat = 12
    let set: (CardSpan) -> Void
    @Local private var start: CardSpan? = nil
    @Local private var preview: CardSpan? = nil
    @Local private var hovering = false

    private static let sizes: [CardSpan] = [
        CardSpan(w: 1, h: 1), CardSpan(w: 2, h: 1), CardSpan(w: 3, h: 1),
        CardSpan(w: 1, h: 2), CardSpan(w: 2, h: 2), CardSpan(w: 3, h: 2),
        CardSpan(w: 1, h: 3), CardSpan(w: 2, h: 3), CardSpan(w: 3, h: 3),
    ]

    private var live: Bool { UserDefaults.standard.string(forKey: "cardResizePreview") == "live" }
    private var on: Bool { CardSettings.resizable }

    /// Whole steps dragged; a step counts once you're 40% of the way there.
    private func steps(_ distance: CGFloat, _ step: CGFloat) -> Int {
        let x = distance / max(step, 1)
        return x >= 0 ? Int(x + 0.6) : -Int(-x + 0.6)
    }

    private func resize(width: Bool, height: Bool) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { g in
                if start == nil { start = span }
                let base = start ?? span
                let next = CardSpan(
                    w: min(max(width ? base.w + steps(g.translation.width, colStep) : base.w, 1), CardSettings.maxW),
                    h: min(max(height ? base.h + steps(g.translation.height, rowStep) : base.h, 1), CardSettings.maxH))
                if live {
                    if next != span { withAnimation(Motion.spring) { set(next) } }
                } else {
                    preview = next
                }
            }
            .onEnded { _ in
                if !live, let p = preview, p != span { withAnimation(Motion.spring) { set(p) } }
                start = nil
                preview = nil
            }
    }

    func body(content: Content) -> some View {
        content
            .onHover { hovering = $0 }
            // The preview outline, drawn above neighbouring cards.
            .overlay(alignment: .topLeading) {
                if let p = preview {
                    ZStack(alignment: .bottomTrailing) {
                        RoundedRectangle(cornerRadius: Custom.cornerRadius)
                            .fill(Color.crimson.opacity(0.08))
                        RoundedRectangle(cornerRadius: Custom.cornerRadius)
                            .strokeBorder(Color.crimson, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                        Text(p.label)
                            .font(.caption.weight(.bold)).monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Capsule().fill(Color.crimson))
                            .padding(8)
                    }
                    .frame(width: CGFloat(p.w) * colStep - spacing, height: CGFloat(p.h) * rowStep - spacing)
                    .allowsHitTesting(false)
                }
            }
            // Edges: right changes the width, bottom the height.
            .overlay(alignment: .trailing) {
                if on && UserDefaults.standard.bool(forKey: "cardEdges") {
                    Color.clear
                        .frame(width: 8)
                        .padding(.vertical, 28)
                        .contentShape(Rectangle())
                        .pointerStyle(.frameResize(position: .trailing))
                        .highPriorityGesture(resize(width: true, height: false))
                }
            }
            .overlay(alignment: .bottom) {
                if on && UserDefaults.standard.bool(forKey: "cardEdges") {
                    Color.clear
                        .frame(height: 8)
                        .padding(.horizontal, 28)
                        .contentShape(Rectangle())
                        .pointerStyle(.frameResize(position: .bottom))
                        .highPriorityGesture(resize(width: false, height: true))
                }
            }
            // The corner handle: faint on every card, brighter on hover.
            .overlay(alignment: .bottomTrailing) {
                if on && CardSettings.handle {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(hovering || start != nil ? Color.crimson : Color.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                        .opacity(hovering || start != nil ? 0.95 : 0.3)
                        .help("Drag to resize")
                        .pointerStyle(.frameResize(position: .bottomTrailing))
                        .highPriorityGesture(resize(width: true, height: true))
                }
            }
            // Live resizing: the card you're changing gets an accent outline and its size.
            .overlay(alignment: .topTrailing) {
                if live, start != nil {
                    ZStack(alignment: .topTrailing) {
                        RoundedRectangle(cornerRadius: Custom.cornerRadius)
                            .strokeBorder(Color.crimson, lineWidth: 2)
                        Text(span.label)
                            .font(.caption.weight(.bold)).monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Capsule().fill(Color.crimson))
                            .padding(8)
                    }
                    .allowsHitTesting(false)
                }
            }
            .zIndex(preview != nil || start != nil ? 1 : 0)
            .contextMenu {
                if on && CardSettings.menu {
                    Section("Card size") {
                        ForEach(CardSizing.sizes.filter { $0.w <= CardSettings.maxW && $0.h <= CardSettings.maxH },
                                id: \.label) { s in
                            Button((s == span ? "✓ " : "") + s.label) { withAnimation(Motion.spring) { set(s) } }
                        }
                    }
                }
            }
    }
}

extension View {
    func cardSizing(_ span: CardSpan, colStep: CGFloat, rowStep: CGFloat, spacing: CGFloat = 12,
                    set: @escaping (CardSpan) -> Void) -> some View {
        modifier(CardSizing(span: span, colStep: colStep, rowStep: rowStep, spacing: spacing, set: set))
    }
}

// MARK: - Extra details on bigger cards

struct CardExtraKey: EnvironmentKey {
    static var defaultValue: AnyView? { nil }
}

extension EnvironmentValues {
    /// Extra details a tall card shows below its graph.
    var cardExtra: AnyView? {
        get { self[CardExtraKey.self] }
        set { self[CardExtraKey.self] = newValue }
    }
}

/// A small two-column list for extra details.
struct ExtraRows: View {
    let rows: [(String, String)]
    var body: some View {
        VStack(spacing: 3) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack {
                    Text(row.0).lineLimit(1)
                    Spacer()
                    Text(row.1).monospacedDigit()
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Settings page section

struct CardsLayoutSettings: View {
    @AppStorage("scrollGutter") private var gutter = "auto"
    @AppStorage("cardHover") private var hover = "grow"
    @AppStorage("cardResize") private var resize = true
    @AppStorage("cardHandle") private var handle = true
    @AppStorage("cardMenu") private var menu = true
    @AppStorage("cardMaxSpan") private var maxSpan = "3x3"
    @AppStorage("cardShrink") private var shrink = true
    @AppStorage("cardPacking") private var packing = "tight"
    @AppStorage("cardExtras") private var extras = true
    @AppStorage("hostResizable") private var hostResizable = true
    @AppStorage("cardSizes") private var sizes = ""
    @AppStorage("hostCardSizes") private var hostSizes = ""
    @AppStorage("cardResizePreview") private var resizePreview = "outline"
    @AppStorage("cardEdges") private var edges = true
    @AppStorage("cardDescriptions") private var descriptions = true
    @AppStorage("cardBigNumber") private var bigNumber = "now"
    @AppStorage("cardFooter") private var footer = true
    @AppStorage("cardGrid") private var grid = true
    @AppStorage("graphsFrontOnly") private var frontOnly = false

    var body: some View {
        Group {
            Section {
                Picker("Scroll bar spacing", selection: $gutter) {
                    Text("Automatic").tag("auto")
                    Text("Extra").tag("extra")
                    Text("None").tag("none")
                }
                .pickerStyle(.segmented)
                Picker("Hover effect", selection: $hover) {
                    Text("Grow").tag("grow")
                    Text("Lift").tag("lift")
                    Text("None").tag("none")
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Cards & Layout")
            } footer: {
                Text("Spacing keeps the scroll bar beside the cards instead of over them. Grow enlarges a card slightly; Lift brightens its outline and adds a shadow without changing its size.")
            }
            Section {
                Toggle("Descriptions", isOn: $descriptions)
                Picker("Big number", selection: $bigNumber) {
                    Text("Now").tag("now")
                    Text("Average").tag("average")
                }
                .pickerStyle(.segmented)
                Toggle("Grid lines and scale on graphs", isOn: $grid)
                Toggle("Graphs slide only while Moxa is in front", isOn: $frontOnly)
                Toggle("Min, samples and max", isOn: $footer)
            } header: {
                Text("Card style")
            } footer: {
                Text("Cards across the app share the Host dashboard's look. Average uses the time the graph shows. The Host dashboard keeps its own settings on its page.")
            }
            Section {
                Toggle("Resizable cards", isOn: $resize)
                if resize {
                    Toggle("Corner handle (drag to resize)", isOn: $handle)
                    Toggle("Drag card edges to resize", isOn: $edges)
                    Picker("While resizing", selection: $resizePreview) {
                        Text("Live").tag("live")
                        Text("Preview outline").tag("outline")
                    }
                    .pickerStyle(.segmented)
                    Toggle("Right-click size menu", isOn: $menu)
                    Picker("Largest size", selection: $maxSpan) {
                        Text("2×2").tag("2x2")
                        Text("3×2").tag("3x2")
                        Text("3×3").tag("3x3")
                    }
                    .pickerStyle(.segmented)
                    Picker("Packing", selection: $packing) {
                        Text("Tight").tag("tight")
                        Text("Strict order").tag("strict")
                    }
                    .pickerStyle(.segmented)
                    Toggle("Shrink wide cards to fit narrow windows", isOn: $shrink)
                    Toggle("Bigger cards show extra details", isOn: $extras)
                    Toggle("Host dashboard cards are resizable too", isOn: $hostResizable)
                    HStack {
                        Spacer()
                        Button("Reset All Sizes") {
                            sizes = ""
                            hostSizes = ""
                        }
                    }
                }
            } header: {
                Text("Card sizes")
            } footer: {
                Text("Cards span whole columns and rows. Tight packing fills gaps with smaller cards; Strict order keeps your exact order. With shrinking on, wide cards narrow to fit and return to their size when there's room; off, the page scrolls sideways instead. Tall cards get bigger graphs, plus details like top apps, per-core readings, battery health or daily totals.")
            }
        }
    }
}


// MARK: - Host-style cards everywhere

/// What a card shows besides its main content: a description, an average for the big
/// number, a min / samples / max footer, a graph scale, and whether it's past a limit.
struct CardMeta {
    var detail = ""
    var label: String? = nil          // the big number's label when it isn't Now/Average
    var average: String? = nil
    var footer: [String]? = nil       // three parts: left, middle, right
    var scaleTop: String? = nil       // set for graph cards: grid lines and scale labels
    var warn = false
    var stat: String? = nil           // color key for the card (studio looks)
    var icon: String? = nil           // SF Symbol for the card (studio looks)
}

struct CardMetaKey: EnvironmentKey {
    static var defaultValue: CardMeta? { nil }
}

extension EnvironmentValues {
    var cardMeta: CardMeta? {
        get { self[CardMetaKey.self] }
        set { self[CardMetaKey.self] = newValue }
    }
}

/// App-wide card style (Settings ▸ Appearance ▸ Cards & Layout ▸ Card style).
enum CardLook {
    private static var d: UserDefaults { .standard }
    static var descriptions: Bool { d.bool(forKey: "cardDescriptions") }
    static var average: Bool { d.string(forKey: "cardBigNumber") == "average" }
    static var footer: Bool { d.bool(forKey: "cardFooter") }
    static var grid: Bool { d.bool(forKey: "cardGrid") }
    /// Status card row height: taller with descriptions and the footer, so nothing is cut off.
    static var statusRow: CGFloat { 186 + (descriptions ? 30 : 0) + (footer ? 18 : 0) }
}

/// The Host dashboard's card header: title and description on the left, a labelled big
/// number on the right.
struct CardHeader: View {
    let title: String
    var detail = ""
    var value: String? = nil
    var label: String? = nil
    var warn = false
    @AppStorage("cardDescriptions") private var descriptions = true

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            if descriptions && !detail.isEmpty {
                Text(detail).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            if let value {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Spacer()
                    if let label { Text(label).font(.caption).foregroundStyle(.secondary) }
                    Text(value).font(.system(size: 24, weight: .semibold)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .foregroundStyle(warn ? StreamRating.poor.color : Color.crimson)
                }
            }
        }
    }
}

/// Faint grid lines behind a graph, with its scale (top value and 0), like the Host cards.
struct GraphGrid: View {
    let top: String
    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { _ in
                    Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
                    Spacer(minLength: 0)
                }
                Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
            }
            VStack(alignment: .leading) {
                Text(top)
                Spacer(minLength: 0)
                Text("0")
            }
            .font(.system(size: 9)).foregroundStyle(.secondary).opacity(0.8)
        }
        .allowsHitTesting(false)
    }
}


/// False for cards scrolled out of view or while the page scrolls: their graphs skip animation.
struct CardLiveKey: EnvironmentKey {
    static var defaultValue: Bool { true }
}

extension EnvironmentValues {
    var cardLive: Bool {
        get { self[CardLiveKey.self] }
        set { self[CardLiveKey.self] = newValue }
    }
}


extension View {
    /// The Host cards' grid lines and scale, behind any graph (when grid lines are on).
    func hostGrid(_ top: String) -> some View {
        background { if CardLook.grid { GraphGrid(top: top) } }
    }
}
