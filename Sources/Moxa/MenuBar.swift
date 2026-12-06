import SwiftUI
import AppKit

struct MenuBarLabel: View {
    @EnvironmentObject private var status: StatusModel
    let showCPU: Bool   // "Show stats next to the icon"
    @AppStorage("mbItems") private var items = "cpu"
    @AppStorage("mbStyle") private var style = "text"
    @AppStorage("mbLabels") private var labels = "none"
    @AppStorage("mbColored") private var colored = false
    @AppStorage("mbIcon") private var icon = "grid"
    @AppStorage("mbBatteryIcon") private var batteryIcon = true
    @AppStorage("mbFixed") private var fixed = true
    @AppStorage("mbSmall") private var small = false
    @AppStorage("mbSeparate") private var separate = false
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let options = MenuBarRenderer.Options(
            items: showCPU && !separate ? items.split(separator: ",").map(String.init) : [],
            style: style, labels: labels, colored: colored, icon: icon,
            batteryIcon: batteryIcon, fixed: fixed, small: small,
            samples: Custom.samples(forSeconds: max(10, UserDefaults.standard.integer(forKey: "win.mbar"))))
        Image(nsImage: MenuBarRenderer.image(status, options))
            // The "Open Moxa" shortcut lands here, since the menu bar item is always running.
            .onReceive(NotificationCenter.default.publisher(for: .moxaOpenWindow)) { _ in
                NSApplication.shared.setActivationPolicy(.regular)
                openWindow(id: "main")
                NSApplication.shared.activate(ignoringOtherApps: true)
            }
    }
}

/// Draws the menu bar item: any stats, in any order, as text, graphs, bars or a stacked
/// two-line layout, with optional labels, icon and battery shapes.
enum MenuBarRenderer {
    struct Options {
        var items: [String]
        var style: String        // text, textGraph, graph, bars, stacked
        var labels: String       // none, short, full
        var colored: Bool
        var icon: String         // none, grid, gauge, bolt, app
        var batteryIcon: Bool
        var fixed: Bool
        var small: Bool
        var samples: Int
    }

    struct Stat {
        var short: String
        var full: String
        var value: String
        var widest: String
        var level: Double
        var series: [Double]?
        var color: NSColor
        var battery: Bool = false
        var charging: Bool = false
        /// Several series in one graph (All cores).
        var multi: [[Double]]? = nil
    }

    private static let height: CGFloat = 18

    private static func pct(_ v: Double?) -> String { v.map { "\(Int(($0 * 100).rounded()))%" } ?? "—" }

    private static func rate(_ v: Double) -> String {
        if v < 1_000 { return "\(Int(v))B" }
        if v < 1_000_000 { return "\(Int(v / 1_000))K" }
        if v < 1_000_000_000 { return String(format: "%.1fM", v / 1_000_000) }
        return String(format: "%.1fG", v / 1_000_000_000)
    }

    @MainActor static func stat(_ key: String, _ s: StatusModel, samples n: Int) -> Stat {
        switch key {
        case "gpu":
            return Stat(short: "G", full: "GPU", value: pct(s.gpu.last), widest: "100%", level: s.gpu.last ?? 0,
                        series: Custom.tail(s.gpu, n), color: Custom.statNS("gpu", level: s.gpu.last))
        case "mem":
            let used = Double(s.memUsed) / Double(max(s.memTotal, 1))
            return Stat(short: "M", full: "MEM", value: String(format: "%.1fG", Double(s.memUsed) / 1_073_741_824),
                        widest: "99.9G", level: used, series: Custom.tail(s.memHistory, n),
                        color: Custom.statNS("mem", level: used))
        case "bat":
            let b = s.battery
            return Stat(short: "B", full: "BAT", value: pct(b?.percent) + ((b?.pluggedIn ?? false) ? "🔋" : ""),
                        widest: "100%⚡︎", level: b?.percent ?? 0, series: nil,
                        color: BatteryColors.ns(level: b?.percent ?? 1, charging: b?.charging ?? false),
                        battery: true, charging: b?.charging ?? false)
        case "net", "disk":
            let isNet = key == "net"
            let series = Custom.tail(isNet ? s.netDown : s.diskRead, n)
            let peak = max(series.max() ?? 0, isNet ? 50_000 : 1_000_000)
            return Stat(short: isNet ? "↓" : "D", full: isNet ? "NET" : "DSK",
                        value: (isNet ? "↓" : "") + rate(series.last ?? 0), widest: isNet ? "↓999K" : "999K",
                        level: (series.last ?? 0) / peak, series: series.map { $0 / peak },
                        color: Custom.statNS(key, level: nil))
        case "fan":
            let f = FanModel.current
            let first = f?.fans.first
            let spinning = !(f?.fans.allSatisfy { $0.actual < 1 } ?? true)
            return Stat(short: "F", full: "FAN", value: first == nil ? "—" : (spinning ? "\(Int(first!.actual))" : "Off"),
                        widest: "9999", level: first.map { min($0.actual / max($0.max, 1), 1) } ?? 0,
                        series: f?.history, color: Custom.statNS("fan", level: nil))
        case "temp":
            let names = ["OK", "Fair", "Hot", "Crit"]
            let i = min(max(s.thermal.rawValue, 0), 3)
            return Stat(short: "T", full: "TMP", value: names[i], widest: "Fair", level: Double(i) / 3,
                        series: nil, color: Custom.levelNS(Double(i) / 3))
        case "ctl":
            let c = ControllerReader.primary
            return Stat(short: "P", full: "PAD", value: pct(c?.level) + ((c?.charging ?? false) ? "⚡︎" : ""),
                        widest: "100%⚡︎", level: c?.level ?? 0, series: nil,
                        color: BatteryColors.ns(level: c?.level ?? 1, charging: c?.charging ?? false),
                        battery: true, charging: c?.charging ?? false)
        case "ctemp", "gtemp":
            let isCPU = key == "ctemp"
            let t = isCPU ? s.cpuTemp : s.gpuTemp
            return Stat(short: isCPU ? "T" : "GT", full: isCPU ? "CPU" : "GPU", value: formatTemp(t),
                        widest: Custom.tempFahrenheit ? "212°F" : "100°C", level: (t ?? 0) / 100,
                        series: isCPU ? Custom.tail(s.tempHistory, n).map { $0 / 110 } : nil,
                        color: Custom.statNS("temp", level: (t ?? 0) / 100))
        case let k where k.hasPrefix("vp."):
            let key = String(k.dropFirst(3))
            let v = HostDash.shared.value(key)
            let info = HostDash.info(key)
            return Stat(short: info.short, full: info.short, value: v.text, widest: "99.9ms", level: v.level ?? 0,
                        series: v.series.isEmpty ? nil : Array(v.series.suffix(n)), color: v.color)
        case let k where NetworkMonitor.keys.contains(k):
            let v = NetworkMonitor.shared.value(k)
            let l = NetworkMonitor.label(k)
            return Stat(short: l.short, full: l.full, value: v.text, widest: l.widest, level: v.level ?? 0,
                        series: v.series.isEmpty ? nil : Array(v.series.suffix(n)), color: v.color)
        case "cores":
            let avg = s.cores.compactMap { $0.last }.reduce(0, +) / Double(max(s.cores.count, 1))
            return Stat(short: "C", full: "CORES", value: pct(avg), widest: "100%", level: avg, series: nil,
                        color: Custom.statNS("cpu", level: avg), multi: s.cores.map { Custom.tail($0, n) })
        case "data":
            return Stat(short: "↓", full: "DATA", value: todayDataText(), widest: "999.9 MB", level: 0,
                        series: nil, color: Custom.statNS("net", level: nil))
        case "power":
            let series = Custom.tail(s.powerHistory, n)
            let peak = max(series.max() ?? 0, 30)
            return Stat(short: "W", full: "PWR", value: formatWatts(s.systemWatts), widest: "99.9 W",
                        level: (s.systemWatts ?? 0) / peak, series: series.map { $0 / peak },
                        color: Custom.statNS("power", level: nil))
        case "acc":
            let low = s.btDevices.compactMap { $0.levels.map { $0.value }.min() }.min()
            return Stat(short: "A", full: "ACC", value: pct(low), widest: "100%", level: low ?? 0, series: nil,
                        color: BatteryColors.ns(level: low ?? 1, charging: false), battery: true)
        default:
            return Stat(short: "C", full: "CPU", value: pct(s.cpu.last), widest: "100%", level: s.cpu.last ?? 0,
                        series: Custom.tail(s.cpu, n), color: Custom.statNS("cpu", level: s.cpu.last))
        }
    }

    /// A piece of the item: its width and how to draw it at a given x.
    private typealias Piece = (width: CGFloat, draw: (CGFloat) -> Void)

    nonisolated(unsafe) private static var pictures: [String: (stamp: String, image: NSImage)] = [:]

    /// The menu bar picture. If the numbers, graphs, appearance and options are the same as
    /// last time, the last picture is handed back instead of being drawn again.
    @MainActor static func image(_ s: StatusModel, _ o: Options) -> NSImage {
        let which = String(describing: o)
        let numbers = o.items.map { key -> String in
            let st = stat(key, s, samples: 24)
            let line = (st.series ?? []).map { String(Int($0 * 40)) }.joined(separator: ",")
            let many = (st.multi ?? []).map { String(Int(($0.last ?? 0) * 40)) }.joined(separator: ",")
            return "\(key)=\(st.value)|\(Int(st.level * 100))|\(line)|\(many)|\(st.battery)\(st.charging)"
        }.joined(separator: ";")
        let d = UserDefaults.standard
        let stamp = numbers + "|" + NSApp.effectiveAppearance.name.rawValue + "|"
            + ["accentHex", "accentSource", "colorMode"].map { d.string(forKey: $0) ?? "" }.joined(separator: "|")
        if let kept = pictures[which], kept.stamp == stamp { return kept.image }
        let picture = drawPicture(s, o)
        if pictures.count > 24 { pictures.removeAll() }
        pictures[which] = (stamp, picture)
        return picture
    }

    @MainActor static func drawPicture(_ s: StatusModel, _ o: Options) -> NSImage {
        let template = !o.colored
        let ink: NSColor = template ? .black : .labelColor
        let soft: NSColor = template ? NSColor.black.withAlphaComponent(0.6) : .secondaryLabelColor
        let size: CGFloat = o.small ? 11 : 13
        let valueAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .medium), .foregroundColor: ink]
        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size - 2, weight: .semibold), .foregroundColor: soft]
        let topAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 7.5, weight: .semibold), .foregroundColor: soft]
        let bottomAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold), .foregroundColor: ink]
        let h = height

        func textWidth(_ str: String, _ attrs: [NSAttributedString.Key: Any]) -> CGFloat {
            ceil(withPlug(str, attrs).size().width)
        }
        func text(_ str: String, _ attrs: [NSAttributedString.Key: Any], width: CGFloat, trailing: Bool = true) -> Piece {
            (width, { x in
                let a = withPlug(str, attrs)
                let w = a.size().width
                a.draw(at: NSPoint(x: trailing ? x + width - w : x, y: (h - a.size().height) / 2))
            })
        }
        func graph(_ st: Stat, width: CGFloat) -> Piece {
            (width, { x in
                let r = NSRect(x: x, y: 3, width: width, height: h - 6)
                (template ? NSColor.black.withAlphaComponent(0.18) : NSColor.labelColor.withAlphaComponent(0.12)).setFill()
                NSBezierPath(roundedRect: r, xRadius: 2, yRadius: 2).fill()
                let color = template ? NSColor.black : st.color
                if let multi = st.multi, !multi.isEmpty {
                    drawMultiLines(multi, in: r, slots: o.samples, flipped: true, template: template)
                    return
                }
                guard let values = st.series, values.count > 1 else {
                    // No history for this stat: a level meter instead.
                    var fill = r
                    fill.size.width = max(1, r.width * CGFloat(min(max(st.level, 0), 1)))
                    color.setFill()
                    NSBezierPath(roundedRect: fill, xRadius: 2, yRadius: 2).fill()
                    return
                }
                let slots = max(o.samples, values.count)
                let step = r.width / CGFloat(max(slots - 1, 1))
                let offset = slots - values.count
                let line = NSBezierPath()
                let pts = values.enumerated().map { i, v in
                    NSPoint(x: r.minX + CGFloat(i + offset) * step,
                            y: r.maxY - r.height * CGFloat(min(max(v, 0), 1)))
                }
                line.append(graphPath(pts, minY: r.minY, maxY: r.maxY))
                if let area = line.copy() as? NSBezierPath {
                    area.line(to: NSPoint(x: r.maxX, y: r.maxY))
                    area.line(to: NSPoint(x: r.minX + CGFloat(offset) * step, y: r.maxY))
                    area.close()
                    color.withAlphaComponent(0.28).setFill()
                    area.fill()
                }
                color.setStroke()
                line.lineWidth = 1.2
                line.stroke()
            })
        }
        func vbar(_ st: Stat) -> Piece {
            (5, { x in
                let r = NSRect(x: x, y: 2, width: 5, height: h - 4)
                (template ? NSColor.black.withAlphaComponent(0.2) : NSColor.labelColor.withAlphaComponent(0.15)).setFill()
                NSBezierPath(roundedRect: r, xRadius: 1.5, yRadius: 1.5).fill()
                let fh = max(1, r.height * CGFloat(min(max(st.level, 0), 1)))
                (template ? NSColor.black : st.color).setFill()
                NSBezierPath(roundedRect: NSRect(x: r.minX, y: r.maxY - fh, width: 5, height: fh),
                             xRadius: 1.5, yRadius: 1.5).fill()
            })
        }
        func batteryShape(_ st: Stat) -> Piece {
            (22, { x in
                let body = NSRect(x: x, y: (h - 10) / 2, width: 19, height: 10)
                let outline = NSBezierPath(roundedRect: body.insetBy(dx: 0.5, dy: 0.5), xRadius: 2.5, yRadius: 2.5)
                (template ? NSColor.black.withAlphaComponent(0.55) : NSColor.labelColor.withAlphaComponent(0.5)).setStroke()
                outline.lineWidth = 1
                outline.stroke()
                (template ? NSColor.black.withAlphaComponent(0.55) : NSColor.labelColor.withAlphaComponent(0.5)).setFill()
                NSBezierPath(roundedRect: NSRect(x: body.maxX + 0.8, y: h / 2 - 2, width: 1.6, height: 4),
                             xRadius: 0.6, yRadius: 0.6).fill()
                var fill = body.insetBy(dx: 2, dy: 2)
                fill.size.width = max(1, fill.width * CGFloat(min(max(st.level, 0), 1)))
                (template ? NSColor.black : st.color).setFill()
                NSBezierPath(roundedRect: fill, xRadius: 1.2, yRadius: 1.2).fill()
            })
        }
        func iconPiece() -> Piece? {
            let symbol: String?
            switch o.icon {
            case "none": return nil
            case "gauge": symbol = "gauge.with.dots.needle.67percent"
            case "bolt": symbol = "bolt.fill"
            case "app": symbol = nil
            default: symbol = "square.grid.3x2.fill"
            }
            return (16, { x in
                let r = NSRect(x: x, y: 1, width: 16, height: 16)
                if let symbol {
                    let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
                        .applying(.init(paletteColors: [ink]))
                    let img = NSImage(systemSymbolName: symbol, accessibilityDescription: "Moxa")?
                        .withSymbolConfiguration(config)
                    img?.draw(in: r.insetBy(dx: 0.5, dy: 0.5))
                } else {
                    NSApplication.shared.applicationIconImage.draw(in: r)
                }
            })
        }

        // Build the item piece by piece.
        var groups: [[Piece]] = []
        if let icon = iconPiece() { groups.append([icon]) }
        for key in o.items where !key.hasPrefix("vp.") || HostDash.shared.available(String(key.dropFirst(3))) {
            let st = stat(key, s, samples: o.samples)
            var pieces: [Piece] = []
            let label = o.labels == "full" ? st.full : o.labels == "short" ? st.short : nil
            let valueWidth = textWidth(o.fixed ? st.widest : st.value, valueAttrs)

            if o.style == "stacked" {
                let top = label ?? st.full
                let width = max(textWidth(top, topAttrs),
                                textWidth(o.fixed ? st.widest : st.value, bottomAttrs))
                pieces.append((width, { x in
                    let t = NSAttributedString(string: top, attributes: topAttrs)
                    let b = withPlug(st.value, bottomAttrs)
                    t.draw(at: NSPoint(x: x + (width - t.size().width) / 2, y: -1))
                    b.draw(at: NSPoint(x: x + (width - b.size().width) / 2, y: h - b.size().height + 1))
                }))
            } else {
                if let label { pieces.append(text(label, labelAttrs, width: textWidth(label, labelAttrs), trailing: false)) }
                if st.battery && o.batteryIcon { pieces.append(batteryShape(st)) }
                switch o.style {
                case "graph":
                    if !(st.battery && o.batteryIcon) { pieces.append(graph(st, width: 28)) }
                case "textGraph":
                    pieces.append(text(st.value, valueAttrs, width: valueWidth))
                    if !(st.battery && o.batteryIcon) { pieces.append(graph(st, width: 26)) }
                case "bars":
                    if !(st.battery && o.batteryIcon) { pieces.append(vbar(st)) }
                    pieces.append(text(st.value, valueAttrs, width: valueWidth))
                default:
                    pieces.append(text(st.value, valueAttrs, width: valueWidth))
                }
            }
            groups.append(pieces)
        }
        // Nothing ticked and no icon chosen: still show the grid icon so Moxa can be found.
        if groups.isEmpty {
            let fallback: Piece = (16, { x in
                NSImage(systemSymbolName: "square.grid.3x2.fill", accessibilityDescription: "Moxa")?
                    .draw(in: NSRect(x: x, y: 1, width: 16, height: 16))
            })
            groups.append([fallback])
        }

        let inner: CGFloat = 3, between: CGFloat = 8
        var total: CGFloat = 0
        for (gi, g) in groups.enumerated() {
            if gi > 0 { total += between }
            for (pi, p) in g.enumerated() { total += p.width + (pi > 0 ? inner : 0) }
        }
        let image = NSImage(size: NSSize(width: max(total, 1), height: h), flipped: true) { _ in
            var x: CGFloat = 0
            for (gi, g) in groups.enumerated() {
                if gi > 0 { x += between }
                for (pi, p) in g.enumerated() {
                    if pi > 0 { x += inner }
                    p.draw(x)
                    x += p.width
                }
            }
            return true
        }
        image.isTemplate = template
        return image
    }
}

struct MenuBarPanel: View {
    @EnvironmentObject private var status: StatusModel
    @Environment(\.openWindow) private var openWindow
    /// Which rows appear, in order (Settings ▸ Customize ▸ Menu bar panel).
    @AppStorage("menuRows") private var menuRows = "cpu,gpu,mem,bat,bt,thermal,net,disk,fans,cleanmode"

    var body: some View {
        let n = Custom.menuSamples
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable().frame(width: 22, height: 22)
                Text("Moxa").font(.headline)
                Spacer()
            }

            ForEach(menuRows.split(separator: ",").map(String.init), id: \.self) { key in
                rowView(key, samples: n)
            }

            Divider()

            HStack {
                Button("Open Moxa") {
                    PanelWindowStyler.closePanel()
                    NSApplication.shared.setActivationPolicy(.regular)
                    openWindow(id: "main")
                    NSApplication.shared.activate(ignoringOtherApps: true)
                }
                .buttonStyle(MoxaButtonStyle(prominent: true))
                Spacer()
                if #available(macOS 14, *) {
                    SettingsLink { Text("Settings…") }
                        .buttonStyle(MoxaButtonStyle())
                        .simultaneousGesture(TapGesture().onEnded { PanelWindowStyler.closePanel() })
                } else {
                    Button("Settings…") {
                        PanelWindowStyler.closePanel()
                        NSApplication.shared.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
                        NSApplication.shared.activate(ignoringOtherApps: true)
                    }
                    .buttonStyle(MoxaButtonStyle())
                }
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .buttonStyle(MoxaButtonStyle())
            }
        }
        .padding(14)
        .frame(width: 300)
        // Fill the whole panel window, including the area above the content, so no
        // grey system background shows around the edges.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(MoxaBackground().ignoresSafeArea())
        .background(PanelWindowStyler())
    }

    @ViewBuilder private func rowView(_ key: String, samples n: Int) -> some View {
        switch key {
        case "cpu":
            row("Processor", "\(Int((status.cpu.last ?? 0) * 100))%") {
                Sparkline(values: Custom.tail(status.cpu, n), color: Custom.statColor("cpu", level: status.cpu.last),
                          capacity: n).frame(height: 28)
            }
        case "gpu":
            if status.gpuAvailable {
                row("Graphics", "\(Int((status.gpu.last ?? 0) * 100))%") {
                    Sparkline(values: Custom.tail(status.gpu, n), color: Custom.statColor("gpu", level: status.gpu.last),
                              capacity: n).frame(height: 28)
                }
            }
        case "mem":
            row("Memory", "\(formatMemory(Int64(status.memUsed))) of \(formatMemory(Int64(status.memTotal)))") {
                ProgressView(value: Double(status.memUsed), total: Double(max(status.memTotal, 1)))
                    .tint(Custom.statColor("mem", level: Double(status.memUsed) / Double(max(status.memTotal, 1))))
            }
        case "bat":
            if let b = status.battery {
                row("Battery", "\(Int((b.percent * 100).rounded()))%  \(b.timeText ?? b.stateText)") {
                    ProgressView(value: b.percent)
                        .tint(BatteryColors.color(level: b.percent, charging: b.charging))
                }
            }
        case "bt":
            if !status.btDevices.isEmpty {
                row("Bluetooth", status.btDevices.prefix(2).map { d in
                    d.levels.map { "\(Int(($0.value * 100).rounded()))%" }.joined(separator: "/")
                }.joined(separator: ", ")) {
                    BluetoothDevices(devices: status.btDevices, compact: true)
                }
            }
        case "thermal":
            if status.thermal != .nominal {
                row("Thermal", status.thermal.title) { ThermalGauge(state: status.thermal) }
            }
        case "net":
            row("Network", "↓ \(formatRate(status.netDown.last ?? 0))  ↑ \(formatRate(status.netUp.last ?? 0))") {
                NetworkChart(down: Custom.tail(status.netDown, n), up: Custom.tail(status.netUp, n), capacity: n,
                             color: Custom.statColor("net", level: nil))
                    .frame(height: 28)
            }
        case "disk":
            row("Startup disk", "\(formatBytes(status.diskFree)) free") {
                ProgressView(value: Double(status.diskTotal - status.diskFree), total: Double(max(status.diskTotal, 1)))
                    .tint(Custom.statColor("disk", level: nil))
            }
        case "temps":
            if status.cpuTemp != nil {
                row("Temperatures", formatTemp(status.cpuTemp)
                    + (Custom.showPower && status.systemWatts != nil ? "  ·  " + formatWatts(status.systemWatts) : "")) {
                    Sparkline(values: Custom.tail(status.tempHistory, n).map { $0 / 110 },
                              color: Custom.statColor("temp", level: (status.cpuTemp ?? 0) / 100), capacity: n)
                        .frame(height: 28)
                }
            }
        case "stream":
            let m = NetworkMonitor.shared
            row("Stream Check", m.overall.title + (m.primary?.latest.map { String(format: " · %.0f ms", $0) } ?? "")) {
                Sparkline(values: (m.primary?.samples ?? []).suffix(n).map { min(($0 ?? 100) / 100, 1) },
                          color: m.overall.color, capacity: n, glideSeconds: 1)
                    .frame(height: 24)
            }
        case "wifi":
            let m = NetworkMonitor.shared
            row("Wi-Fi", m.wifi.map { "\($0.quality)% · \($0.band) · ch \($0.channel)" } ?? "Off") {
                Sparkline(values: m.rssiHistory.suffix(n).map { min(max(($0 + 100) / 60, 0), 1) },
                          color: Custom.statColor("net", level: nil), capacity: n, glideSeconds: 1)
                    .frame(height: 24)
            }
        case "host":
            let m = NetworkMonitor.shared
            row(NetSettings.hostName.isEmpty ? "Host" : NetSettings.hostName, formatTemp(m.host.gpuTemp)) {
                Text("CPU \(m.value("hcpu").text) · GPU \(m.value("hgpu").text) · Encoder \(m.value("henc").text)")
                    .font(.caption).foregroundStyle(.secondary)
            }
        case "cores":
            row("Cores", "\(status.cores.count) cores") {
                MultiCoreGraph(cores: status.cores, samples: n, showKey: false).frame(height: 28)
            }
        case "game":
            GameModeRow()
        case "cleanmode":
            CleaningModeRow()
        case "fans":
            FanControls()
        default:
            EmptyView()
        }
    }

    private func row<Content: View>(_ title: String, _ value: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).foregroundStyle(.secondary)
                Spacer()
                Text(value).monospacedDigit()
            }
            .font(.callout)
            content()
        }
    }
}


/// Game Mode switch for the menu bar panel.
struct GameModeRow: View {
    @ObservedObject private var game = GameMode.shared

    var body: some View {
        Button {
            game.toggle()
        } label: {
            Label(game.active ? "Game Mode is on" : "Turn on Game Mode", systemImage: "gamecontroller")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(MoxaButtonStyle(selected: game.active, stretch: true))
    }
}


/// Makes the menu bar panel's own window dark and hides macOS's frosted glass behind it,
/// so no lighter strip shows above or below Moxa's content.
struct PanelWindowStyler: NSViewRepresentable {
    /// The menu bar panel's window, so buttons can close it.
    @MainActor static weak var panel: NSWindow?

    /// Closes the menu bar panel (it opens again on the next click of the menu bar item).
    @MainActor static func closePanel() {
        panel?.orderOut(nil)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { style(view) }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async { style(view) }
    }

    private func style(_ view: NSView) {
        guard let window = view.window else { return }
        PanelWindowStyler.panel = window
        window.isOpaque = false
        // Liquid Glass keeps the panel's own system glass.
        if Look.glass {
            window.backgroundColor = .clear
            return
        }
        window.backgroundColor = NSColor(Color.moxaBackground)
        // Hide frosted-glass layers that aren't behind Moxa's own content.
        func hide(_ v: NSView) {
            for sub in v.subviews {
                if let glass = sub as? NSVisualEffectView, !view.isDescendant(of: glass) { glass.isHidden = true }
                hide(sub)
            }
        }
        if let root = window.contentView?.superview { hide(root) }
    }
}
