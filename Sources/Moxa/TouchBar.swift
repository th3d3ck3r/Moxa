import AppKit
import Darwin

// MARK: - Private Touch Bar functions
//
// Putting a button in the Control Strip (the system area at the right of the Touch Bar)
// isn't possible with public APIs. Utilities like Pock and MTMR use these private
// functions from macOS's DFRFoundation framework. They're looked up at runtime, so if a
// future macOS removes them, Moxa simply skips the Touch Bar button instead of crashing.

enum TouchBarPrivate {
    private typealias AddTray = @convention(c) (AnyClass, Selector, NSTouchBarItem) -> Void
    private typealias Present = @convention(c) (AnyClass, Selector, NSTouchBar, NSString) -> Void
    private typealias PresentPlaced = @convention(c) (AnyClass, Selector, NSTouchBar, Int64, NSString) -> Void
    private typealias Dismiss = @convention(c) (AnyClass, Selector, NSTouchBar) -> Void
    private typealias Presence = @convention(c) (NSString, ObjCBool) -> Void
    private typealias CloseBox = @convention(c) (ObjCBool) -> Void

    private static let dfr = dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation", RTLD_LAZY)

    private static func method(_ cls: AnyClass, _ name: String) -> (IMP, Selector)? {
        let sel = NSSelectorFromString(name)
        guard let m = class_getClassMethod(cls, sel) else { return nil }
        return (method_getImplementation(m), sel)
    }

    static func addSystemTrayItem(_ item: NSTouchBarItem) -> Bool {
        guard let (imp, sel) = method(NSTouchBarItem.self, "addSystemTrayItem:") else { return false }
        unsafeBitCast(imp, to: AddTray.self)(NSTouchBarItem.self, sel, item)
        return true
    }

    static func present(_ bar: NSTouchBar, trayIdentifier id: String) -> Bool {
        // Placement 1 uses the whole Touch Bar (the Control Strip comes back on close).
        if let (imp, sel) = method(NSTouchBar.self, "presentSystemModalTouchBar:placement:systemTrayItemIdentifier:") {
            unsafeBitCast(imp, to: PresentPlaced.self)(NSTouchBar.self, sel, bar, 1, id as NSString)
            return true
        }
        for name in ["presentSystemModalTouchBar:systemTrayItemIdentifier:",
                     "presentSystemModalFunctionBar:systemTrayItemIdentifier:"] {
            if let (imp, sel) = method(NSTouchBar.self, name) {
                unsafeBitCast(imp, to: Present.self)(NSTouchBar.self, sel, bar, id as NSString)
                return true
            }
        }
        return false
    }

    /// Closes a bar for good (the "dismiss" calls first; "minimize" only hides it and keeps
    /// it alive). Used when a bar is being thrown away and rebuilt.
    static func close(_ bar: NSTouchBar) {
        for name in ["dismissSystemModalTouchBar:", "dismissSystemModalFunctionBar:",
                     "minimizeSystemModalTouchBar:", "minimizeSystemModalFunctionBar:"] {
            if let (imp, sel) = method(NSTouchBar.self, name) {
                unsafeBitCast(imp, to: Dismiss.self)(NSTouchBar.self, sel, bar)
                return
            }
        }
    }

    /// Takes a button out of the Control Strip entirely (not just hidden).
    static func removeSystemTrayItem(_ item: NSTouchBarItem) {
        guard let (imp, sel) = method(NSTouchBarItem.self, "removeSystemTrayItem:") else { return }
        unsafeBitCast(imp, to: AddTray.self)(NSTouchBarItem.self, sel, item)
    }

    static func dismiss(_ bar: NSTouchBar) {
        for name in ["minimizeSystemModalTouchBar:", "minimizeSystemModalFunctionBar:",
                     "dismissSystemModalTouchBar:", "dismissSystemModalFunctionBar:"] {
            if let (imp, sel) = method(NSTouchBar.self, name) {
                unsafeBitCast(imp, to: Dismiss.self)(NSTouchBar.self, sel, bar)
                return
            }
        }
    }

    static func setControlStripPresence(_ id: String, _ on: Bool) {
        guard let dfr, let sym = dlsym(dfr, "DFRElementSetControlStripPresenceForIdentifier") else { return }
        unsafeBitCast(sym, to: Presence.self)(id as NSString, ObjCBool(on))
    }

    static func showCloseBox(_ on: Bool) {
        guard let dfr, let sym = dlsym(dfr, "DFRSystemModalShowsCloseBoxWhenFrontMost") else { return }
        unsafeBitCast(sym, to: CloseBox.self)(ObjCBool(on))
    }
}

// MARK: - Small Touch Bar views

private enum TB {
    /// Accent colors, from Settings ▸ Customize (crimson unless changed).
    static var crimson: NSColor { Custom.accentNS.blended(withFraction: 0.12, of: .white) ?? Custom.accentNS }
    static let grey = NSColor(white: 0.6, alpha: 1)
    /// Fill for Touch Bar cards, panels and tabs: dark card color with the Touch Bar card
    /// transparency from Customize, so backgrounds show through as much as you like.
    static var cardFill: NSColor {
        if TBTheme.active { return TBTheme.card }
        return NSColor(srgbRed: 44 / 255, green: 27 / 255, blue: 31 / 255, alpha: 1 - Custom.tbCardTransparency)
    }
    static var outline: NSColor {
        TBTheme.active ? TBTheme.outline : (Custom.accentNS.blended(withFraction: 0.12, of: .black) ?? Custom.accentNS)
    }
    /// Selected tab: deep crimson, not pink (or the studio look's selected color).
    static var fill: NSColor {
        TBTheme.active ? TBTheme.selected : (Custom.accentNS.blended(withFraction: 0.22, of: .black) ?? Custom.accentNS)
    }
    /// Text and icons on the bar: white, or dark on Lavender's light version.
    static var ink: NSColor { TBTheme.active ? TBTheme.ink : .white }
    /// Unselected tabs: dark red instead of grey.
    static var idle: NSColor { Custom.accentNS.blended(withFraction: 0.72, of: .black) ?? Custom.accentNS }

    /// Card look for buttons: same subtle corners and crimson outline as the stat cards.
    /// Selected buttons are filled crimson.
    @MainActor static func styleCard(_ v: NSView, selected: Bool) {
        v.layer?.cornerRadius = Custom.tbCorner
        v.layer?.borderWidth = 1
        v.layer?.borderColor = outline.cgColor
        v.layer?.backgroundColor = (selected ? fill : TB.cardFill).cgColor
    }

    /// Button styled like the stat cards, 26 pt tall, sized to its text.
    @MainActor static func pill(_ title: String, target: AnyObject, action: Selector) -> NSButton {
        let b = NSButton(title: title, target: target, action: action)
        b.isBordered = false
        b.attributedTitle = buttonTitle(title)
        b.wantsLayer = true
        styleCard(b, selected: false)
        b.translatesAutoresizingMaskIntoConstraints = false
        let textWidth = ceil(buttonTitle(title).size().width)
        b.widthAnchor.constraint(equalToConstant: max(38, textWidth + 20)).isActive = true
        b.heightAnchor.constraint(equalToConstant: 26).isActive = true
        return b
    }

    /// A button in the tab list, in the studio look's tab style.
    @MainActor static func styleTab(_ b: NSButton, selected: Bool) {
        b.layer?.sublayers?.filter { $0.name == "underline" }.forEach { $0.removeFromSuperlayer() }
        guard TBTheme.active else {
            styleCard(b, selected: selected)
            return
        }
        let text = b.title
        switch TBTheme.tabStyle {
        case "under":
            // Smoke: plain text, the current tab underlined.
            b.layer?.backgroundColor = NSColor.clear.cgColor
            b.layer?.borderWidth = 0
            b.attributedTitle = buttonTitle(text, color: selected ? TBTheme.ink : TBTheme.ink.withAlphaComponent(0.55))
            if selected {
                let width = b.constraints.first { $0.firstAttribute == .width }?.constant ?? 38
                let line = CALayer()
                line.name = "underline"
                line.backgroundColor = TBTheme.ink.cgColor
                line.cornerRadius = 1
                line.frame = NSRect(x: 8, y: b.isFlipped ? 23 : 1, width: max(10, width - 16), height: 2)
                b.layer?.addSublayer(line)
            }
        case "pill":
            // Lavender: purple tabs, the current one in a light pill.
            b.layer?.cornerRadius = 13
            b.layer?.borderWidth = 0
            b.layer?.backgroundColor = (selected ? TBTheme.pill : TBTheme.nav).cgColor
            b.attributedTitle = buttonTitle(text, color: selected ? TBTheme.pillText : .white)
        default:
            // Dusk Glass: glass buttons, the current one brighter.
            styleCard(b, selected: selected)
            b.attributedTitle = buttonTitle(text, color: selected ? TBTheme.onSelected : TBTheme.ink)
        }
    }

    /// The tab button's chevron.
    static func chevron(up: Bool) -> NSImage {
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        return NSImage(systemSymbolName: up ? "chevron.up" : "chevron.down", accessibilityDescription: "Tabs")?
            .withSymbolConfiguration(config) ?? NSImage()
    }

    /// Smaller title for the tab selector button.
    static func selectorTitle(_ text: String) -> NSAttributedString {
        let a = NSMutableAttributedString(attributedString: buttonTitle(text))
        a.addAttribute(.font, value: NSFont.systemFont(ofSize: 12, weight: .semibold),
                       range: NSRange(location: 0, length: a.length))
        return a
    }

    static func buttonTitle(_ text: String, color: NSColor? = nil) -> NSAttributedString {
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        return NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: color ?? ink, .paragraphStyle: para])
    }

    /// Up to three stats for the Control Strip button, e.g. "CPU 13%  MEM 4.4G  BAT 39%".
    @MainActor static func stripTitle(_ keys: [String], widest: Bool = false) -> NSAttributedString {
        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10, weight: .bold),
            .foregroundColor: NSColor(white: 1, alpha: 0.6)]
        let valueAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.white]
        let s = StatusModel.current
        let out = NSMutableAttributedString()
        for (i, key) in keys.prefix(3).enumerated() {
            let name: String, value: String
            switch key {
            case "gpu":
                name = "GPU"; value = pct(s?.gpu.last)
            case "mem":
                name = "MEM"; value = s.map { String(format: "%.1fG", Double($0.memUsed) / 1_073_741_824) } ?? "—"
            case "bat":
                name = "BAT"; value = s?.battery.map { pct($0.percent) + ($0.pluggedIn ? "🔋" : "") } ?? "—"
            case "net":
                name = "↓"; value = compactRate(s?.netDown.last ?? 0)
            case "fan":
                name = "FAN"
                if let f = FanModel.current, let first = f.fans.first {
                    value = f.fans.allSatisfy { $0.actual < 1 } ? "Off" : "\(Int(first.actual))"
                } else { value = "—" }
            case "acc":
                name = "ACC"
                value = accessoryLevels().map { $0.level }.min().map { pct($0) } ?? "—"
            case "ctl":
                name = "PAD"
                value = ControllerReader.primary.map { pct($0.level) + ($0.charging ? "⚡︎" : "") } ?? "—"
            default:
                name = "CPU"; value = pct(s?.cpu.last)
            }
            let shown: String
            if widest {
                switch key {
                case "mem": shown = "99.9G"
                case "bat": shown = "100%⚡︎"
                case "net": shown = "99.9M"
                case "fan": shown = "9999"
                case "ctl": shown = "100%⚡︎"
                case "acc": shown = "100%"
                default: shown = "100%"
                }
            } else {
                shown = value
            }
            if i > 0 { out.append(NSAttributedString(string: "   ", attributes: valueAttrs)) }
            out.append(NSAttributedString(string: name + " ", attributes: labelAttrs))
            out.append(withPlug(shown, valueAttrs))
        }
        return out
    }

    /// For 2–3 stats: stacked mini bar meters, each a letter, a bar filled to the level,
    /// and the value ("C ▬▬▭ 13%"), sized to the Control Strip's button slot.
    @MainActor static func stripStack(_ keys: [String], widest: Bool = false) -> NSImage {
        let rows = Array(keys.prefix(3))
        let three = rows.count >= 3
        let fontSize: CGFloat = three ? 7.5 : 9.5
        let barHeight: CGFloat = three ? 4 : 5
        let rowHeight: CGFloat = three ? 9 : 12
        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .bold),
            .foregroundColor: NSColor(white: 1, alpha: 0.7)]
        let valueAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .semibold),
            .foregroundColor: NSColor.white]
        let s = StatusModel.current

        // letter, fill 0...1, value text, bar colour, and a history for graph rows
        let meters: [(String, Double, String, NSColor, [Double]?)] = rows.map { key in
            switch key {
            case "gpu":
                let v = s?.gpu.last ?? 0
                return ("G", v, widest ? "100%" : pct(s?.gpu.last), .white, Array((s?.gpu ?? []).suffix(Custom.stripSamples)))
            case "mem":
                let used = Double(s?.memUsed ?? 0), total = Double(max(s?.memTotal ?? 1, 1))
                let text = s.map { String(format: "%.1fG", Double($0.memUsed) / 1_073_741_824) } ?? "—"
                return ("M", used / total, widest ? "99.9G" : text, .white, Array((s?.memHistory ?? []).suffix(Custom.stripSamples)))
            case "bat":
                let b = s?.battery
                let color: NSColor = (b?.charging ?? false) ? .systemGreen : (b?.percent ?? 1) < 0.2 ? .systemOrange : .white
                return ("B", b?.percent ?? 0,
                        widest ? "100%" : (b.map { pct($0.percent) + ($0.pluggedIn ? "🔋" : "") } ?? "—"), color, nil)
            case "net":
                let rate = s?.netDown.last ?? 0
                let history = Array((s?.netDown ?? []).suffix(Custom.stripSamples))
                let peak = max(history.max() ?? 0, 50_000)
                return ("↓", rate / peak, widest ? "99.9M" : compactRate(rate), .white, history.map { $0 / peak })
            case "fan":
                if let f = FanModel.current, let first = f.fans.first {
                    let fill = (first.actual - first.min) / max(first.max - first.min, 1)
                    let text = f.fans.allSatisfy { $0.actual < 1 } ? "Off" : "\(Int(first.actual))"
                    return ("F", fill, widest ? "9999" : text, .white, f.history)
                }
                return ("F", 0, "—", .white, nil)
            case "acc":
                let low = accessoryLevels().min { $0.level < $1.level }
                return ("A", low?.level ?? 0, widest ? "100%" : (low.map { pct($0.level) } ?? "—"),
                        low.map { BatteryColors.ns(level: $0.level, charging: $0.charging) } ?? .white, nil)
            case "ctl":
                let c = ControllerReader.primary
                return ("P", c?.level ?? 0, widest ? "100%" : (c.map { pct($0.level) } ?? "—"),
                        c.map { BatteryColors.ns(level: $0.level, charging: $0.charging) } ?? .white, nil)
            default:
                let v = s?.cpu.last ?? 0
                return ("C", v, widest ? "100%" : pct(s?.cpu.last), .white, Array((s?.cpu ?? []).suffix(Custom.stripSamples)))
            }
        }

        let letterWidth: CGFloat = 9
        let barWidth: CGFloat = three ? 30 : 34
        let valueWidth = ceil(NSAttributedString(string: "99.9G", attributes: valueAttrs).size().width)
        /// Values of 100 and up get slightly smaller text so they don't crowd the graph.
        func valueText(_ text: String) -> NSAttributedString {
            var attrs = valueAttrs
            if text.hasPrefix("100") {
                attrs[.font] = NSFont.monospacedDigitSystemFont(ofSize: fontSize - 1.5, weight: .semibold)
            }
            return withPlug(text, attrs)
        }
        let width = letterWidth + barWidth + 4 + valueWidth
        let height = rowHeight * CGFloat(meters.count)

        let image = NSImage(size: NSSize(width: width, height: height), flipped: true) { _ in
            // Graphs and bars run right up to the longest number actually showing.
            let shownValueWidth = meters.map { ceil(valueText($0.2).size().width) }.max() ?? valueWidth
            let graphWidth = max(barWidth, width - letterWidth - 3 - shownValueWidth)
            for (i, m) in meters.enumerated() {
                let top = CGFloat(i) * rowHeight
                let label = NSAttributedString(string: m.0, attributes: labelAttrs)
                label.draw(at: NSPoint(x: 0, y: top + (rowHeight - label.size().height) / 2))

                let area = NSRect(x: letterWidth, y: top + 1, width: graphWidth, height: rowHeight - 2)
                if m.0 == "B" || m.4 != nil {
                    if m.0 == "B" {
                        // Battery: a tiny Settings-style level chart of the last 6 hours.
                        drawBatteryBars(Custom.lastHours(s?.batteryBuckets ?? [], Custom.batStripHours), in: area, bars: 0,
                                        current: s?.battery.map { ($0.percent, $0.charging) })
                    } else if let history = m.4 {
                        drawSpark(history, in: area, color: stripColor(letter: m.0, level: m.1, fallback: m.3),
                                  slots: Custom.stripSamples)
                    }
                    let value = valueText(m.2)
                    value.draw(at: NSPoint(x: width - value.size().width, y: top + (rowHeight - value.size().height) / 2))
                    continue
                }
                let track = NSRect(x: letterWidth, y: top + (rowHeight - barHeight) / 2, width: graphWidth, height: barHeight)
                NSColor(white: 1, alpha: 0.22).setFill()
                NSBezierPath(roundedRect: track, xRadius: barHeight / 2, yRadius: barHeight / 2).fill()
                let level = CGFloat(min(max(m.1, 0), 1))
                if level > 0 {
                    var fill = track
                    fill.size.width = max(barHeight, track.width * level)
                    m.3.setFill()
                    NSBezierPath(roundedRect: fill, xRadius: barHeight / 2, yRadius: barHeight / 2).fill()
                }

                let value = valueText(m.2)
                value.draw(at: NSPoint(x: width - value.size().width, y: top + (rowHeight - value.size().height) / 2))
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    /// A small line graph with a soft fill underneath, drawn in a flipped image context.
    static func drawSpark(_ values: [Double], in rect: NSRect, color: NSColor,
                          slots minimumSlots: Int = 30, shift: CGFloat = 0) {
        NSColor(white: 1, alpha: 0.12).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 2, yRadius: 2).fill()
        guard values.count > 1 else { return }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: rect).addClip()
        defer { NSGraphicsContext.restoreGraphicsState() }
        if Custom.graphStyle == "bars" {
            drawBars(values, in: rect, slots: minimumSlots, color: color, flipped: true)
            return
        }
        let slots = max(values.count, minimumSlots)
        let step = rect.width / CGFloat(slots - 1)
        let offset = slots - values.count
        let points = values.enumerated().map { i, v in
            NSPoint(x: rect.minX + (CGFloat(i + offset) + shift) * step,
                    y: rect.maxY - 1 - (rect.height - 2) * CGFloat(min(max(v, 0), 1)))
        }
        let line = NSBezierPath()
        line.append(graphPath(points, minY: rect.minY, maxY: rect.maxY))
        if Custom.graphStyle != "line", let fill = line.copy() as? NSBezierPath, let last = points.last {
            fill.line(to: NSPoint(x: last.x, y: rect.maxY))
            fill.line(to: NSPoint(x: points[0].x, y: rect.maxY))
            fill.close()
            color.withAlphaComponent(0.3).setFill()
            fill.fill()
        }
        color.setStroke()
        line.lineWidth = 1.2
        line.lineJoinStyle = .round
        line.stroke()
    }


    /// Recent battery level as a row of bars, made to read clearly on the crimson button:
    /// every slot has a faint full-height track, bars are bright white (green while
    /// charging, orange when low), tops are rounded, and the last bar is always the live
    /// level so there's something to see even before much history exists.
    static func drawBatteryBars(_ buckets: [BatteryBucket], in rect: NSRect, bars: Int,
                                current: (level: Double, charging: Bool)? = nil) {
        var bars = bars > 0 ? bars : max(4, Int(rect.width / 3))
        if !buckets.isEmpty { bars = min(bars, buckets.count) }
        let slot = rect.width / CGFloat(bars)
        let barWidth = max(1.5, slot - 1)
        for i in 0..<bars {
            let x = rect.minX + CGFloat(i) * slot
            NSColor(white: 1, alpha: 0.16).setFill()
            topRounded(NSRect(x: x, y: rect.minY, width: barWidth, height: rect.height)).fill()

            var level: Double? = nil
            var charging = false
            if !buckets.isEmpty {
                let start = i * buckets.count / bars, end = (i + 1) * buckets.count / bars
                if start < end, let last = buckets[start..<end].last(where: { $0.level != nil }) {
                    level = last.level
                    charging = last.charging
                }
            }
            if i == bars - 1, let current { level = current.level; charging = current.charging }
            guard let value = level else { continue }

            let h = max(2, rect.height * CGFloat(min(max(value, 0), 1)))
            let bar = NSRect(x: x, y: rect.maxY - h, width: barWidth, height: h)
            let color = BatteryColors.ns(level: value, charging: charging)
            color.setFill()
            topRounded(bar).fill()
        }
    }

    /// A bar with rounded top corners and a flat bottom (drawn in a flipped context).
    static func topRounded(_ r: NSRect) -> NSBezierPath {
        let radius = max(0, min(r.width / 2, 1.8, r.height))
        let p = NSBezierPath()
        p.move(to: NSPoint(x: r.minX, y: r.maxY))
        p.line(to: NSPoint(x: r.minX, y: r.minY + radius))
        p.appendArc(from: NSPoint(x: r.minX, y: r.minY), to: NSPoint(x: r.minX + radius, y: r.minY), radius: radius)
        p.line(to: NSPoint(x: r.maxX - radius, y: r.minY))
        p.appendArc(from: NSPoint(x: r.maxX, y: r.minY), to: NSPoint(x: r.maxX, y: r.minY + radius), radius: radius)
        p.line(to: NSPoint(x: r.maxX, y: r.maxY))
        p.close()
        return p
    }

    /// One stat: the label and value on top, a little live graph of the last 30 seconds
    /// underneath. Battery shows its last-6-hours level chart instead.
    @MainActor static func stripSolo(_ key: String, widest: Bool = false) -> NSImage {
        if key == "acc" {
            let items = accessoryLevels()
            let size = NSSize(width: 92, height: 26)
            let image = NSImage(size: size, flipped: true) { _ in
                drawAccessoryBars(items, in: NSRect(origin: .zero, size: size))
                return true
            }
            image.isTemplate = false
            return image
        }
        let s = StatusModel.current
        let name: String, value: String, sample: String
        var history: [Double]? = nil
        var level: Double = 0
        var color = NSColor.white
        switch key {
        case "gpu":
            name = "GPU"; value = pct(s?.gpu.last); sample = "100%"
            history = Array((s?.gpu ?? []).suffix(Custom.stripSamples))
        case "mem":
            name = "MEM"; sample = "99.9G"
            value = s.map { String(format: "%.1fG", Double($0.memUsed) / 1_073_741_824) } ?? "—"
            history = Array((s?.memHistory ?? []).suffix(Custom.stripSamples))
        case "net":
            name = "↓"; sample = "99.9M"
            value = compactRate(s?.netDown.last ?? 0)
            let h = Array((s?.netDown ?? []).suffix(Custom.stripSamples))
            let peak = max(h.max() ?? 0, 50_000)
            history = h.map { $0 / peak }
        case "bat":
            name = "BAT"; sample = "100%"
            let b = s?.battery
            value = b.map { pct($0.percent) + ($0.pluggedIn ? "🔋" : "") } ?? "—"
            level = b?.percent ?? 0
            color = (b?.charging ?? false) ? .systemGreen : level < 0.2 ? .systemOrange : .white
        case "fan":
            name = "FAN"; sample = "9999"
            if let f = FanModel.current, let first = f.fans.first {
                value = f.fans.allSatisfy { $0.actual < 1 } ? "Off" : "\(Int(first.actual))"
                level = (first.actual - first.min) / max(first.max - first.min, 1)
                history = f.history
            } else { value = "—" }
        case "acc":
            name = "ACC"; sample = "100%"
            let low = accessoryLevels().min { $0.level < $1.level }
            value = low.map { pct($0.level) } ?? "—"
            level = low?.level ?? 0
            color = low.map { BatteryColors.ns(level: $0.level, charging: $0.charging) } ?? .white
        case "ctl":
            name = "PAD"; sample = "100%"
            let c = ControllerReader.primary
            value = c.map { pct($0.level) } ?? "—"
            level = c?.level ?? 0
            color = c.map { BatteryColors.ns(level: $0.level, charging: $0.charging) } ?? .white
        default:
            name = "CPU"; value = pct(s?.cpu.last); sample = "100%"
            history = Array((s?.cpu ?? []).suffix(Custom.stripSamples))
        }

        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9, weight: .bold),
            .foregroundColor: NSColor(white: 1, alpha: 0.7)]
        let valueAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .semibold),
            .foregroundColor: NSColor.white]
        let label = NSAttributedString(string: name, attributes: labelAttrs)
        var shownAttrs = valueAttrs
        if !widest && value.hasPrefix("100") {
            shownAttrs[.font] = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .semibold)
        }
        let shown = withPlug(widest ? sample : value, shownAttrs)
        let widestValue = NSAttributedString(string: sample, attributes: valueAttrs).size().width
        let width = max(54, ceil(label.size().width + 5 + widestValue))
        let height: CGFloat = 26

        let image = NSImage(size: NSSize(width: width, height: height), flipped: true) { _ in
            label.draw(at: NSPoint(x: 0, y: 0))
            shown.draw(at: NSPoint(x: width - shown.size().width, y: -0.5))
            let area = NSRect(x: 0, y: 14, width: width, height: 11)
            if key == "bat" {
                drawBatteryBars(Custom.lastHours(s?.batteryBuckets ?? [], Custom.batStripHours), in: area, bars: 0,
                                current: s?.battery.map { ($0.percent, $0.charging) })
            } else if let history {
                drawSpark(history, in: area,
                          color: Custom.colorMode == "accent" ? color
                              : Custom.statNS(key, level: ["cpu", "gpu", "mem"].contains(key) ? history.last : nil),
                          slots: Custom.stripSamples)
            } else {
                let track = NSRect(x: 0, y: area.midY - 2.5, width: width, height: 5)
                NSColor(white: 1, alpha: 0.22).setFill()
                NSBezierPath(roundedRect: track, xRadius: 2.5, yRadius: 2.5).fill()
                var fill = track
                fill.size.width = max(5, track.width * CGFloat(min(max(level, 0), 1)))
                color.setFill()
                NSBezierPath(roundedRect: fill, xRadius: 2.5, yRadius: 2.5).fill()
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    /// "Bars" graph style: readings grouped into slim bars about 3 points apart.
    static func drawBars(_ values: [Double], in rect: NSRect, slots minimumSlots: Int,
                         color: NSColor, flipped: Bool) {
        guard !values.isEmpty else { return }
        let slots = max(minimumSlots, values.count)
        let bins = max(1, Int(rect.width / 3))
        let binWidth = rect.width / CGFloat(bins)
        let offset = slots - values.count
        color.setFill()
        for b in 0..<bins {
            let start = max(0, b * slots / bins - offset)
            let end = min(values.count, (b + 1) * slots / bins - offset)
            guard start < end else { continue }
            let v = CGFloat(min(max(values[start..<end].max() ?? 0, 0), 1))
            let h = max(1, rect.height * v)
            let y = flipped ? rect.maxY - h : rect.minY
            NSBezierPath(roundedRect: NSRect(x: rect.minX + CGFloat(b) * binWidth + 0.5, y: y,
                                             width: max(1, binWidth - 1), height: h),
                         xRadius: 0.75, yRadius: 0.75).fill()
        }
    }

    /// Every Bluetooth accessory and game controller, using each device's lowest battery
    /// (for AirPods, the lowest of left, right and case).
    @MainActor static func accessoryLevels() -> [(name: String, level: Double, charging: Bool)] {
        let devices = StatusModel.current?.btDevices ?? []
        let bases = devices.map { shortName($0) }
        // Controllers are always numbered (Pad1, Pad2); other kinds only when there's more
        // than one of them (Pods1, Pods2).
        var totals: [String: Int] = [:]
        for base in bases { totals[base, default: 0] += 1 }
        var counts: [String: Int] = [:]
        return zip(devices, bases).compactMap { d, base in
            guard let low = d.levels.min(by: { $0.value < $1.value }) else { return nil }
            counts[base, default: 0] += 1
            let numbered = base == "Pad" || (totals[base] ?? 0) > 1
            let name = numbered ? "\(base)\(counts[base] ?? 1)" : base
            return (name, low.value, d.levels.contains { $0.label == "⚡︎" })
        }
    }

    /// Short Touch Bar label for an accessory, guessed from what kind of device it is.
    static func shortName(_ d: BTDevice) -> String {
        let base: String
        switch d.symbol {
        case "airpods", "airpodspro", "airpodsmax": base = "Pods"
        case "headphones": base = "Audio"
        case "magicmouse": base = "Mouse"
        case "keyboard": base = "Keys"
        case "hand.point.up.left": base = "Trk"
        case "gamecontroller": base = "Pad"
        default: base = String((d.name.split(separator: " ").first.map(String.init) ?? "Dev").prefix(5))
        }
        // Never shorten anything to "CP".
        return base.lowercased().contains("cp") ? "Dev" : base
    }

    /// ACC card width: one compact column per accessory, so it grows as devices connect.
    static func accCardWidth(_ count: Int) -> CGFloat { max(124, 57 + 60 * CGFloat(min(max(count, 1), 6))) }

    /// Accessory batteries side by side in the ACC card: each column has the name on top
    /// and a battery icon with its percentage underneath (flipped drawing context).
    static func drawAccessoryColumns(_ items: [(name: String, level: Double, charging: Bool)], in rect: NSRect) {
        guard !items.isEmpty else {
            TB.ink.withAlphaComponent(0.12).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 2, yRadius: 2).fill()
            return
        }
        let shown = Array(items.prefix(6))
        let gap: CGFloat = 6
        let colW = (rect.width - gap * CGFloat(shown.count - 1)) / CGFloat(shown.count)
        let truncate = NSMutableParagraphStyle()
        truncate.lineBreakMode = .byTruncatingTail
        let nameAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 7.5, weight: .semibold),
            .foregroundColor: TB.ink.withAlphaComponent(0.75), .paragraphStyle: truncate]
        let valueAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 8, weight: .semibold),
            .foregroundColor: TB.ink]
        for (i, item) in shown.enumerated() {
            let x = rect.minX + CGFloat(i) * (colW + gap)
            let name = NSAttributedString(string: item.name, attributes: nameAttrs)
            name.draw(in: NSRect(x: x, y: rect.minY - 1, width: colW, height: name.size().height))

            let bh: CGFloat = 8, bw: CGFloat = 17
            let body = NSRect(x: x, y: rect.maxY - bh - 1, width: bw, height: bh)
            let outline = NSBezierPath(roundedRect: body, xRadius: 2, yRadius: 2)
            TB.ink.withAlphaComponent(0.55).setStroke()
            outline.lineWidth = 0.8
            outline.stroke()
            TB.ink.withAlphaComponent(0.55).setFill()
            NSBezierPath(roundedRect: NSRect(x: body.maxX + 0.6, y: body.midY - 1.6, width: 1.4, height: 3.2),
                         xRadius: 0.5, yRadius: 0.5).fill()
            var fill = body.insetBy(dx: 1.3, dy: 1.3)
            fill.size.width = max(1, fill.width * CGFloat(min(max(item.level, 0), 1)))
            BatteryColors.ns(level: item.level, charging: item.charging).setFill()
            NSBezierPath(roundedRect: fill, xRadius: 1.2, yRadius: 1.2).fill()

            let pct = NSAttributedString(string: "\(Int((item.level * 100).rounded()))%", attributes: valueAttrs)
            pct.draw(at: NSPoint(x: body.maxX + 4, y: body.midY - pct.size().height / 2))
            if item.charging {
                drawPlugSymbol(in: NSRect(x: body.maxX + 6 + pct.size().width, y: body.midY - 4.5, width: 9, height: 9),
                               color: .white)
            }
        }
    }

    /// Accessory batteries stacked like the battery list in Control Center: one row per
    /// device with a small name label, a battery icon filled to its level, and the
    /// percentage. Shows up to three rows (flipped drawing context).
    static func drawAccessoryBars(_ items: [(name: String, level: Double, charging: Bool)], in rect: NSRect) {
        guard !items.isEmpty else {
            NSColor(white: 1, alpha: 0.12).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 2, yRadius: 2).fill()
            return
        }
        let rows = Array(items.prefix(3))
        let rowH = rect.height / CGFloat(rows.count)
        let size = max(5.5, min(7.5, rowH * 0.7))
        let truncate = NSMutableParagraphStyle()
        truncate.lineBreakMode = .byTruncatingTail
        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: .semibold),
            .foregroundColor: NSColor(white: 1, alpha: 0.72), .paragraphStyle: truncate]
        let valueAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold),
            .foregroundColor: NSColor.white]
        let pctWidth = ceil(NSAttributedString(string: "100%", attributes: valueAttrs).size().width)

        for (i, item) in rows.enumerated() {
            let midY = rect.minY + rowH * (CGFloat(i) + 0.5)
            // Battery icon: outline, small nub, and a fill colored by level.
            let bh = max(4, min(rowH * 0.62, 9))
            let bw = bh * 2.1
            let body = NSRect(x: rect.maxX - pctWidth - 4 - bw - 2, y: midY - bh / 2, width: bw, height: bh)
            let outline = NSBezierPath(roundedRect: body, xRadius: bh * 0.28, yRadius: bh * 0.28)
            NSColor(white: 1, alpha: 0.55).setStroke()
            outline.lineWidth = 0.8
            outline.stroke()
            NSColor(white: 1, alpha: 0.55).setFill()
            NSBezierPath(roundedRect: NSRect(x: body.maxX + 0.6, y: midY - bh * 0.2, width: 1.4, height: bh * 0.4),
                         xRadius: 0.5, yRadius: 0.5).fill()
            let inner = body.insetBy(dx: 1.3, dy: 1.3)
            var fill = inner
            fill.size.width = max(1, inner.width * CGFloat(min(max(item.level, 0), 1)))
            BatteryColors.ns(level: item.level, charging: item.charging).setFill()
            NSBezierPath(roundedRect: fill, xRadius: bh * 0.15, yRadius: bh * 0.15).fill()

            // Percentage on the right, name label on the left.
            let pct = NSAttributedString(string: "\(Int((item.level * 100).rounded()))%", attributes: valueAttrs)
            pct.draw(at: NSPoint(x: rect.maxX - pct.size().width, y: midY - pct.size().height / 2))
            let plugSpace: CGFloat = item.charging ? bh + 3 : 0
            if item.charging {
                drawPlugSymbol(in: NSRect(x: body.minX - bh - 2, y: midY - (bh + 1) / 2, width: bh + 1, height: bh + 1),
                               color: .white)
            }
            let label = NSAttributedString(string: item.name, attributes: labelAttrs)
            let labelHeight = label.size().height
            label.draw(in: NSRect(x: rect.minX, y: midY - labelHeight / 2,
                                  width: max(0, body.minX - rect.minX - 4 - plugSpace), height: labelHeight))
        }
    }

    /// Control Strip graph color: white in Accent mode (readable on the button), otherwise
    /// the stat or level color.
    static func stripColor(letter: String, level: Double, fallback: NSColor) -> NSColor {
        guard Custom.colorMode != "accent" else { return fallback }
        let key = ["C": "cpu", "G": "gpu", "M": "mem", "↓": "net", "F": "fan"][letter] ?? "cpu"
        return Custom.statNS(key, level: ["cpu", "gpu", "mem"].contains(key) ? level : nil)
    }

    /// Card label for a stat key.
    static func label(for key: String) -> String {
        if key.hasPrefix("vp.") { return HostDash.info(String(key.dropFirst(3))).short }
        if NetworkMonitor.keys.contains(key) { return NetworkMonitor.label(key).full }
        return ["cpu": "CPU", "gpu": "GPU", "mem": "MEM", "bat": "BAT", "net": "NET",
         "disk": "DISK", "fan": "FAN", "ctl": "PAD", "acc": "ACC", "ctemp": "TEMP", "power": "PWR", "data": "DATA", "cores": "CORES"][key] ?? key.uppercased()
    }


    static func compactRate(_ bytesPerSecond: Double) -> String {
        bytesPerSecond >= 1_000_000 ? String(format: "%.1fM", bytesPerSecond / 1_000_000)
            : "\(Int(bytesPerSecond / 1000))K"
    }

    static func pct(_ v: Double?) -> String { v.map { "\(Int(($0 * 100).rounded()))%" } ?? "—" }

    static func note(_ text: String = "") -> NSTextField {
        let f = NSTextField(labelWithString: text)
        f.font = .systemFont(ofSize: 12)
        f.textColor = TBTheme.active ? TB.ink.withAlphaComponent(0.7) : NSColor(white: 0.75, alpha: 1)
        f.lineBreakMode = .byTruncatingTail
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        f.setContentHuggingPriority(.required, for: .horizontal)
        return f
    }

    /// Takes whatever width is left after the labels, so every tab ends at the same edge.
    static func flexible<V: NSView>(_ v: V, height: CGFloat? = nil) -> V {
        v.translatesAutoresizingMaskIntoConstraints = false
        if let height { v.heightAnchor.constraint(equalToConstant: height).isActive = true }
        v.widthAnchor.constraint(greaterThanOrEqualToConstant: 40).isActive = true
        v.setContentHuggingPriority(.init(1), for: .horizontal)
        v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return v
    }

    static func width<V: NSView>(_ v: V, _ w: CGFloat) -> V {
        v.translatesAutoresizingMaskIntoConstraints = false
        v.widthAnchor.constraint(equalToConstant: w).isActive = true
        return v
    }

    static func sized<V: NSView>(_ v: V, _ w: CGFloat, _ h: CGFloat) -> V {
        v.translatesAutoresizingMaskIntoConstraints = false
        v.widthAnchor.constraint(equalToConstant: w).isActive = true
        v.heightAnchor.constraint(equalToConstant: h).isActive = true
        return v
    }
}

/// "CPU 17%" on a small rounded card: crimson label, white value, centred.
/// Two lines drawn by hand so they're exactly centred: the crimson label, and the value
/// underneath at the same size. With no value, the label sits alone in the middle.
private final class TBLabelStack: NSView {
    private var titleText = ""
    private var valueText = ""
    private var titleFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
    private let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .semibold)
    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        heightAnchor.constraint(equalToConstant: 26).isActive = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func set(title text: String, value: String) {
        guard text != titleText || value != valueText else { return }
        titleText = text
        valueText = value
        titleFont = .systemFont(ofSize: value.isEmpty ? 12 : 10, weight: .semibold)
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    private var title: NSAttributedString {
        // Touch Bar themes: the name can become an icon, or be left out (Inside each card).
        if TBTheme.active && !valueText.isEmpty {
            switch TBTheme.inside {
            case "value": return NSAttributedString(string: "")
            case "icon": return TBTheme.iconTitle(titleText, size: 10)
            default: break
            }
        }
        return NSAttributedString(string: titleText, attributes: [.font: titleFont,
                                                                  .foregroundColor: TBTheme.active ? TBTheme.ink : TB.crimson])
    }
    private var value: NSAttributedString {
        withPlug(valueText, [.font: TBTheme.active && TBTheme.inside == "value" ? bigValueFont : valueFont,
                             .foregroundColor: TBTheme.active ? TBTheme.numberColor(titleText) : NSColor.white])
    }
    /// The number on its own (Inside each card ▸ Number only) is a little bigger.
    private let bigValueFont = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)

    var contentWidth: CGFloat { ceil(max(title.size().width, valueText.isEmpty ? 0 : value.size().width)) }
    override var intrinsicContentSize: NSSize { NSSize(width: contentWidth, height: 26) }

    override func draw(_ dirtyRect: NSRect) {
        // Use each font's cap height so the visible letters, not the line boxes, are centred.
        let titleCap = titleFont.capHeight
        if valueText.isEmpty {
            let y = (bounds.height - titleCap) / 2 - (titleFont.ascender - titleCap)
            title.draw(at: NSPoint(x: (bounds.width - title.size().width) / 2, y: y))
            return
        }
        if title.length == 0 {
            // Number only: centred on its own.
            let font = bigValueFont
            let y = (bounds.height - font.capHeight) / 2 - (font.ascender - font.capHeight)
            value.draw(at: NSPoint(x: (bounds.width - value.size().width) / 2, y: y))
            return
        }
        let gap: CGFloat = 3.5
        let valueCap = valueFont.capHeight
        let top = (bounds.height - (titleCap + gap + valueCap)) / 2
        title.draw(at: NSPoint(x: (bounds.width - title.size().width) / 2,
                               y: top - (titleFont.ascender - titleCap)))
        value.draw(at: NSPoint(x: (bounds.width - value.size().width) / 2,
                               y: top + titleCap + gap - (valueFont.ascender - valueCap)))
    }
}

private final class TBChip: NSView {
    private let titleText: String
    private let text = TBLabelStack()

    init(_ title: String) {
        titleText = title
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = TB.cardFill.cgColor
        layer?.cornerRadius = Custom.tbCorner
        layer?.borderWidth = 1
        layer?.borderColor = TB.outline.cgColor
        addSubview(text)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            text.centerXAnchor.constraint(equalTo: centerXAnchor),
            text.centerYAnchor.constraint(equalTo: centerYAnchor),
            text.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 5),
            text.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -5),
            heightAnchor.constraint(equalToConstant: 26),
        ])
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        setContentHuggingPriority(.required, for: .horizontal)
        set("")
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var intrinsicContentSize: NSSize { NSSize(width: text.contentWidth + 10, height: 26) }

    func set(_ value: String) {
        text.set(title: titleText,
                 value: (Custom.tbShowValues || ["BAT", "FAN", "THERMAL", "PAD", "ACC"].contains(titleText)) ? value : "")
        invalidateIntrinsicContentSize()
    }
}

/// Drives the smooth glide for Touch Bar graphs: after each new reading, `remaining`
/// eases from 1 (one step to the right) to 0 over 0.9 s, redrawing the view each frame.
@MainActor final class TBGlide {
    private(set) var remaining: CGFloat = 0
    private var duration: TimeInterval = 0.9
    private var start: TimeInterval = 0
    private var linear = true
    private weak var view: NSView?

    /// One shared 30 fps timer drives every graph that's gliding, instead of one timer
    /// per graph. It stops when nothing is moving.
    private static var active: [ObjectIdentifier: TBGlide] = [:]
    private static var ticker: Timer?

    init(_ view: NSView) { self.view = view }

    func kick() {
        guard Custom.glide, Custom.animationsOn, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            remaining = 0
            view?.needsDisplay = true
            TBGlide.active[ObjectIdentifier(self)] = nil
            return
        }
        remaining = 1
        duration = Custom.glideDuration
        linear = Custom.glideContinuous
        start = ProcessInfo.processInfo.systemUptime
        TBGlide.active[ObjectIdentifier(self)] = self
        if TBGlide.ticker == nil {
            TBGlide.ticker = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { _ in
                MainActor.assumeIsolated { TBGlide.tick() }
            }
        }
    }

    private static func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        for (id, glide) in active where glide.view == nil || glide.advance(now) {
            active[id] = nil
        }
        if active.isEmpty {
            ticker?.invalidate()
            ticker = nil
        }
    }

    /// Moves the graph along; true once it has arrived.
    private func advance(_ now: TimeInterval) -> Bool {
        let p = min(1, (now - start) / duration)
        // Continuous: steady linear scroll. Otherwise a smooth ease in and out.
        remaining = 1 - CGFloat(linear ? p : p * p * (3 - 2 * p))
        view?.needsDisplay = true
        return p >= 1
    }
}

/// Background behind the Touch Bar stats: maroon, black, a solid color, or one of five
/// animated styles (built with Core Animation so they run smoothly on their own).
private final class TBBackdrop: NSView {
    private static let dot: CGImage? = {
        let img = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { r in
            NSColor.white.setFill()
            NSBezierPath(ovalIn: r).fill()
            return true
        }
        return img.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layout() {
        super.layout()
        layer?.cornerRadius = Custom.tbCorner
        for sub in layer?.sublayers ?? [] {
            sub.frame = bounds
            if let rep = sub as? CAReplicatorLayer, let line = rep.sublayers?.first {
                line.frame = NSRect(x: 0, y: 0, width: 1, height: bounds.height)
            }
            if let em = sub as? CAEmitterLayer {
                em.emitterPosition = CGPoint(x: bounds.midX, y: bounds.midY)
                em.emitterSize = bounds.size
            }
        }
    }

    private func loop(_ keyPath: String, from: Any, to: Any, duration: Double,
                      autoreverses: Bool = true, linear: Bool = false) -> CABasicAnimation {
        let a = CABasicAnimation(keyPath: keyPath)
        a.fromValue = from
        a.toValue = to
        a.duration = duration
        a.autoreverses = autoreverses
        a.repeatCount = .infinity
        a.timingFunction = CAMediaTimingFunction(name: linear ? .linear : .easeInEaseOut)
        return a
    }

    func apply() {
        guard let root = layer else { return }
        root.sublayers?.forEach { $0.removeFromSuperlayer() }
        root.backgroundColor = NSColor.clear.cgColor
        let accent = Custom.accentNS
        // In a Touch Bar theme the animated backgrounds sit on the theme's color, not maroon.
        let maroon = TBTheme.active ? TBTheme.baseColor.cgColor
            : NSColor(srgbRed: 29 / 255, green: 19 / 255, blue: 22 / 255, alpha: 1).cgColor
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || !Custom.animationsOn
        let k = CGFloat(Custom.bgStrength)

        // Touch Bar themes draw their own solid, gradient, frosted or look background.
        if TBTheme.active, TBTheme.paint(root) { return }

        switch TBTheme.active ? TBTheme.bgStyle : Custom.tbBackground {
        case "maroon":
            root.backgroundColor = maroon
        case "solid":
            root.backgroundColor = Custom.tbBgSolidNS.cgColor
        case "ember":
            root.backgroundColor = maroon
            let g = CAGradientLayer()
            g.type = .radial
            g.colors = [accent.withAlphaComponent(min(1, 1.1 * k)).cgColor, NSColor.clear.cgColor]
            g.startPoint = CGPoint(x: 0.2, y: 0.5)
            g.endPoint = CGPoint(x: 0.75, y: 1.6)
            if !still {
                g.add(loop("startPoint", from: NSValue(point: NSPoint(x: 0.15, y: 0.5)),
                           to: NSValue(point: NSPoint(x: 0.85, y: 0.5)), duration: 7), forKey: "drift")
                g.add(loop("endPoint", from: NSValue(point: NSPoint(x: 0.7, y: 1.6)),
                           to: NSValue(point: NSPoint(x: 1.4, y: 1.6)), duration: 7), forKey: "drift2")
            }
            root.addSublayer(g)
        case "aurora":
            root.backgroundColor = maroon
            let g = CAGradientLayer()
            g.startPoint = CGPoint(x: 0, y: 0.5)
            g.endPoint = CGPoint(x: 1, y: 0.5)
            g.colors = [NSColor.clear.cgColor, accent.withAlphaComponent(min(1, 1.1 * k)).cgColor, NSColor.clear.cgColor]
            g.locations = [0, 0.15, 0.3]
            if !still {
                g.add(loop("locations", from: [-0.3, -0.15, 0] as [NSNumber], to: [1, 1.15, 1.3] as [NSNumber],
                           duration: 4, autoreverses: false), forKey: "sweep")
            }
            root.addSublayer(g)
        case "pulse":
            // The whole bar gently breathes with the accent color.
            root.backgroundColor = maroon
            let glow = CALayer()
            glow.backgroundColor = accent.withAlphaComponent(min(1, 0.9 * k)).cgColor
            glow.opacity = 0.35
            if !still { glow.add(loop("opacity", from: 0.06, to: 0.6, duration: 2.2), forKey: "breathe") }
            root.addSublayer(glow)
        case "grid":
            root.backgroundColor = maroon
            let rep = CAReplicatorLayer()
            rep.instanceCount = 90
            rep.instanceTransform = CATransform3DMakeTranslation(14, 0, 0)
            let line = CALayer()
            line.backgroundColor = accent.withAlphaComponent(min(1, 0.75 * k)).cgColor
            rep.addSublayer(line)
            if !still {
                rep.add(loop("sublayerTransform.translation.x", from: 0, to: -14, duration: 1.4,
                             autoreverses: false, linear: true), forKey: "scroll")
            }
            root.addSublayer(rep)
        case "particles":
            // Fine glitter: lots of tiny specks twinkling in and out all over the bar.
            root.backgroundColor = maroon
            let em = CAEmitterLayer()
            em.emitterShape = .rectangle
            em.emitterMode = .surface
            em.renderMode = .additive
            let cell = CAEmitterCell()
            cell.contents = TBBackdrop.dot
            cell.birthRate = still ? 0 : 140
            cell.lifetime = 1.6
            cell.lifetimeRange = 0.8
            cell.velocity = 1.5
            cell.velocityRange = 1.5
            cell.emissionRange = .pi * 2
            cell.scale = 0.06
            cell.scaleRange = 0.04
            cell.alphaRange = 0.5
            cell.alphaSpeed = -0.6
            cell.color = accent.withAlphaComponent(min(1, 0.7 + 0.4 * k)).cgColor
            cell.greenRange = 0.2
            cell.blueRange = 0.2
            em.emitterCells = [cell]
            root.addSublayer(em)
        default:
            break   // "black": the plain Touch Bar background
        }
        needsLayout = true
    }
}

/// Mini graph used inside All-tab cards: a crimson line, or the 6-hour battery bars.
private final class TBMini: NSView {
    private lazy var glide = TBGlide(self)
    var slots = 120
    var batteryHours = 6
    var color: NSColor?
    var accessories: [(name: String, level: Double, charging: Bool)]? { didSet { needsDisplay = true } }
    var multi: [[Double]]? { didSet { needsDisplay = true } }
    var values: [Double] = [] { didSet { glide.kick() } }
    var battery: [BatteryBucket]? { didSet { needsDisplay = true } }
    var current: (level: Double, charging: Bool)?
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        if let battery {
            TB.drawBatteryBars(Custom.lastHours(battery, batteryHours), in: bounds, bars: 0, current: current)
        } else if let multi, !multi.isEmpty {
            drawMultiLines(multi, in: bounds, slots: slots, flipped: true)
        } else if let accessories {
            TB.drawAccessoryColumns(accessories, in: bounds)
        } else {
            TB.drawSpark(values, in: bounds, color: color ?? TB.crimson, slots: slots, shift: glide.remaining)
        }
    }
}

/// All-tab card: "CPU 13%" on the left, a mini graph filling the rest of the card.
private final class TBStatCard: NSView {
    private let titleText: String
    private let text = TBLabelStack()
    let mini = TBMini()
    private var miniTop: NSLayoutConstraint?
    private var miniBottom: NSLayoutConstraint?

    /// Gives the mini area nearly the whole card height (for the stacked battery list).
    func expandMini() {
        miniTop?.constant = 2
        miniBottom?.constant = -2
    }

    /// Studio looks: tint, corner glow or color band behind the text and graph.
    private var decor: [CALayer] = []

    override func layout() {
        super.layout()
        TBTheme.layout(decor, in: bounds, flipped: isFlipped)
    }

    init(_ title: String) {
        titleText = title
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = TB.cardFill.cgColor
        layer?.cornerRadius = Custom.tbCorner
        layer?.borderWidth = 1
        layer?.borderColor = TB.outline.cgColor
        decor = TBTheme.decorations(key: TBTheme.statKey(title))
        if !decor.isEmpty {
            layer?.masksToBounds = true
            for l in decor.reversed() { layer?.insertSublayer(l, at: 0) }
        }
        translatesAutoresizingMaskIntoConstraints = false
        mini.translatesAutoresizingMaskIntoConstraints = false
        addSubview(text)
        addSubview(mini)
        let top = mini.topAnchor.constraint(equalTo: topAnchor, constant: 5)
        let bottom = mini.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5)
        miniTop = top
        miniBottom = bottom
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 26),
            text.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
            text.centerYAnchor.constraint(equalTo: centerYAnchor),
            mini.leadingAnchor.constraint(equalTo: text.trailingAnchor, constant: 6),
            mini.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7),
            top,
            bottom,
            mini.widthAnchor.constraint(greaterThanOrEqualToConstant: 12),
        ])
        set("")
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func set(_ value: String) { text.set(title: titleText,
                 value: (Custom.tbShowValues || ["BAT", "FAN", "THERMAL", "PAD", "ACC"].contains(titleText)) ? value : "") }
}

/// A small chart on a dark panel with grid lines at 0, 25, 50, 75 and 100%.
private final class TBGraph: NSView {
    /// Readings across the full width: 600 = 10 minutes.
    var capacity = 600
    private lazy var glide = TBGlide(self)
    var series: [[Double]] = [] { didSet { glide.kick() } }
    var colors: [NSColor] = [TB.crimson, TB.grey]
    /// Fill under the first series (off when every series is a core).
    var fillFirst = true
    /// Label for the top grid line ("100" for percentages, a speed for network/disk).
    var topLabel = "100" { didSet { if topLabel != oldValue { needsDisplay = true } } }

    override func draw(_ dirtyRect: NSRect) {
        TB.cardFill.setFill()
        let panel = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: Custom.tbCorner, yRadius: Custom.tbCorner)
        panel.fill()
        TB.outline.setStroke()
        panel.lineWidth = 1
        panel.stroke()

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 7, weight: .medium),
            .foregroundColor: TB.ink.withAlphaComponent(0.5)]
        let top = topLabel as NSString, zero = "0" as NSString
        let labelWidth = max(top.size(withAttributes: attrs).width, 5) + 7
        let plot = NSRect(x: bounds.minX + labelWidth, y: bounds.minY + 3,
                          width: bounds.width - labelWidth - 5, height: bounds.height - 6)

        for f in [0.0, 0.25, 0.5, 0.75, 1.0] {
            let y = (plot.minY + plot.height * CGFloat(f)).rounded() + 0.5
            let line = NSBezierPath()
            line.move(to: NSPoint(x: plot.minX, y: y))
            line.line(to: NSPoint(x: plot.maxX, y: y))
            line.lineWidth = 0.5
            TB.ink.withAlphaComponent(f == 0.5 ? 0.16 : 0.09).setStroke()
            line.stroke()
        }
        top.draw(at: NSPoint(x: bounds.minX + 4, y: plot.maxY - 6), withAttributes: attrs)
        zero.draw(at: NSPoint(x: bounds.minX + 4, y: plot.minY - 2), withAttributes: attrs)

        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: plot).addClip()
        defer { NSGraphicsContext.restoreGraphicsState() }
        for (n, values) in series.enumerated() where values.count > 1 {
            if Custom.graphStyle == "bars" {
                TB.drawBars(values, in: plot, slots: capacity,
                            color: colors[n % colors.count].withAlphaComponent(n == 0 ? 1 : 0.6), flipped: false)
                continue
            }
            let slots = max(capacity, values.count)
            let step = plot.width / CGFloat(slots - 1), offset = slots - values.count
            let pts = values.enumerated().map { i, v in
                NSPoint(x: plot.minX + (CGFloat(i + offset) + glide.remaining) * step,
                        y: plot.minY + plot.height * CGFloat(min(max(v, 0), 1)))
            }
            let line = NSBezierPath()
            line.append(graphPath(pts, minY: plot.minY, maxY: plot.maxY))
            let color = colors[n % colors.count]
            if n == 0, fillFirst, Custom.graphStyle != "line", let fill = line.copy() as? NSBezierPath, let last = pts.last {
                fill.line(to: NSPoint(x: last.x, y: plot.minY))
                fill.line(to: NSPoint(x: pts[0].x, y: plot.minY))
                fill.close()
                color.withAlphaComponent(0.22).setFill()
                fill.fill()
            }
            color.setStroke()
            line.lineWidth = 1.5
            line.lineJoinStyle = .round
            line.stroke()
        }
    }
}

/// Last 24 hours of battery level as bars (one per 15 minutes), like the Battery page in Settings.
/// Battery tab: the last 24 hours as slim bars with rounded tops, on a panel with
/// 100 / 0 labels like the other graphs. The last bar is the live level.
private final class TBBatteryChart: NSView {
    var buckets: [BatteryBucket] = [] { didSet { needsDisplay = true } }
    var current: (level: Double, charging: Bool)? { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let panel = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: Custom.tbCorner, yRadius: Custom.tbCorner)
        TB.cardFill.setFill()
        panel.fill()
        TB.outline.setStroke()
        panel.lineWidth = 1
        panel.stroke()

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 7, weight: .medium),
            .foregroundColor: TB.ink.withAlphaComponent(0.5)]
        let labelWidth = ("100" as NSString).size(withAttributes: attrs).width + 7
        let plot = NSRect(x: bounds.minX + labelWidth, y: bounds.minY + 4,
                          width: bounds.width - labelWidth - 6, height: bounds.height - 8)
        ("100" as NSString).draw(at: NSPoint(x: bounds.minX + 4, y: plot.minY - 2), withAttributes: attrs)
        ("0" as NSString).draw(at: NSPoint(x: bounds.minX + 4, y: plot.maxY - 7), withAttributes: attrs)
        TB.drawBatteryBars(buckets, in: plot, bars: 0, current: current)
    }
}

private final class TBBar: NSView {
    var fraction: Double = 0 { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.height / 2
        TB.ink.withAlphaComponent(0.18).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: r, yRadius: r).fill()
        TB.crimson.setFill()
        let w = max(bounds.height, bounds.width * CGFloat(min(max(fraction, 0), 1)))
        NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: w, height: bounds.height), xRadius: r, yRadius: r).fill()
    }
}

// MARK: - Controller

/// Puts a live "CPU %" button in the Touch Bar's Control Strip. Tapping it opens a
/// full-width stats bar with tabs: All, CPU, GPU, Memory, Battery, Network, Disk, Fans.
@MainActor
final class TouchBarController: NSObject, NSTouchBarDelegate {
    static let shared = TouchBarController()

    enum Tab: Int, CaseIterable {
        case overview, cpu, gpu, memory, battery, network, disk, fans, custom, cores, actions, game, stream, wifi, host,
             visualizer
        var title: String {
            ["Main", "CPU", "GPU", "Mem", "Batt", "Net", "Disk", "Fans", "Custom", "Cores", "Actions", "Game",
             "Stream", "Wi-Fi", "Host", "Viz"][rawValue]
        }
        var key: String {
            ["all", "cpu", "gpu", "mem", "batt", "net", "disk", "fans", "custom", "cores", "actions", "game",
             "stream", "wifi", "host", "viz"][rawValue]
        }

        /// Tabs to show, in order (Settings ▸ Customize ▸ Touch Bar).
        static var visible: [Tab] {
            var tabs = Custom.list("tbTabs").compactMap { key in Tab.allCases.first { $0.key == key } }
            // The visualizer only exists while the hidden checkbox is ticked.
            tabs.removeAll { $0 == .visualizer }
            if VizSettings.enabled { tabs.append(.visualizer) }
            return tabs.isEmpty ? [.overview] : tabs
        }
    }

    private var stripID = NSTouchBarItem.Identifier("com.th3d3ck3r.moxa.strip")
    private var stripGeneration = 0
    private let mainID = NSTouchBarItem.Identifier("com.th3d3ck3r.moxa.main")

    private var stripItem: NSCustomTouchBarItem?
    private var stripButton: NSButton?
    private var bar: NSTouchBar?
    private let content = NSStackView()
    private let backdrop = TBBackdrop(frame: .zero)
    private var tab: Tab = .overview
    private var updater: (() -> Void)?
    private var fanSwitch: NSSegmentedControl?
    private var timer: Timer?
    private var contentWidth: NSLayoutConstraint?
    private var contentReady = false
    /// Constraints between cards, added once the cards are on screen.
    private var pendingLayout: [() -> Void] = []
    /// How many accessories the ACC card was sized for; a change rebuilds the tab.
    private var accShownCount = -1

    func setEnabled(_ on: Bool) {
        if on { install() } else { remove() }
    }

    private func install() {
        if stripItem == nil { makeStripItem() }
        TouchBarPrivate.setControlStripPresence(stripID.rawValue, true)
        if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.tick() }
            }
        }
    }

    private var stripKeys: [String] {
        let keys = (UserDefaults.standard.string(forKey: "stripStats") ?? "cpu").split(separator: ",").map(String.init)
        return keys.isEmpty ? ["cpu"] : keys
    }

    /// Makes the Control Strip button wide enough for the largest values its stats can
    /// show (like "100%" or "99.9M"), so it never needs resizing while in use.
    private func makeStripItem() {
        let button = NSButton(title: "", target: self, action: #selector(stripTapped))
        button.bezelColor = TB.stripBezel()
        stripButton = button
        // The Control Strip sizes the button once, from what it shows when it's added.
        // So fill it with the widest possible values first, then switch to live numbers.
        updateStripButton(widest: true)
        button.sizeToFit()
        let item = NSCustomTouchBarItem(identifier: stripID)
        item.view = button
        guard TouchBarPrivate.addSystemTrayItem(item) else { return } // no Touch Bar support
        stripItem = item
        stripButton = button
        updateStripButton()
    }

    /// One stat: Moxa icon plus the value. Two or three: stacked mini readout.
    private var stripOverride: NSImage?

    /// The Control Strip mini visualizer draws here while sound plays; nil returns to stats.
    func setStripOverride(_ image: NSImage?) {
        let wasOverriding = stripOverride != nil
        stripOverride = image
        if let image {
            stripButton?.image = image
            stripButton?.imagePosition = .imageOnly
        } else if wasOverriding {
            updateStripButton()
        }
    }

    /// True only while Moxa's bar is showing on the Touch Bar.
    private(set) var presented = false
    var isBarOpen: Bool { presented }

    /// Takes the current tab's views and its once-a-second update off the bar, so nothing
    /// (graphs, the visualizer, audio capture) keeps running while the bar isn't showing.
    private func unloadTab() {
        updater = nil
        pendingLayout = []
        content.setViews([], in: .leading)
    }
    var currentTabKey: String { tab.key }

    private func updateStripButton(widest: Bool = false) {
        guard let button = stripButton else { return }
        if let override = stripOverride, !widest {
            button.image = override
            return
        }
        button.title = ""
        button.image = TB.stripCustom(stripKeys, widest: widest)
        button.imagePosition = .imageOnly
    }

    /// What tapping the Control Strip button does (Settings ▸ Touch Bar ▸ Control Strip button look).
    @objc private func stripTapped() {
        switch UserDefaults.standard.string(forKey: "cs.tap") ?? "bar" {
        case "main": show(tabKey: "all")
        case "actions": show(tabKey: "actions")
        case "window": NotificationCenter.default.post(name: .moxaOpenWindow, object: nil)
        case "game": GameMode.shared.toggle()
        default: openBar()
        }
    }

    /// Rebuilds the stats bar and Control Strip button so Customize changes apply.
    func reloadBar() {
        let wasShowing = presented
        if let bar { TouchBarPrivate.close(bar) }
        bar = nil
        presented = false
        unloadTab()
        tabButtons = []
        selector = nil
        picking = false
        contentWidth?.constant = 320
        rebuildStrip()
        // A setting changed while the bar was up: bring it straight back with the change.
        if wasShowing { openBar() }
    }

    /// Called when you change the button's stats in Settings: swaps in a freshly sized
    /// button. Only happens then, never on its own, so the stats bar won't close on you.
    func rebuildStrip() {
        guard stripItem != nil else { return }
        if let bar { TouchBarPrivate.dismiss(bar) }
        TouchBarPrivate.setControlStripPresence(stripID.rawValue, false)
        if let old = stripItem { TouchBarPrivate.removeSystemTrayItem(old) }
        stripGeneration += 1
        stripID = NSTouchBarItem.Identifier("com.th3d3ck3r.moxa.strip.\(stripGeneration)")
        stripItem = nil
        stripButton = nil
        makeStripItem()
        TouchBarPrivate.setControlStripPresence(stripID.rawValue, true)
    }

    private func remove() {
        if let bar { TouchBarPrivate.close(bar) }
        bar = nil
        presented = false
        unloadTab()
        if let old = stripItem { TouchBarPrivate.removeSystemTrayItem(old) }
        stripItem = nil
        stripButton = nil
        TouchBarPrivate.setControlStripPresence(stripID.rawValue, false)
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        updateStripButton()
        updater?()
    }

    @objc private func openBar() {
        guard cleaningBar == nil else { return }    // Cleaning Mode keeps the Touch Bar black
        if bar == nil {
            let b = NSTouchBar()
            b.delegate = self
            b.defaultItemIdentifiers = [mainID]
            bar = b
            if !contentReady {
            contentReady = true
            content.orientation = .horizontal
            content.alignment = .centerY
            content.spacing = 8
            content.detachesHiddenViews = true
            // The Touch Bar silently drops any item that doesn't fit, which is what hid the
            // stats before. A fixed width that always fits next to the tabs prevents that;
            // labels inside shorten themselves instead of pushing the area off the bar.
            content.translatesAutoresizingMaskIntoConstraints = false
            contentWidth = content.widthAnchor.constraint(equalToConstant: 320)
            contentWidth?.isActive = true
            content.heightAnchor.constraint(equalToConstant: 30).isActive = true
            content.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            }
        }
        backdrop.apply()
        if !Tab.visible.contains(tab) && tab != .game && tab != .actions { tab = Tab.visible.first ?? .overview }
        select(tab)
        TouchBarPrivate.showCloseBox(false) // Moxa has its own × button
        if let bar { _ = TouchBarPrivate.present(bar, trayIdentifier: stripID.rawValue) }
        presented = true
        // Once the bar is on screen, stretch the stats to reach its right edge.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.fitToBar() }
    }

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        guard identifier == mainID else { return nil }
        // Everything lives in one container so the background can span the entire bar.
        let row = NSStackView(views: [makeCloseButton(), makeSelectorButton(), content])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false

        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        backdrop.removeFromSuperview()
        container.addSubview(backdrop)
        container.addSubview(row)
        NSLayoutConstraint.activate([
            backdrop.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            backdrop.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            backdrop.topAnchor.constraint(equalTo: container.topAnchor),
            backdrop.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 4),
            row.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -4),
            row.topAnchor.constraint(equalTo: container.topAnchor),
            row.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            container.heightAnchor.constraint(equalToConstant: 30),
        ])
        let item = NSCustomTouchBarItem(identifier: identifier)
        item.view = container
        return item
    }

    private func makeCloseButton() -> NSButton {
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        let back = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: "Close")?
            .withSymbolConfiguration(config) ?? NSImage()
        let button = NSButton(image: back, target: self, action: #selector(closeBar))
        button.isBordered = false
        button.contentTintColor = TB.ink
        button.wantsLayer = true
        TB.styleCard(button, selected: false)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: 26).isActive = true
        button.heightAnchor.constraint(equalToConstant: 26).isActive = true
        return button
    }

    private var selector: NSButton?
    private var picking = false

    /// One button showing the current tab ("CPU ▾"). Tap it to pick a tab, so the stats
    /// get almost the whole bar.
    /// A small chevron button: ⌄ opens the tab list, ⌃ closes it.
    private func makeSelectorButton() -> NSButton {
        let b = NSButton(image: TB.chevron(up: false), target: self, action: #selector(toggleTabPicker))
        b.isBordered = false
        b.contentTintColor = TBTheme.active ? TBTheme.onSelected : .white
        b.wantsLayer = true
        TB.styleCard(b, selected: true)
        b.translatesAutoresizingMaskIntoConstraints = false
        b.widthAnchor.constraint(equalToConstant: 26).isActive = true
        b.heightAnchor.constraint(equalToConstant: 26).isActive = true
        selector = b
        return b
    }

    /// Shows every tab in the stats area; picking one goes straight back to its stats.
    @objc private func toggleTabPicker() {
        if picking { select(tab); return }
        picking = true
        updater = nil
        selector?.image = TB.chevron(up: true)
        tabButtons = Tab.visible.map { t in
            let b = TB.pill(t.title, target: self, action: #selector(tabPressed(_:)))
            b.tag = t.rawValue
            return b
        }
        styleTabs()
        content.distribution = .fill
        content.setViews(tabButtons + [TB.flexible(NSView())], in: .leading)
    }


    private func fitToBar() {
        guard let window = content.window, let width = contentWidth else { return }
        let start = content.convert(NSPoint.zero, to: nil).x
        let available = window.frame.width - start - 10   // small margin so it never overflows
        if available > 300, abs(available - width.constant) > 2 {
            width.constant = available
        }
    }

    private var cleaningBar: NSTouchBar?

    /// Cleaning Mode: replaces the Touch Bar with plain black, so touches do nothing and
    /// smudges show up.
    func showCleaningBar(_ on: Bool) {
        if on {
            if presented { closeBar() }
            let id = NSTouchBarItem.Identifier("com.th3d3ck3r.moxa.cleaning")
            let item = NSCustomTouchBarItem(identifier: id)
            let blank = NSView()
            blank.wantsLayer = true
            blank.layer?.backgroundColor = NSColor.black.cgColor
            blank.translatesAutoresizingMaskIntoConstraints = false
            let wide = blank.widthAnchor.constraint(equalToConstant: 1100)
            wide.priority = .defaultHigh
            wide.isActive = true
            item.view = blank
            let b = NSTouchBar()
            b.templateItems = [item]
            b.defaultItemIdentifiers = [id]
            cleaningBar = b
            _ = TouchBarPrivate.present(b, trayIdentifier: stripID.rawValue)
        } else if let b = cleaningBar {
            TouchBarPrivate.dismiss(b)
            cleaningBar = nil
            TouchBarPrivate.setControlStripPresence(stripID.rawValue, true)
        }
    }

    @objc private func closeBar() {
        if let bar { TouchBarPrivate.dismiss(bar) }
        presented = false
        unloadTab()
        // Put the Moxa button back in the Control Strip.
        TouchBarPrivate.setControlStripPresence(stripID.rawValue, true)
    }

    private var tabButtons: [NSButton] = []
    private var fanButtons: [NSButton] = []


    private func styleTabs() {
        for b in tabButtons { TB.styleTab(b, selected: b.tag == tab.rawValue) }
    }

    @objc private func actionPressed(_ sender: NSButton) {
        guard let key = sender.identifier?.rawValue else { return }
        QuickActions.run(key)
        TB.styleCard(sender, selected: QuickActions.isOn(key))
    }

    /// Opens the stats bar, optionally on a given tab (used by Game Mode and shortcuts).
    func show(tabKey: String?) {
        let wanted = tabKey.flatMap { key in Tab.allCases.first { $0.key == key } }
        if presented, !picking, wanted == nil || wanted == tab { return }
        if let wanted { tab = wanted }
        openBar()
    }

    @objc private func tabPressed(_ sender: NSButton) {
        select(Tab(rawValue: sender.tag) ?? .overview)
    }

    @objc private func fanPressed(_ sender: NSButton) {
        let modes = FanMode.allCases
        guard sender.tag >= 0, sender.tag < modes.count else { return }
        FanModel.current?.apply(modes[sender.tag])
    }



    // MARK: Tab contents

    /// Cards share the width equally when they fit. When too many are ticked to stay
    /// readable, they become a row you swipe sideways, each card at a comfortable width.
    /// Re-lays out the current tab, e.g. when an accessory connects and the ACC card
    /// needs another column.
    private func rebuildSoon(_ count: Int) {
        accShownCount = count
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.picking, self.presented else { return }
            self.select(self.tab)
        }
    }

    private func fitOrScroll(_ cards: [(key: String, card: TBStatCard)]) -> [NSView] {
        let accCount = TB.accessoryLevels().count
        accShownCount = accCount
        let accWidth = TB.accCardWidth(accCount)
        let widths: [CGFloat] = cards.map { $0.key == "acc" ? accWidth : 124 }
        let needed = widths.reduce(0, +) + CGFloat(max(cards.count - 1, 0)) * content.spacing
        let available = max(contentWidth?.constant ?? 0, 860)
        let hasAcc = cards.contains { $0.key == "acc" }
        if needed <= available {
            guard hasAcc else { return cards.map { $0.card } }
            // The ACC card keeps the width its accessories need; the others share the rest.
            content.distribution = .fill
            for c in cards where c.key == "acc" { c.card.widthAnchor.constraint(equalToConstant: accWidth).isActive = true }
            let others = cards.filter { $0.key != "acc" }.map { $0.card }
            guard let first = others.first else { return cards.map { $0.card } + [TB.flexible(NSView())] }
            for o in others { o.setContentHuggingPriority(.defaultLow, for: .horizontal) }
            pendingLayout.append {
                for o in others.dropFirst() { o.widthAnchor.constraint(equalTo: first.widthAnchor).isActive = true }
            }
            return cards.map { $0.card }
        }
        content.distribution = .fill
        for (c, w) in zip(cards, widths) { c.card.widthAnchor.constraint(equalToConstant: w).isActive = true }
        let row = NSStackView(views: cards.map { $0.card })
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = content.spacing
        row.frame = NSRect(x: 0, y: 0, width: needed, height: 30)
        let scroll = NSScrollView()
        scroll.documentView = row
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false
        scroll.hasVerticalScroller = false
        scroll.horizontalScrollElasticity = .allowed
        scroll.verticalScrollElasticity = .none
        scroll.allowedTouchTypes = .direct
        return [TB.flexible(scroll, height: 30)]
    }

    /// Fills All / Custom tab cards with their value and mini graph.
    private func fillCards(_ cards: [(key: String, card: TBStatCard)], samples n: Int) {
        guard let s = StatusModel.current else { return }
        for (key, card) in cards {
            card.mini.slots = n
            let level: Double?
            switch key {
            case "cpu": level = s.cpu.last
            case "gpu": level = s.gpu.last
            case "mem": level = Double(s.memUsed) / Double(max(s.memTotal, 1))
            default: level = nil
            }
            card.mini.color = TBTheme.graph(TBTheme.statKey(key), Custom.statNS(key, level: level))
            switch key {
            case "gpu":
                card.set(TB.pct(s.gpu.last))
                card.mini.values = Custom.tail(s.gpu, n)
            case "mem":
                card.set(TB.pct(Double(s.memUsed) / Double(max(s.memTotal, 1))))
                card.mini.values = Custom.tail(s.memHistory, n)
            case "bat":
                card.set(s.battery.map { TB.pct($0.percent) + ($0.pluggedIn ? "🔋" : "") } ?? "—")
                card.mini.current = s.battery.map { ($0.percent, $0.charging) }
                card.mini.batteryHours = Custom.batAllHours
                card.mini.battery = s.batteryBuckets
            case "net", "disk":
                let isNet = key == "net"
                let series = Custom.tail(isNet ? s.netDown : s.diskRead, n)
                let peak = max(series.max() ?? 0, isNet ? 50_000 : 1_000_000)
                card.set((isNet ? "↓" : "R ") + TB.compactRate(series.last ?? 0))
                card.mini.values = series.map { $0 / peak }
            case "fan":
                if let f = FanModel.current, let first = f.fans.first {
                    card.set(f.fans.allSatisfy { $0.actual < 1 } ? "Off" : "\(Int(first.actual))")
                    card.mini.slots = 30   // fans are read every 2 seconds
                    card.mini.values = f.history
                } else {
                    card.set("—")
                }
            case "cores":
                let avg = s.cores.compactMap { $0.last }.reduce(0, +) / Double(max(s.cores.count, 1))
                card.set(TB.pct(avg))
                card.mini.multi = s.cores.map { Custom.tail($0, n) }
            case "data":
                card.set(todayDataText())
            case "ctemp":
                card.set(formatTemp(s.cpuTemp))
                card.mini.color = TBTheme.graph("fan", Custom.statNS("temp", level: (s.cpuTemp ?? 0) / 100))
                card.mini.values = Custom.tail(s.tempHistory, n).map { $0 / 110 }
            case "power":
                let series = Custom.tail(s.powerHistory, n)
                let peak = max(series.max() ?? 0, 30)
                card.set(formatWatts(s.systemWatts))
                card.mini.values = series.map { $0 / peak }
            case "acc":
                let items = TB.accessoryLevels()
                if items.count != accShownCount { rebuildSoon(items.count) }
                card.set(items.map { $0.level }.min().map { TB.pct($0) } ?? "None")
                card.expandMini()
                card.mini.accessories = items
            case let k where k.hasPrefix("vp."):
                // Vibepollo stats: hidden when your host doesn't report them.
                let v = HostDash.shared.value(String(k.dropFirst(3)))
                card.isHidden = !v.available
                card.set(v.text)
                card.mini.color = v.color
                card.mini.slots = n
                card.mini.values = Array(v.series.suffix(n))
            case let k where NetworkMonitor.keys.contains(k):
                // Network and host stats; cards take the streaming rating's color.
                let v = NetworkMonitor.shared.value(k)
                card.set(v.text)
                card.mini.color = v.color
                card.mini.slots = n
                card.mini.values = Array(v.series.suffix(n))
            case "ctl":
                let c = ControllerReader.primary
                card.set(c.map { TB.pct($0.level) + ($0.charging ? "⚡︎" : "") } ?? "None")
                card.mini.current = c.map { ($0.level, $0.charging) }
                card.mini.batteryHours = 1
                card.mini.battery = []   // just the live level as a bar
            default:
                card.set(TB.pct(s.cpu.last))
                card.mini.values = Custom.tail(s.cpu, n)
            }
        }
    }

    private func select(_ t: Tab) {
        tab = t
        picking = false
        selector?.image = TB.chevron(up: false)
        fanSwitch = nil
        // Each tab sets its own once-a-second update. Without clearing it here, a tab that
        // sets none (the visualizer) kept running the previous tab's, which could rebuild
        // the bar underneath it.
        updater = nil
        styleTabs()
        let views: [NSView]
        // "Main" shows equal columns; other tabs have fixed labels and a graph that
        // fills the rest, so everything lines up and ends at the same place.
        content.distribution = [.overview, .custom, .cores, .game, .stream, .host].contains(t) ? .fillEqually : .fill
        // Every tab but All: one value card of the same width, then a graph filling the
        // rest, so graphs are identical in size and as large as possible on every tab.
        let valueWidth: CGFloat = 76   // narrow label cards; graphs get everything else
        var afterLayout: (() -> Void)? = nil
        switch t {
        case .actions:
            // Quick Actions: one button each; switches light up while on.
            let buttons = QuickActions.enabled().map { a -> NSButton in
                let b = TB.pill(a.title, target: self, action: #selector(actionPressed(_:)))
                b.identifier = NSUserInterfaceItemIdentifier(a.key)
                TB.styleCard(b, selected: QuickActions.isOn(a.key))
                return b
            }
            views = buttons + [TB.flexible(NSView())]
            updater = {
                for b in buttons {
                    if let key = b.identifier?.rawValue { TB.styleCard(b, selected: QuickActions.isOn(key)) }
                }
            }
        case .game:
            let cards = Custom.list("tbGameCards").map { (key: $0, card: TBStatCard(TB.label(for: $0))) }
            views = fitOrScroll(cards)
            updater = { [weak self] in self?.fillCards(cards, samples: Custom.tbAllSamples) }
        case .visualizer:
            content.distribution = .fill
            views = [TB.flexible(TBVisualizerView(), height: 28)]
        case .stream, .host:
            // Stream: rating, ping, jitter, loss, Wi-Fi. Host: your gaming PC's CPU, GPU and encoder.
            let keys = Custom.list(t == .stream ? "tbStreamCards" : "tbHostCards")
            let cards = keys.map { (key: $0, card: TBStatCard(TB.label(for: $0))) }
            views = fitOrScroll(cards)
            updater = { [weak self] in self?.fillCards(cards, samples: Custom.tbTabSamples) }
        case .wifi:
            content.distribution = .fill
            let chip = TB.width(TBChip("WIFI"), valueWidth)
            let graph = TBGraph()
            views = [chip, TB.flexible(graph, height: 26)]
            updater = {
                let m = NetworkMonitor.shared
                chip.set(m.wifi.map { "\($0.quality)% \($0.band)" } ?? "Off")
                let n = Custom.tbTabSamples
                graph.capacity = n
                graph.colors = [Custom.statNS("net", level: nil), TB.grey]
                graph.series = [Array(m.rssiHistory.suffix(n)).map { min(max(($0 + 100) / 60, 0), 1) }]
            }
        case .cores where Custom.coresCombined:
            content.distribution = .fill
            let chip = TB.width(TBChip("CORES"), valueWidth)
            let graph = TBGraph()
            graph.fillFirst = false
            views = [chip, TB.flexible(graph, height: 26)]
            updater = {
                guard let s = StatusModel.current else { return }
                let n = Custom.tbTabSamples
                let avg = s.cores.compactMap { $0.last }.reduce(0, +) / Double(max(s.cores.count, 1))
                chip.set(TB.pct(avg))
                graph.capacity = n
                graph.colors = (0..<max(s.cores.count, 1)).map { coreColorNS($0, s.cores.count) }
                graph.series = s.cores.map { Custom.tail($0, n) }
            }
        case .cores:
            // One card per processor core, each with its own live graph.
            let count = max(StatusModel.current?.cores.count ?? 0, 1)
            let cards = (0..<count).map { TBStatCard("C\($0 + 1)") }
            views = fitOrScroll(cards.map { (key: "core", card: $0) })
            updater = {
                guard let s = StatusModel.current else { return }
                let n = Custom.tbTabSamples
                for (i, card) in cards.enumerated() where i < s.cores.count {
                    let values = s.cores[i]
                    card.set(TB.pct(values.last))
                    card.mini.slots = n
                    card.mini.color = TBTheme.graph("cpu", Custom.statNS("cpu", level: values.last))
                    card.mini.values = Custom.tail(values, n)
                }
            }
        case .overview, .custom:
            // All: the cards picked for it. Custom: your own choice of graphs, side by side.
            let isAll = t == .overview
            let keys = Custom.list(isAll ? "tbAllStats" : "tbCustomGraphs")
            let cards = keys.map { (key: $0, card: TBStatCard(TB.label(for: $0))) }
            views = fitOrScroll(cards)
            updater = { [weak self] in
                self?.fillCards(cards, samples: isAll ? Custom.tbAllSamples : Custom.tbCustomSamples)
            }
        case .cpu, .gpu:
            let isCPU = t == .cpu
            let chip = TB.width(TBChip(isCPU ? "CPU" : "GPU"), valueWidth)
            let graph = TB.flexible(TBGraph(), height: 26)
            views = [chip, graph]
            updater = {
                guard let s = StatusModel.current else { return }
                let values = isCPU ? s.cpu : s.gpu
                chip.set(TB.pct(values.last))
                graph.capacity = Custom.tbTabSamples
                graph.colors = [Custom.statNS(isCPU ? "cpu" : "gpu", level: values.last), TB.grey]
                graph.series = [Custom.tail(values, Custom.tbTabSamples)]
            }
        case .memory:
            let chip = TB.width(TBChip("MEM"), valueWidth)
            let graph = TB.flexible(TBGraph(), height: 26)
            views = [chip, graph]
            updater = {
                guard let s = StatusModel.current else { return }
                chip.set(TB.pct(Double(s.memUsed) / Double(max(s.memTotal, 1))))
                graph.capacity = Custom.tbTabSamples
                graph.colors = [Custom.statNS("mem", level: Double(s.memUsed) / Double(max(s.memTotal, 1))), TB.grey]
                graph.series = [Custom.tail(s.memHistory, Custom.tbTabSamples)]
            }
        case .battery:
            let chip = TB.width(TBChip("BAT"), valueWidth)
            let chart = TB.flexible(TBBatteryChart(), height: 26)
            let accCount = TB.accessoryLevels().count
            accShownCount = accCount
            let acc = TB.width(TBStatCard("ACC"), TB.accCardWidth(accCount))
            acc.expandMini()
            views = TB.accessoryLevels().isEmpty ? [chip, chart] : [chip, chart, acc]
            updater = {
                let items = TB.accessoryLevels()
                if items.count != self.accShownCount { self.rebuildSoon(items.count) }
                acc.set(items.map { $0.level }.min().map { TB.pct($0) } ?? "None")
                acc.mini.accessories = items
                guard let s = StatusModel.current, let b = s.battery else { chip.set("None"); return }
                chip.set(TB.pct(b.percent) + (b.pluggedIn ? "🔋" : ""))
                chart.current = (b.percent, b.charging)
                chart.buckets = Custom.lastHours(s.batteryBuckets, Custom.batTabHours)
            }
        case .network, .disk:
            let isNet = t == .network
            let chip = TB.width(TBChip(isNet ? "NET" : "DISK"), valueWidth)
            let graph = TB.flexible(TBGraph(), height: 26)
            views = [chip, graph]
            updater = {
                guard let s = StatusModel.current else { return }
                let n = Custom.tbTabSamples
                graph.capacity = n
                let first = Custom.tail(isNet ? s.netDown : s.diskRead, n)
                let second = Custom.tail(isNet ? s.netUp : s.diskWrite, n)
                chip.set(isNet ? "↓" + TB.compactRate(first.last ?? 0)
                               : "R " + TB.compactRate(first.last ?? 0))
                let peak = max(first.max() ?? 0, second.max() ?? 0, isNet ? 50_000 : 1_000_000)
                graph.topLabel = formatRate(peak).replacingOccurrences(of: "/s", with: "")
                graph.colors = [Custom.statNS(isNet ? "net" : "disk", level: nil), TB.grey]
                graph.series = [first.map { $0 / peak }, second.map { $0 / peak }]
            }
        case .fans:
            let speed = TB.width(TBChip("FAN"), 130), thermal = TB.width(TBChip("THERMAL"), 140)
            fanButtons = FanMode.allCases.enumerated().map { i, m in
                let b = TB.pill(m.rawValue, target: self, action: #selector(fanPressed(_:)))
                b.tag = i
                return b
            }
            let modes = NSStackView(views: fanButtons)
            modes.spacing = 4
            // Equal flexible space on both sides centres the three controls.
            let left = TB.flexible(NSView()), right = TB.flexible(NSView())
            views = [left, speed, modes, thermal, right]
            afterLayout = { right.widthAnchor.constraint(equalTo: left.widthAnchor).isActive = true }
            updater = {
                if let f = FanModel.current {
                    speed.set(f.fans.isEmpty ? "None"
                              : f.fans.allSatisfy { $0.actual < 1 } ? "Stopped"
                              : f.fans.map { "\(Int($0.actual))" }.joined(separator: "/") + " rpm")
                    let current = FanMode.allCases.firstIndex(of: f.mode) ?? 0
                    for b in self.fanButtons {
                        TB.styleCard(b, selected: b.tag == current)
                        b.isEnabled = !f.fans.isEmpty && !f.busy
                    }
                }
                if let s = StatusModel.current { thermal.set(s.thermal.title) }
            }
        }
        content.setViews(views, in: .leading)
        afterLayout?()  // constraints between views can only be added once they're on screen
        pendingLayout.forEach { $0() }
        pendingLayout = []
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            for v in views { v.alphaValue = 0 }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                for v in views { v.animator().alphaValue = 1 }
            }
        }
        updater?()
    }
}


// MARK: - Control Strip button, drawn from its settings

extension TB {
    static func stripBezel() -> NSColor {
        switch UserDefaults.standard.string(forKey: "cs.bg") ?? "accent" {
        case "none": return .clear
        case "custom": return NSColor(hex: UserDefaults.standard.string(forKey: "cs.bgHex") ?? "") ?? idle
        default: return idle
        }
    }

    /// The Control Strip button: up to three stats, stacked or in one line, as graph + value,
    /// graph only, bar + value or value only, with letters, names or no labels.
    nonisolated(unsafe) private static var stripStamp = ""
    nonisolated(unsafe) private static var stripLast: NSImage?

    /// The Control Strip button's picture. If its numbers, graph and look settings are the
    /// same as last time, the last picture is reused instead of being drawn again.
    @MainActor static func stripCustom(_ keys: [String], widest: Bool) -> NSImage {
        guard let s = StatusModel.current else { return stripCustomDraw(keys, widest: widest) }
        let d = UserDefaults.standard
        let n = Custom.stripSamples
        let numbers = keys.prefix(3).map { key -> String in
            let st = MenuBarRenderer.stat(key, s, samples: n)
            return key + "=" + st.value + "|" + (st.series ?? []).suffix(n).map { String(Int($0 * 40)) }.joined(separator: ",")
        }.joined(separator: ";")
        let look = ["cs.style", "cs.labels", "cs.colored", "cs.width", "cs.small", "cs.layout", "cs.bg", "cs.bgHex",
                    "accentHex", "accentSource", "colorMode"].map { d.string(forKey: $0) ?? "" }.joined(separator: "|")
        let stamp = numbers + "|\(widest)|" + look
        if stamp == stripStamp, let last = stripLast { return last }
        let image = stripCustomDraw(keys, widest: widest)
        stripStamp = stamp
        stripLast = image
        return image
    }

    @MainActor static func stripCustomDraw(_ keys: [String], widest: Bool) -> NSImage {
        let d = UserDefaults.standard
        let height: CGFloat = 26
        guard let s = StatusModel.current else { return NSImage(size: NSSize(width: 40, height: height)) }
        let n = Custom.stripSamples
        let style = d.string(forKey: "cs.style") ?? "graph"
        let labelsMode = d.string(forKey: "cs.labels") ?? "letters"
        let colored = d.bool(forKey: "cs.colored")
        let widthMode = d.string(forKey: "cs.width") ?? "regular"
        let small = d.bool(forKey: "cs.small")
        let oneLine = d.string(forKey: "cs.layout") == "line"
        let reported = keys.filter { !$0.hasPrefix("vp.") || HostDash.shared.available(String($0.dropFirst(3))) }
        let rows = Array(reported.prefix(3)).map { (key: $0, st: MenuBarRenderer.stat($0, s, samples: n)) }
        let showValue = style != "graphOnly"
        let showGraph = style != "value"

        func label(_ st: MenuBarRenderer.Stat) -> String? {
            labelsMode == "letters" ? st.short : labelsMode == "short" ? st.full : nil
        }
        func shown(_ st: MenuBarRenderer.Stat) -> String { widest ? st.widest : st.value }
        func valueText(_ text: String, _ size: CGFloat) -> NSAttributedString {
            // Values of 100 and up get slightly smaller text.
            let font = NSFont.monospacedDigitSystemFont(ofSize: text.hasPrefix("100") ? size - 1.5 : size, weight: .semibold)
            return withPlug(text, [.font: font, .foregroundColor: NSColor.white])
        }
        func labelText(_ text: String, _ size: CGFloat) -> NSAttributedString {
            NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size, weight: .bold),
                                                          .foregroundColor: NSColor(white: 1, alpha: 0.7)])
        }
        func drawGraph(_ key: String, _ st: MenuBarRenderer.Stat, in area: NSRect) {
            let color = colored ? st.color : NSColor.white
            if key == "bat" && style != "bar" {
                drawBatteryBars(Custom.lastHours(s.batteryBuckets, Custom.batStripHours), in: area, bars: 0,
                                current: (st.level, st.charging))
            } else if style != "bar", let multi = st.multi, !multi.isEmpty {
                drawMultiLines(multi, in: area, slots: n, flipped: true)
            } else if style != "bar", let series = st.series, series.count > 1 {
                drawSpark(series, in: area, color: color, slots: n)
            } else {
                // Level bar: for the Bar style, and for stats without a history.
                let h = min(area.height, 5)
                let track = NSRect(x: area.minX, y: area.midY - h / 2, width: area.width, height: h)
                NSColor(white: 1, alpha: 0.16).setFill()
                NSBezierPath(roundedRect: track, xRadius: h / 2, yRadius: h / 2).fill()
                var fill = track
                fill.size.width = max(h, track.width * CGFloat(min(max(st.level, 0), 1)))
                (st.battery || colored ? st.color : NSColor.white).setFill()
                NSBezierPath(roundedRect: fill, xRadius: h / 2, yRadius: h / 2).fill()
            }
        }

        if !oneLine {
            // Stacked rows: label, graph, value.
            let count = max(rows.count, 1)
            let rowH = height / CGFloat(count)
            let size: CGFloat = (count >= 3 ? 7.5 : count == 2 ? 9.5 : 11) - (small ? 1 : 0)
            let labelW = rows.compactMap { label($0.st) }.map { ceil(labelText($0, size).size().width) + 3 }.max() ?? 0
            let reserved = showValue ? (rows.map { ceil(valueText($0.st.widest, size).size().width) }.max() ?? 0) : 0
            let base: CGFloat = widthMode == "compact" ? 56 : widthMode == "wide" ? 100 : 76
            let width = max(base, labelW + reserved + (showGraph ? 16 : 2))
            let image = NSImage(size: NSSize(width: width, height: height), flipped: true) { _ in
                let shownW = showValue ? (rows.map { ceil(valueText(shown($0.st), size).size().width) }.max() ?? 0) : 0
                let graphW = max(8, width - labelW - (showValue ? shownW + 3 : 0))
                for (i, row) in rows.enumerated() {
                    let top = rowH * CGFloat(i)
                    if let l = label(row.st) {
                        let a = labelText(l, size)
                        a.draw(at: NSPoint(x: 0, y: top + (rowH - a.size().height) / 2))
                    }
                    if showGraph {
                        drawGraph(row.key, row.st, in: NSRect(x: labelW, y: top + 1, width: graphW, height: rowH - 2))
                    }
                    if showValue {
                        let v = valueText(shown(row.st), size)
                        v.draw(at: NSPoint(x: width - v.size().width, y: top + (rowH - v.size().height) / 2))
                    }
                }
                return true
            }
            image.isTemplate = false
            return image
        }

        // One line: label, value and a small graph for each stat, side by side.
        let size: CGFloat = small ? 10 : 12
        let graphW: CGFloat = widthMode == "compact" ? 16 : widthMode == "wide" ? 36 : 24
        var pieces: [(width: CGFloat, draw: (CGFloat) -> Void)] = []
        for (i, row) in rows.enumerated() {
            if i > 0 { pieces.append((7, { _ in })) }
            if let l = label(row.st) {
                let a = labelText(l, size - 2)
                pieces.append((ceil(a.size().width) + 3, { x in a.draw(at: NSPoint(x: x, y: (height - a.size().height) / 2)) }))
            }
            if showValue {
                let w = ceil(valueText(row.st.widest, size).size().width)
                let t = valueText(shown(row.st), size)
                pieces.append((w + 2, { x in t.draw(at: NSPoint(x: x + w - t.size().width, y: (height - t.size().height) / 2)) }))
            }
            if showGraph {
                pieces.append((graphW, { x in drawGraph(row.key, row.st, in: NSRect(x: x, y: 6, width: graphW, height: height - 12)) }))
            }
        }
        let total = max(30, pieces.reduce(0) { $0 + $1.width })
        let image = NSImage(size: NSSize(width: total, height: height), flipped: true) { _ in
            var x: CGFloat = 0
            for p in pieces {
                p.draw(x)
                x += p.width
            }
            return true
        }
        image.isTemplate = false
        return image
    }
}
