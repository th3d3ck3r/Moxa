import SwiftUI
import AppKit
import Combine

// MARK: - Touch Bar view

/// The Touch Bar visualizer. Listens only while it's on screen.
final class TBVisualizerView: NSView {
    private var timer: DispatchSourceTimer?
    private var f = VizFrame()
    private var dt: CGFloat = 0            // seconds to advance on the next draw; 0 when macOS just redraws
    private var clock: CGFloat = 0
    private var flash: CGFloat = 0
    private var shown: VizStyle?
    private var holdingAudio = false

    // What the styles remember between frames.
    private var a1: [CGFloat] = [], a2: [CGFloat] = [], a3: [CGFloat] = [], a4: [CGFloat] = []
    private var stars: [(x: CGFloat, y: CGFloat, z: CGFloat)] = []
    private var trails: [[CGFloat]] = []
    private var heat: CGContext?
    private var sparks: [(x: CGFloat, y: CGFloat, vx: CGFloat, vy: CGFloat, life: CGFloat, color: NSColor)] = []
    private var forks: [(x: CGFloat, y: CGFloat, life: Int, dir: CGFloat)] = []
    private var bubbles: [(x: CGFloat, y: CGFloat, r: CGFloat)] = []
    private var towers: [(x: CGFloat, w: CGFloat, h: CGFloat, k: Int)] = []
    private var drops: [(x: Float, y: Float, vx: Float, vy: Float, r: Float)] = []
    private var beads: [(x: CGFloat, v: CGFloat, r: CGFloat)] = []
    private var blobs: [(x: CGFloat, p: CGFloat, sp: CGFloat)] = []
    private var fluid: CGContext?
    private var fluidPrev: [Float] = []

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 28) }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        timer?.cancel()
        timer = nil
        if window != nil {
            // Moving between windows calls this again without a "gone" in between; only take
            // the audio once, so it's given back exactly once.
            if !holdingAudio {
                holdingAudio = true
                VizEngine.shared.viewsShowing += 1
                VizEngine.shared.acquire()
            }
            // A strict, zero-leeway timer keeps frames evenly spaced.
            let t = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
            t.schedule(deadline: .now(), repeating: 1 / Double(VizSettings.fps), leeway: .nanoseconds(0))
            t.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.step() }
            }
            t.resume()
            timer = t
        } else {
            if holdingAudio {
                holdingAudio = false
                VizEngine.shared.viewsShowing = max(0, VizEngine.shared.viewsShowing - 1)
                VizEngine.shared.release()
            }
            reset()
        }
    }

    private func reset() {
        a1 = []; a2 = []; a3 = []; a4 = []
        stars = []; trails = []; sparks = []; forks = []; bubbles = []; towers = []
        drops = []; beads = []; blobs = []
        heat = nil
        fluid = nil
    }

    private func step() {
        Perf.mark("visualizer")
        defer { Perf.done() }
        let style = VizEngine.shared.style
        if style != shown {
            shown = style
            reset()
        }
        let count = style == .mirrorPulse ? max(4, VizSettings.bars(style) / 2)
            : (style.usesBars ? VizSettings.bars(style) : 48)
        f = VizEngine.shared.frame(bands: count)
        dt = 1 / CGFloat(VizSettings.fps)
        clock += dt
        flash = f.beat ? 1 : flash * 0.9
        needsDisplay = true
    }

    // MARK: Shared helpers

    /// The color everything is tinted with: your custom visualizer color, or the accent.
    private var tint: NSColor { VizSettings.colors == "custom" ? VizSettings.customColor : VizColors.accent }

    private var tintRGB: (Float, Float, Float) {
        let c = tint.usingColorSpace(.sRGB) ?? NSColor(srgbRed: 0.88, green: 0.14, blue: 0.25, alpha: 1)
        return (Float(c.redComponent) * 255, Float(c.greenComponent) * 255, Float(c.blueComponent) * 255)
    }

    /// The loudness at a point along the spectrum (0 = lowest notes, 1 = highest), smoothed
    /// between bands.
    private func level(_ u: CGFloat) -> CGFloat {
        let n = f.bands.count
        guard n > 1 else { return n == 1 ? CGFloat(f.bands[0]) : 0 }
        let p = min(CGFloat(n) - 1.001, max(0, u * CGFloat(n - 1)))
        let i = Int(p), t = p - CGFloat(i)
        return CGFloat(f.bands[i]) * (1 - t) + CGFloat(f.bands[i + 1]) * t
    }

    private func size(_ a: inout [CGFloat], _ n: Int) {
        if a.count != n { a = [CGFloat](repeating: 0, count: n) }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        let r = bounds.insetBy(dx: 2, dy: 1)
        // Motion advances once per frame, even if macOS asks for extra redraws.
        let step = dt
        dt = 0
        if f.silent {
            drawQuiet(r)
            return
        }
        switch shown ?? VizEngine.shared.style {
        case .springBars: drawSpring(r, step)
        case .mirrorPulse: drawMirror(r)
        case .aurora: drawAurora(cg, r)
        case .ferrofluid: drawFerro(cg, step)
        case .mercury: drawMercury(cg, step)
        case .lava: drawLava(cg, step)
        case .warp: drawWarp(cg, r, step)
        case .ribbon: drawRibbon(r, step)
        case .heatStrip: drawHeat(cg, step)
        case .skyline: drawSkyline(r, step)
        case .fountain: drawFountain(cg, r, step)
        case .arc: drawArc(cg, r, step)
        case .liquid: drawLiquid(r, step)
        case .bounce: drawBounce(cg, r, step)
        }
    }

    private func drawQuiet(_ r: NSRect) {
        switch VizSettings.silent {
        case "hide":
            return
        case "flat":
            tint.withAlphaComponent(0.4).setFill()
            NSBezierPath(rect: NSRect(x: r.minX, y: r.midY, width: r.width, height: 1)).fill()
        default:
            // Gentle idle ripple.
            let path = NSBezierPath()
            for s in 0...80 {
                let p = NSPoint(x: r.minX + r.width * CGFloat(s) / 80, y: r.midY + sin(clock * 1.5 + CGFloat(s) * 0.25) * 2)
                if s == 0 { path.move(to: p) } else { path.line(to: p) }
            }
            tint.withAlphaComponent(0.5).setStroke()
            path.lineWidth = 1
            path.stroke()
        }
    }

    // 1. Spring bars: bars overshoot and settle, with glowing caps and a reflection.
    private func drawSpring(_ r: NSRect, _ dt: CGFloat) {
        let style = VizStyle.springBars, n = f.bands.count
        guard n > 0 else { return }
        size(&a1, n); size(&a2, n); size(&a3, n); size(&a4, n)
        let gap = CGFloat(VizSettings.gap(style))
        let bw = max(1, (r.width - gap * CGFloat(n - 1)) / CGFloat(n))
        let base = r.minY + r.height * 0.26, span = r.maxY - base - 2, mirror = base - r.minY
        let damp = 24 - CGFloat(VizSettings.amount(style)) * 18        // less damping = bouncier
        let rounded = VizSettings.rounded(style), peaks = VizSettings.peaks(style)
        let caps = NSBezierPath()
        for i in 0..<n {
            a2[i] += ((CGFloat(f.bands[i]) - a1[i]) * 260 - a2[i] * damp) * dt
            a1[i] += a2[i] * dt
            let y = min(1.12, max(0, a1[i]))
            if y >= a3[i] { a3[i] = y; a4[i] = 0 } else { a4[i] += 2.2 * dt; a3[i] = max(y, a3[i] - a4[i] * dt) }
            let x = r.minX + CGFloat(i) * (bw + gap), bh = max(1, min(span, y * span))
            let color = VizColors.color(i, n, Float(min(1, y)))
            color.setFill()
            let bar = NSRect(x: x, y: base, width: bw, height: bh)
            if rounded {
                NSBezierPath(roundedRect: bar, xRadius: min(bw / 2, 2), yRadius: min(bw / 2, 2)).fill()
            } else {
                NSBezierPath(rect: bar).fill()
            }
            // Reflection: brighter near the bar, fainter further down.
            let depth = min(mirror, bh * 0.5)
            color.withAlphaComponent(0.24).setFill()
            NSBezierPath(rect: NSRect(x: x, y: base - 1 - depth / 2, width: bw, height: depth / 2)).fill()
            color.withAlphaComponent(0.09).setFill()
            NSBezierPath(rect: NSRect(x: x, y: base - 1 - depth, width: bw, height: depth / 2)).fill()
            if peaks { caps.appendRect(NSRect(x: x, y: base + min(span, a3[i] * span) + 1, width: bw, height: 1.5)) }
        }
        if peaks {
            // One glow for all the caps together.
            NSGraphicsContext.saveGraphicsState()
            let glow = NSShadow()
            glow.shadowBlurRadius = 5
            glow.shadowColor = tint
            glow.set()
            NSColor.white.setFill()
            caps.fill()
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    // 2. Mirror pulse: grows up and down from the middle line, bass at the centre.
    private func drawMirror(_ r: NSRect) {
        let style = VizStyle.mirrorPulse, n = f.bands.count
        guard n > 0 else { return }
        let gap = CGFloat(VizSettings.gap(style))
        let bw = max(1, (r.width / 2 - gap * CGFloat(n)) / CGFloat(n))
        let rounded = VizSettings.rounded(style)
        var rects: [(NSRect, NSColor)] = []
        let all = NSBezierPath()
        for j in 0..<n {
            let v = CGFloat(f.bands[j]), half = max(1, v * r.height * 0.48)
            let color = VizColors.color(j, n, Float(v))
            let offset = gap / 2 + CGFloat(j) * (bw + gap)
            for x in [r.midX + offset, r.midX - offset - bw] {
                let rect = NSRect(x: x, y: r.midY - half, width: bw, height: half * 2)
                rects.append((rect, color))
                all.append(rounded ? NSBezierPath(roundedRect: rect, xRadius: bw / 2, yRadius: bw / 2) : NSBezierPath(rect: rect))
            }
        }
        // One soft glow behind everything, then the crisp bars on top.
        NSGraphicsContext.saveGraphicsState()
        let glow = NSShadow()
        glow.shadowBlurRadius = 2 + CGFloat(VizSettings.amount(style)) * 9
        glow.shadowColor = tint
        glow.set()
        tint.withAlphaComponent(0.6).setFill()
        all.fill()
        NSGraphicsContext.restoreGraphicsState()
        for (rect, color) in rects {
            color.setFill()
            if rounded {
                NSBezierPath(roundedRect: rect, xRadius: bw / 2, yRadius: bw / 2).fill()
            } else {
                NSBezierPath(rect: rect).fill()
            }
        }
    }

    // 3. Aurora: translucent ribbons of light that add together where they overlap.
    private func ribbonColor(_ i: Int, _ n: Int) -> NSColor {
        if VizSettings.colors == "rainbow" || VizSettings.colors == "vu" {
            return VizColors.color(i, n, Float(i + 1) / Float(n))
        }
        let base = tint.usingColorSpace(.deviceRGB) ?? tint
        let shift: [CGFloat] = [0, 0.06, -0.14, 0.03, -0.07, 0.1]
        var hue = base.hueComponent + shift[i % shift.count]
        hue -= floor(hue)
        return NSColor(hue: hue, saturation: max(0.55, base.saturationComponent), brightness: 1, alpha: 1)
    }

    private func drawAurora(_ cg: CGContext, _ r: NSRect) {
        let layers = 2 + Int((VizSettings.amount(.aurora) * 4).rounded())       // 2 to 6 ribbons
        cg.saveGState()
        cg.setBlendMode(.plusLighter)
        for layer in 0..<layers {
            let l = CGFloat(layer)
            var pts: [NSPoint] = []
            for k in 0...48 {
                let u = CGFloat(k) / 48
                var pos = u * 0.7 + l * 0.09 + 0.15 * sin(clock * 0.3 + l)
                pos -= floor(pos)
                let wave = 0.55 + 0.45 * sin(u * 5 + clock * (0.8 + l * 0.3) + l * 2)
                pts.append(NSPoint(x: r.minX + u * r.width, y: r.minY + r.height * (0.1 + 0.85 * level(pos) * wave)))
            }
            let path = graphPath(pts, minY: r.minY, maxY: r.maxY)
            path.line(to: NSPoint(x: r.maxX, y: r.minY))
            path.line(to: NSPoint(x: r.minX, y: r.minY))
            path.close()
            let color = ribbonColor(layer, layers)
            NSGradient(starting: color.withAlphaComponent(0.04), ending: color.withAlphaComponent(0.55))?
                .draw(in: path, angle: 90)
        }
        cg.restoreGState()
    }

    // 4-6. The fluid styles: soft blobs that melt into each other where they touch.

    private struct Blob {
        var x: Float
        var y: Float
        var r2: Float
    }

    /// Draws blobs as one liquid. Every pixel adds up how close it is to each blob; where the
    /// total passes a threshold it's inside the liquid, which is what makes blobs merge with
    /// rounded necks instead of overlapping as circles. `shade` colors a pixel from how deep
    /// it is (0 at the edge, 1 inside), whether it's on an upper surface, and its height
    /// (0 at the top of the strip, 1 at the bottom).
    private func fluidImage(_ list: [Blob], poolY: Float?,
                            shade: (_ depth: Float, _ upper: Bool, _ down: Float) -> (Float, Float, Float)) -> CGImage? {
        let w = max(8, Int(bounds.width)), h = max(8, Int(bounds.height))
        if fluid == nil || fluid?.width != w || fluid?.height != h {
            fluid = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            fluidPrev = [Float](repeating: 0, count: w)
        }
        guard let ctx = fluid, let raw = ctx.data, fluidPrev.count == w else { return nil }
        let px = raw.bindMemory(to: UInt8.self, capacity: ctx.bytesPerRow * h)
        let rowBytes = ctx.bytesPerRow
        var prev = fluidPrev
        for i in 0..<w { prev[i] = 0 }
        for y in 0..<h {
            let fy = Float(y)
            let pool = poolY.map { max(0, (fy - $0) * 0.4) } ?? 0
            var p = y * rowBytes
            for x in 0..<w {
                let fx = Float(x)
                var total = pool
                for b in list {
                    let dx = fx - b.x, dy = fy - b.y
                    total += b.r2 / (dx * dx + dy * dy + 0.5)
                }
                let rising = total > prev[x]
                prev[x] = total
                if total < 0.9 {
                    px[p] = 0; px[p + 1] = 0; px[p + 2] = 0; px[p + 3] = 0
                } else {
                    let alpha: Float = total >= 1 ? 1 : (total - 0.9) * 10          // soft edge
                    let c = shade(min(1, max(0, (total - 1) / 0.7)), rising, fy / Float(h))
                    px[p] = UInt8(min(255, max(0, c.0 * alpha)))
                    px[p + 1] = UInt8(min(255, max(0, c.1 * alpha)))
                    px[p + 2] = UInt8(min(255, max(0, c.2 * alpha)))
                    px[p + 3] = UInt8(alpha * 255)
                }
                p += 4
            }
        }
        fluidPrev = prev
        return ctx.makeImage()
    }

    private func drawFluid(_ cg: CGContext, _ image: CGImage?, glow: NSColor?) {
        guard let image else { return }
        cg.saveGState()
        if let glow { cg.setShadow(offset: .zero, blur: 7, color: glow.cgColor) }
        cg.interpolationQuality = .high
        cg.draw(image, in: bounds)
        cg.restoreGState()
    }

    // 4. Ferrofluid: a glossy black pool that swells with the music; drops leap out on the
    // beat and fall back in.
    private func drawFerro(_ cg: CGContext, _ dt: CGFloat) {
        let w = Float(max(8, Int(bounds.width))), h = Float(max(8, Int(bounds.height)))
        let n = max(12, Int(w / 19))
        size(&a1, n); size(&a2, n)
        var list: [Blob] = []
        for i in 0..<n {
            a2[i] += ((level(CGFloat(i) / CGFloat(n - 1)) - a1[i]) * 240 - a2[i] * 20) * dt     // thick liquid, but quick to follow the music
            a1[i] += a2[i] * dt
            let l = Float(max(0, a1[i])), radius = 2.5 + l * h * 0.3
            list.append(Blob(x: (Float(i) + 0.5) / Float(n) * w, y: h - 4 - l * h * 0.42, r2: radius * radius))
        }
        let k = h / 44, step = Float(dt)
        if f.beat, dt > 0 {
            for _ in 0..<(1 + Int(VizSettings.amount(.ferrofluid) * 5)) {
                let i = Int.random(in: 0..<n)
                if a1[i] > 0.35 {
                    drops.append((x: list[i].x, y: list[i].y, vx: Float.random(in: -10...10),
                                  vy: -(55 + Float.random(in: 0...45)) * k, r: (2.2 + Float.random(in: 0...1.6)) * k))
                }
            }
        }
        var landed: [Int] = []
        for j in drops.indices {
            drops[j].vy += 210 * k * step
            drops[j].x += drops[j].vx * step
            drops[j].y += drops[j].vy * step
            if drops[j].y >= h - 3 {
                landed.append(min(n - 1, max(0, Int(drops[j].x / w * Float(n)))))
            } else {
                list.append(Blob(x: drops[j].x, y: drops[j].y, r2: drops[j].r * drops[j].r))
            }
        }
        drops.removeAll { $0.y >= h - 3 }
        for i in landed { a2[i] += 0.9 }                       // a drop landing makes the pool bulge
        let (tr, tg, tb) = tintRGB
        let image = fluidImage(list, poolY: h - 5) { depth, upper, _ in
            let rim = (1 - depth) * (1 - depth)                  // tinted light along the edge
            var c = (16 + rim * tr * 0.94, 15 + rim * tg * 0.9, 20 + rim * tb * 0.9)
            if upper, depth > 0.1, depth < 0.4 {                // a white gloss line on upper surfaces
                let gloss = (1 - abs(depth - 0.25) / 0.15) * 190
                c.0 += gloss; c.1 += gloss; c.2 += gloss
            }
            return c
        }
        drawFluid(cg, image, glow: tint)
    }

    // 5. Mercury: liquid-metal beads that drift, merge and split.
    private func drawMercury(_ cg: CGContext, _ dt: CGFloat) {
        let w = Float(max(8, Int(bounds.width))), h = Float(max(8, Int(bounds.height)))
        let n = max(4, Int(Float(max(6, Int(w / 34))) * Float(0.5 + VizSettings.amount(.mercury))))
        if beads.count != n {
            beads = (0..<n).map { (x: (CGFloat($0) + 0.5) / CGFloat(n), v: CGFloat.random(in: -0.025...0.025), r: 0) }
        }
        var list: [Blob] = []
        for j in beads.indices {
            var b = beads[j]
            if dt > 0 {
                b.v += (CGFloat.random(in: -0.125...0.125) + (0.5 - b.x) * 0.02) * dt
                b.v *= 0.995
                b.x += b.v * dt * (0.6 + CGFloat(f.bass) * 2.2)
                if b.x < 0.03 || b.x > 0.97 {
                    b.v = -b.v
                    b.x = min(0.97, max(0.03, b.x))
                }
                b.r += (level(b.x) - b.r) * min(1, dt * 20)
                beads[j] = b
            }
            let radius = h * 0.14 + Float(b.r) * h * 0.3
            list.append(Blob(x: Float(b.x) * w, y: h / 2 + Float(sin(clock * 1.7 + b.x * 20)) * h * 0.06, r2: radius * radius))
        }
        let (tr, tg, tb) = tintRGB
        let image = fluidImage(list, poolY: nil) { depth, upper, _ in
            let edge = 1 - depth
            var v = 118 + (upper ? edge : -edge) * 100            // lit from above, dark underneath
            if upper, depth > 0.15, depth < 0.45 { v += (1 - abs(depth - 0.3) / 0.15) * 130 }
            let under: Float = upper ? 0 : edge * 0.42            // your color reflected on the underside
            return (v + under * tr, v + under * tg, v + 6 + under * tb)
        }
        drawFluid(cg, image, glow: nil)
    }

    // 6. Lava: warm blobs that rise out of a pool, join, and sink back.
    private func drawLava(_ cg: CGContext, _ dt: CGFloat) {
        let w = Float(max(8, Int(bounds.width))), h = Float(max(8, Int(bounds.height)))
        let n = max(4, Int(Float(max(6, Int(w / 38))) * Float(0.5 + VizSettings.amount(.lava))))
        if blobs.count != n {
            blobs = (0..<n).map {
                (x: (CGFloat($0) + 0.5 + CGFloat.random(in: -0.25...0.25)) / CGFloat(n),
                 p: CGFloat.random(in: 0...6.28), sp: CGFloat.random(in: 0.35...0.85))
            }
        }
        var list: [Blob] = []
        for j in blobs.indices {
            blobs[j].p += blobs[j].sp * dt * (0.5 + CGFloat(f.bass) * 2.5)
            let b = blobs[j]
            let rise = Float(0.5 - 0.5 * cos(b.p))
            let radius = h * 0.11 + Float(level(b.x)) * h * 0.2
            list.append(Blob(x: Float(b.x) * w + Float(sin(b.p * 0.7)) * 14, y: h - 3 - rise * h * 0.72, r2: radius * radius))
        }
        let (tr, tg, tb) = tintRGB
        let image = fluidImage(list, poolY: h - 6) { depth, _, down in
            let warm = (1 - down) * depth * 0.6                    // blobs glow warmer as they rise
            return (tr + (255 - tr) * warm, tg + (190 - tg) * warm + (1 - depth) * 40, tb + (90 - tb) * warm + (1 - depth) * 25)
        }
        drawFluid(cg, image, glow: tint)
    }

    // 7. Warp: stars streak outward from the centre, faster as the bass hits.
    private func drawWarp(_ cg: CGContext, _ r: NSRect, _ dt: CGFloat) {
        let want = 40 + Int(VizSettings.amount(.warp) * 220)
        if stars.count != want {
            stars = (0..<want).map { _ in
                (x: CGFloat.random(in: -1...1), y: CGFloat.random(in: 0...1), z: CGFloat.random(in: 0.4...1.4))
            }
        }
        let speed = (0.35 + CGFloat(f.bass) * 3.2) * dt
        let hot = tint.blended(withFraction: 0.6, of: .white) ?? .white
        cg.setLineCap(.round)
        for j in stars.indices {
            var s = stars[j]
            let dir: CGFloat = s.x < 0 ? -1 : 1
            let move = (0.02 + abs(s.x)) * speed * s.z * 3
            s.x += dir * move
            if abs(s.x) > 1 {
                stars[j] = (x: CGFloat.random(in: -0.06...0.06), y: CGFloat.random(in: 0...1), z: s.z)
                continue
            }
            stars[j] = s
            let tail = max(move * 5, 0.003)
            let y = r.minY + s.y * r.height
            cg.setStrokeColor(hot.withAlphaComponent(min(1, abs(s.x) * 1.6 + 0.1)).cgColor)
            cg.setLineWidth(0.6 + s.z * 0.9)
            cg.move(to: CGPoint(x: r.midX + (s.x - dir * tail) * r.width / 2, y: y))
            cg.addLine(to: CGPoint(x: r.midX + s.x * r.width / 2, y: y))
            cg.strokePath()
        }
        if flash > 0.05 {
            cg.setFillColor(tint.withAlphaComponent(flash * 0.18).cgColor)
            cg.fill(r)
        }
    }

    // 8. Ribbon: the real waveform, glowing, with fading trails behind it.
    private func drawRibbon(_ r: NSRect, _ dt: CGFloat) {
        let count = 120, wave = f.wave
        var line = [CGFloat](repeating: r.midY, count: count + 1)
        if wave.count > 1 {
            for k in 0...count {
                let u = CGFloat(k) / CGFloat(count)
                let i = min(wave.count - 1, Int(u * CGFloat(wave.count - 1)))
                line[k] = r.midY + CGFloat(wave[i]) * r.height * 0.47 * sin(u * .pi)     // tapered at the ends
            }
        }
        if dt > 0 || trails.isEmpty {
            trails.append(line)
            let keep = 2 + Int(VizSettings.amount(.ribbon) * 10)
            if trails.count > keep { trails.removeFirst(trails.count - keep) }
        }
        for (j, old) in trails.enumerated() {
            let path = NSBezierPath()
            for k in 0...count where k < old.count {
                let p = NSPoint(x: r.minX + r.width * CGFloat(k) / CGFloat(count), y: old[k])
                if k == 0 { path.move(to: p) } else { path.line(to: p) }
            }
            path.lineJoinStyle = .round
            if j == trails.count - 1 {
                NSGraphicsContext.saveGraphicsState()
                let glow = NSShadow()
                glow.shadowBlurRadius = 7
                glow.shadowColor = tint
                glow.set()
                NSColor.white.setStroke()
                path.lineWidth = 1.6
                path.stroke()
                NSGraphicsContext.restoreGraphicsState()
            } else {
                tint.withAlphaComponent(CGFloat(j + 1) / CGFloat(trails.count) * 0.5).setStroke()
                path.lineWidth = 1
                path.stroke()
            }
        }
    }

    // 9. Heat strip: a scrolling picture of the sound, low notes at the bottom.
    private func drawHeat(_ cg: CGContext, _ dt: CGFloat) {
        let cols = max(40, Int(bounds.width / 2)), rows = 24
        if heat == nil || heat?.width != cols {
            heat = CGContext(data: nil, width: cols, height: rows, bitsPerComponent: 8, bytesPerRow: 0,
                             space: CGColorSpace(name: CGColorSpace.sRGB)!,
                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        }
        guard let h = heat else { return }
        if dt > 0 {
            let speed = 1 + Int(VizSettings.amount(.heatStrip) * 3)                   // columns per frame
            if let old = h.makeImage() {
                h.clear(CGRect(x: 0, y: 0, width: cols, height: rows))
                h.draw(old, in: CGRect(x: -speed, y: 0, width: cols, height: rows))
            }
            for row in 0..<rows {
                h.setFillColor(VizColors.heat(Float(level(CGFloat(row) / CGFloat(rows - 1))) * 1.05).cgColor)
                h.fill(CGRect(x: cols - speed, y: row, width: speed, height: 1))
            }
        }
        if let image = h.makeImage() {
            cg.saveGState()
            cg.interpolationQuality = .high
            cg.draw(image, in: bounds)
            cg.restoreGState()
        }
    }

    // 10. Skyline: buildings rise with the music and their windows light up.
    private func drawSkyline(_ r: NSRect, _ dt: CGFloat) {
        if towers.isEmpty || abs((towers.last.map { $0.x + $0.w } ?? 0) - r.maxX) > 40 {
            towers = []
            var x = r.minX, i = 0
            while x < r.maxX {
                let w = CGFloat(10 + (i * 37 % 9) * 2)
                towers.append((x: x, w: w, h: 0, k: i))
                x += w + 2
                i += 1
            }
        }
        NSGradient(starting: tint.withAlphaComponent(0.18 + CGFloat(f.bass) * 0.4), ending: tint.withAlphaComponent(0))?
            .draw(in: r, angle: 90)
        let walls = NSBezierPath(), roofs = NSBezierPath()
        let lit = [NSBezierPath(), NSBezierPath(), NSBezierPath()]              // dim, medium, bright windows
        let density = 0.4 + CGFloat(VizSettings.amount(.skyline)) * 0.9
        for j in towers.indices {
            var t = towers[j]
            if dt > 0 { t.h += (0.18 + 0.8 * level((t.x + t.w / 2 - r.minX) / r.width) - t.h) * 0.3 }
            towers[j] = t
            let height = t.h * r.height
            walls.appendRect(NSRect(x: t.x, y: r.minY, width: t.w, height: height))
            roofs.appendRect(NSRect(x: t.x, y: r.minY + height - 1, width: t.w, height: 1))
            var wy = r.minY + height - 5, row = 0
            while wy > r.minY + 1 {
                var wx = t.x + 2, col = 0
                while wx < t.x + t.w - 3 {
                    let hash = CGFloat((t.k * 73 + row * 31 + col * 17) % 97) / 97
                    if hash < t.h * density {
                        let flicker = abs(sin(clock * 2 + hash * 40))
                        lit[min(2, Int(flicker * 3))].appendRect(NSRect(x: wx, y: wy, width: 2, height: 2))
                    }
                    wx += 4
                    col += 1
                }
                wy -= 4
                row += 1
            }
        }
        NSColor(srgbRed: 0.085, green: 0.035, blue: 0.047, alpha: 1).setFill()
        walls.fill()
        (tint.blended(withFraction: 0.4, of: .white) ?? tint).withAlphaComponent(0.55).setFill()
        roofs.fill()
        for (i, windows) in lit.enumerated() {
            NSColor(srgbRed: 1, green: 0.8, blue: 0.47, alpha: 0.35 + CGFloat(i) * 0.25).setFill()
            windows.fill()
        }
    }

    // 11. Fountain: each note throws sparks up; they arc over and fall.
    private func drawFountain(_ cg: CGContext, _ r: NSRect, _ dt: CGFloat) {
        let n = f.bands.count, amount = CGFloat(VizSettings.amount(.fountain)), s = r.height / 44
        if dt > 0 {
            let cap = 150 + Int(amount * 500)
            for i in stride(from: 0, to: n, by: 2) {
                let v = CGFloat(f.bands[i])
                if sparks.count < cap, CGFloat.random(in: 0...1) < v * (0.25 + amount * 0.6) {
                    sparks.append((x: r.minX + (CGFloat(i) + CGFloat.random(in: 0...2)) / CGFloat(n) * r.width, y: r.minY,
                                   vx: CGFloat.random(in: -7...7), vy: (30 + v * 110) * s, life: 1,
                                   color: VizColors.color(i, n, Float(v))))
                }
            }
            if f.beat {
                for _ in 0..<(10 + Int(amount * 30)) {
                    sparks.append((x: CGFloat.random(in: r.minX...r.maxX), y: r.minY, vx: CGFloat.random(in: -25...25),
                                   vy: (60 + CGFloat.random(in: 0...70)) * s, life: 1, color: NSColor.white))
                }
            }
            for j in sparks.indices {
                sparks[j].vy -= 230 * s * dt
                sparks[j].x += sparks[j].vx * dt
                sparks[j].y += sparks[j].vy * dt
                sparks[j].life -= dt * 0.9
            }
            sparks.removeAll { $0.life <= 0 || $0.y < r.minY - 4 }
        }
        cg.saveGState()
        cg.setBlendMode(.plusLighter)
        for p in sparks {
            cg.setFillColor(p.color.withAlphaComponent(max(0, p.life)).cgColor)
            cg.fillEllipse(in: CGRect(x: p.x - 1.4, y: p.y - 1.4, width: 2.8, height: 2.8))
        }
        cg.restoreGState()
    }

    // 12. Arc: a crackling electric arc that jumps with the music and forks on the beat.
    private func drawArc(_ cg: CGContext, _ r: NSRect, _ dt: CGFloat) {
        let count = max(60, Int(r.width / 6))
        let reach = r.height * 0.46 * (0.45 + 0.8 * CGFloat(f.bass)) * (0.5 + CGFloat(VizSettings.amount(.arc)))
        var pts: [CGPoint] = []
        for k in 0...count {
            let u = CGFloat(k) / CGFloat(count)
            let y = r.midY + CGFloat.random(in: -1...1) * reach * level(u) * sqrt(max(0, sin(u * .pi)))
            pts.append(CGPoint(x: r.minX + u * r.width, y: min(r.maxY, max(r.minY, y))))
        }
        if f.beat, dt > 0 {
            forks = (0..<3).map { _ -> (x: CGFloat, y: CGFloat, life: Int, dir: CGFloat) in
                let p = pts[Int.random(in: 5..<(count - 5))]
                return (x: p.x, y: p.y, life: 6, dir: Bool.random() ? 1 : -1)
            }
        }
        let hot = tint.blended(withFraction: 0.65, of: .white) ?? .white
        let passes: [(CGFloat, NSColor, CGFloat)] = [(4, tint.withAlphaComponent(0.55), 10), (1.6, hot.withAlphaComponent(0.9), 4), (0.7, .white, 0)]
        for (width, color, blur) in passes {
            cg.saveGState()
            if blur > 0 { cg.setShadow(offset: .zero, blur: blur, color: tint.cgColor) }
            cg.setLineJoin(.round)
            cg.setLineWidth(width)
            cg.setStrokeColor(color.cgColor)
            cg.addLines(between: pts)
            cg.strokePath()
            cg.restoreGState()
        }
        for j in forks.indices where forks[j].life > 0 {
            if dt > 0 { forks[j].life -= 1 }
            var p = CGPoint(x: forks[j].x, y: forks[j].y)
            cg.move(to: p)
            for _ in 0..<5 {
                p.x += 4 + CGFloat.random(in: 0...5)
                p.y += forks[j].dir * CGFloat.random(in: 0...5)
                cg.addLine(to: p)
            }
            cg.setStrokeColor(hot.withAlphaComponent(CGFloat(forks[j].life) / 6).cgColor)
            cg.setLineWidth(0.8)
            cg.strokePath()
        }
    }

    // 13. Liquid: a surface with real waves, pushed by the music and kicked on the beat.
    private func drawLiquid(_ r: NSRect, _ dt: CGFloat) {
        let count = max(60, Int(r.width / 6)), s = r.height / 44
        let slosh = 0.4 + CGFloat(VizSettings.amount(.liquid)) * 1.4
        size(&a1, count); size(&a2, count)
        if dt > 0 {
            for i in 0..<count { a2[i] += (level(CGFloat(i) / CGFloat(count - 1)) - 0.25) * 1100 * s * slosh * dt }
            if f.beat {
                let c = Int.random(in: 0..<count)
                for i in max(0, c - 4)..<min(count, c + 5) { a2[i] += (120 * CGFloat(f.bass) + 40) * s * slosh }
            }
            // Two small steps per frame keep the waves stable at 30 fps too.
            for _ in 0..<2 {
                for i in 0..<count {
                    let left = a1[max(0, i - 1)], right = a1[min(count - 1, i + 1)]
                    a2[i] += ((left + right - 2 * a1[i]) * 900 - a1[i] * 60 - a2[i] * 5) * dt / 2
                }
                for i in 0..<count { a1[i] += a2[i] * dt / 2 }
            }
        }
        let rest = r.minY + r.height * 0.5
        let surface = NSBezierPath(), body = NSBezierPath()
        body.move(to: NSPoint(x: r.minX, y: r.minY))
        for i in 0..<count {
            let p = NSPoint(x: r.minX + r.width * CGFloat(i) / CGFloat(count - 1),
                            y: min(r.maxY - 1, max(r.minY + 1, rest + a1[i])))
            if i == 0 { surface.move(to: p) } else { surface.line(to: p) }
            body.line(to: p)
        }
        body.line(to: NSPoint(x: r.maxX, y: r.minY))
        body.close()
        NSGradient(colors: [tint.blended(withFraction: 0.75, of: .black) ?? tint, tint,
                            tint.blended(withFraction: 0.35, of: .white) ?? tint])?.draw(in: body, angle: 90)
        NSColor.white.withAlphaComponent(0.7).setStroke()
        surface.lineWidth = 1
        surface.stroke()
        if dt > 0 {
            if CGFloat.random(in: 0...1) < 0.25 {
                bubbles.append((x: CGFloat.random(in: r.minX...r.maxX), y: r.minY, r: CGFloat.random(in: 0.6...2)))
            }
            for j in bubbles.indices { bubbles[j].y += 22 * s * dt }
            bubbles.removeAll { $0.y > rest - 2 }
        }
        NSColor.white.withAlphaComponent(0.35).setFill()
        for b in bubbles {
            NSBezierPath(ovalIn: NSRect(x: b.x - b.r, y: b.y - b.r, width: b.r * 2, height: b.r * 2)).fill()
        }
    }

    // 14. Bounce: balls with gravity, kicked up by the music, squashing when they land.
    private func drawBounce(_ cg: CGContext, _ r: NSRect, _ dt: CGFloat) {
        let n = f.bands.count
        guard n > 0 else { return }
        size(&a1, n); size(&a2, n)
        let s = r.height / 44, floorY = r.minY + 3
        let radius = min(5 * s + 1, r.width / CGFloat(n) * 0.32)
        let kick = (110 + CGFloat(VizSettings.amount(.bounce)) * 75) * s
        for i in 0..<n {
            if dt > 0 {
                a2[i] -= 520 * s * dt
                a1[i] += a2[i] * dt
                if a1[i] <= 0 {
                    let energy = CGFloat(f.bands[i])
                    a1[i] = 0
                    a2[i] = energy > 0.22 ? sqrt(energy) * kick : 0
                }
            }
            let cx = r.minX + (CGFloat(i) + 0.5) * r.width / CGFloat(n)
            let color = VizColors.color(i, n, Float(min(1, 0.4 + abs(a2[i]) / (kick + 1))))
            // Its shadow on the floor, fainter the higher it is.
            cg.setFillColor(tint.withAlphaComponent(0.28 * max(0, 1 - a1[i] / (r.height * 0.8))).cgColor)
            cg.fillEllipse(in: CGRect(x: cx - radius * 1.2, y: floorY - 1.4, width: radius * 2.4, height: 2.8))
            // A short trail behind it.
            for g in 1...3 {
                let gy = floorY + radius + a1[i] - a2[i] * 0.012 * CGFloat(4 - g)
                cg.setFillColor(color.withAlphaComponent(0.04 * CGFloat(g)).cgColor)
                cg.fillEllipse(in: CGRect(x: cx - radius * 0.9, y: gy - radius * 0.9, width: radius * 1.8, height: radius * 1.8))
            }
            let squash: CGFloat = a1[i] < 1.5 ? 0.72 : 1
            let half = radius / sqrt(squash)
            cg.setFillColor(color.cgColor)
            cg.fillEllipse(in: CGRect(x: cx - half, y: floorY + a1[i], width: half * 2, height: radius * 2 * squash))
        }
    }
}

// MARK: - Settings

/// Visualizer settings on the Touch Bar page (shown once the hidden checkbox is ticked).
struct VizSettingsSections: View {
    @AppStorage("viz.source") private var source = "system"
    @AppStorage("viz.style") private var style = "bars"
    @AppStorage("viz.shuffle") private var shuffle = "off"
    @AppStorage("viz.shuffleMinutes") private var minutes = 3
    @AppStorage("viz.favorites") private var favorites = ""
    @AppStorage("viz.autoShow") private var autoShow = false
    @AppStorage("viz.strip") private var strip = false
    @AppStorage("viz.silent") private var silent = "ripple"
    @AppStorage("viz.colors") private var colors = "gradient"
    @AppStorage("viz.themed") private var themed = true
    @AppStorage("viz.customHex") private var customHex = "E0243F"
    @AppStorage("viz.sensitivity") private var sensitivity = 1.0
    @AppStorage("viz.smoothing") private var smoothing = 0.5
    @AppStorage("viz.autoLevel") private var autoLevel = true
    @AppStorage("viz.priority") private var priority = false
    @AppStorage("viz.response") private var response = "normal"
    @AppStorage("viz.focus") private var focus = "full"
    @AppStorage("viz.fps") private var fps = 60
    @AppStorage("viz.map") private var map = "fire"

    private var current: VizStyle { VizStyle(rawValue: style) ?? .springBars }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, step: Double = 0.05) -> some View {
        HStack {
            Text(title)
            Slider(value: value, in: range, step: step)
        }
    }

    var body: some View {
        Group {
            Section {
                Picker("Style", selection: $style) {
                    ForEach(VizStyle.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Text(current.blurb).font(.caption).foregroundStyle(.secondary)
                Picker("Shuffle", selection: $shuffle) {
                    Text("Off").tag("off")
                    Text("Every song").tag("song")
                    Text("Every few minutes").tag("minutes")
                }
                .pickerStyle(.segmented)
                if shuffle == "minutes" {
                    Stepper("Every \(minutes) minute\(minutes == 1 ? "" : "s")", value: $minutes, in: 1...30)
                }
                Picker("Listen to", selection: $source) {
                    Text("What the Mac plays").tag("system")
                    Text("Microphone").tag("mic")
                }
                .pickerStyle(.segmented)
                Picker("When it's quiet", selection: $silent) {
                    Text("Idle ripple").tag("ripple")
                    Text("Flat line").tag("flat")
                    Text("Blank").tag("hide")
                }
                .pickerStyle(.segmented)
                Toggle("Switch to the visualizer when music starts", isOn: $autoShow)
                Toggle("Mini visualizer on the Control Strip button", isOn: $strip)
            } header: {
                Text("Visualizer")
            } footer: {
                Text("The Visualizer tab is on the Touch Bar now. It listens only while it's showing (or for the options above), and nothing is recorded.")
            }
            if shuffle != "off" {
                Section {
                    OrderedToggleList(raw: $favorites, options: VizStyle.allCases.map { CustomChoice(key: $0.rawValue, title: $0.title) },
                                      minimum: 0)
                } header: {
                    Text("Shuffle between")
                } footer: {
                    Text("Leave everything unticked to shuffle through all styles.")
                }
            }
            Section("Visualizer look") {
                Toggle("Use the Touch Bar theme's colors", isOn: $themed)
                    .help("While Dusk Glass, Smoke, Lavender or the Touch Bar's own look is on, bars use its card colors")
                Picker("Colors", selection: $colors) {
                    Text("Accent to white").tag("gradient")
                    Text("Accent").tag("accent")
                    Text("Rainbow").tag("rainbow")
                    Text("VU meter").tag("vu")
                    Text("Custom").tag("custom")
                }
                if colors == "custom" {
                    ColorPicker("Custom color", selection: Binding(
                        get: { Color(nsColor: NSColor(hex: customHex) ?? .systemRed) },
                        set: { customHex = NSColor($0).hexString }), supportsOpacity: false)
                }
                slider("Sensitivity", $sensitivity, 0.3...2.5)
                slider("Smoothing", $smoothing, 0...1)
                Toggle("Auto level (fills the bar at any volume)", isOn: $autoLevel)
                Toggle("Keep it smooth (window graphs stop sliding while it shows)", isOn: $priority)
                Picker("Responsiveness", selection: $response) {
                    Text("Calm").tag("calm")
                    Text("Normal").tag("normal")
                    Text("Punchy").tag("punchy")
                }
                .pickerStyle(.segmented)
                Picker("Focus on", selection: $focus) {
                    Text("Bass").tag("bass")
                    Text("Everything").tag("full")
                    Text("Vocals and treble").tag("vocals")
                }
                .pickerStyle(.segmented)
                Picker("Frame rate", selection: $fps) {
                    Text("30 fps").tag(30)
                    Text("60 fps").tag(60)
                }
                .pickerStyle(.segmented)
            }
            VizStyleSettings(style: current).id(current)
            if current == .heatStrip {
                Section {
                    Picker("Heat map", selection: $map) {
                        Text("Fire").tag("fire")
                        Text("Ice").tag("ice")
                        Text("Accent").tag("accent")
                    }
                    .pickerStyle(.segmented)
                }
            }
        }
        .onAppear { TouchBarController.shared.show(tabKey: "viz") }   // live preview
        .onChange(of: source) { VizEngine.shared.restartCapture() }
        .onChange(of: fps) { TouchBarController.shared.reloadBar() }
    }
}

/// Settings for one style, remembered separately for each.
struct VizStyleSettings: View {
    let style: VizStyle
    @AppStorage private var bars: Int
    @AppStorage private var gap: Double
    @AppStorage private var rounded: Bool
    @AppStorage private var peaks: Bool
    @AppStorage private var amount: Double

    init(style: VizStyle) {
        self.style = style
        _bars = AppStorage(wrappedValue: style.defaultBars, "viz.\(style.rawValue).bars")
        _gap = AppStorage(wrappedValue: 2, "viz.\(style.rawValue).gap")
        _rounded = AppStorage(wrappedValue: true, "viz.\(style.rawValue).rounded")
        _peaks = AppStorage(wrappedValue: true, "viz.\(style.rawValue).peaks")
        _amount = AppStorage(wrappedValue: 0.5, "viz.\(style.rawValue).amount")
    }

    var body: some View {
        if style.usesBars || style.usesGap || style.usesRounded || style.usesPeaks || style.amountLabel != nil {
            Section(style.title) {
                if style.usesBars {
                    HStack {
                        Text(style.countLabel)
                        Slider(value: Binding(get: { Double(bars) }, set: { bars = Int($0) }), in: 8...96, step: 1)
                        Text("\(bars)").monospacedDigit().frame(width: 30, alignment: .trailing)
                    }
                }
                if style.usesGap {
                    HStack {
                        Text("Gap")
                        Slider(value: $gap, in: 0...6, step: 0.5)
                    }
                }
                if let label = style.amountLabel {
                    HStack {
                        Text(label)
                        Slider(value: $amount, in: 0...1, step: 0.05)
                    }
                }
                if style.usesRounded { Toggle("Rounded", isOn: $rounded) }
                if style.usesPeaks { Toggle("Falling peaks", isOn: $peaks) }
            }
        }
    }
}

// MARK: - The hidden checkbox

/// Drives the creepy "I'm listening" text: jitter, colour split, flicker, letter swaps,
/// reversals, an echo, and rare 1-second whispers drawn from a shuffled deck so they
/// never seem to repeat. Everything gets more agitated as the pointer comes near.
@MainActor final class CreepyModel: ObservableObject {
    static let resting = "I'm listening"

    @Published var letters: [Character] = Array(CreepyModel.resting)
    @Published var marks: [String] = []
    @Published var offsets: [CGSize] = []
    @Published var split: CGFloat = 0.5
    @Published var hidden = false
    @Published var echo = false
    @Published var recoil: CGFloat = 0
    @Published var twitch: CGSize = .zero
    var nearness: Double = 0
    var touching = false

    private var timer: Timer?
    private var base: [Character] = Array(CreepyModel.resting)
    private var swapped: [Int: Date] = [:]
    private var reversedUntil: Date?
    private var whisperUntil: Date?
    private var nextWhisper = Date().addingTimeInterval(Double.random(in: 8...20))
    private var deck: [String] = []
    private var lastRecoil = Date.distantPast
    private let opened = Date()

    // MARK: Ingredients

    private static let above = Array(UInt32(0x0300)...UInt32(0x0315)).compactMap { Unicode.Scalar($0) }
        + Array(UInt32(0x031A)...UInt32(0x031B)).compactMap { Unicode.Scalar($0) }
        + Array(UInt32(0x033D)...UInt32(0x0344)).compactMap { Unicode.Scalar($0) }
    private static let below = Array(UInt32(0x0316)...UInt32(0x0333)).compactMap { Unicode.Scalar($0) }
        + Array(UInt32(0x0339)...UInt32(0x033C)).compactMap { Unicode.Scalar($0) }
    private static let through = Array(UInt32(0x0334)...UInt32(0x0338)).compactMap { Unicode.Scalar($0) }

    /// Look-alike letters from other alphabets.
    private static let lookalikes: [Character: [Character]] = [
        "I": ["Ӏ", "ǀ", "Ι", "|"], "m": ["ṃ", "м", "ɱ", "ᵯ"], "l": ["ӏ", "ⅼ", "ɭ", "ł"], "i": ["ı", "ɨ", "ἰ", "ỉ"],
        "s": ["ѕ", "ʂ", "ş", "ꜱ"], "t": ["т", "ţ", "ƭ", "ť"], "e": ["ҽ", "ɘ", "ė", "є"], "n": ["и", "ɲ", "ň", "ŋ"],
        "g": ["ɠ", "ǥ", "ɡ", "ğ"], "'": ["ʼ", "ʹ", "`", "˙"],
    ]

    private static let fixedWhispers = [
        "I see you", "don't", "I'm still here", "turn around", "it's behind you", "I heard that", "keep going",
        "who else is there", "not yet", "it's listening too", "you forgot something", "stay", "I was here first",
        "can you hear it", "the fans are breathing", "close the lid", "don't close the lid", "it knows your name",
        "I counted your files", "shh", "louder", "check the trash", "I liked that song", "you blinked",
        "look closer", "wrong tab", "this isn't a setting", "I remember", "why are you here", "it's warm in here",
        "let me out", "under the keys", "I live in the touch bar", "every keystroke", "the cursor moved",
        "nobody else uses this mac", "you'll be back", "it's 3am somewhere", "don't tick it", "tick it",
        "I can wait", "almost done", "it's not the fans", "breathe", "goodnight", "again", "hello?", "...",
        "I'm not Moxa", "it's quieter now", "did you hear the click", "the screen is a window", "both ways",
        "I was in the update", "count the pixels", "still listening", "who unticked me", "you looked away",
        "behind the wallpaper", "in the static", "it hums when you sleep", "it saw the trash", "lower",
        "you can't uninstall me", "I'm in the logs", "read the logs", "it's in the cache", "don't clean me",
        "sit still", "listen", "listen closer", "the room is too quiet", "it learned your voice",
    ]
    private static let subjects = ["it", "something", "nobody", "the mac", "your shadow", "the fan", "the cursor",
                                   "the screen", "the speaker", "the dark", "the other one", "a voice"]
    private static let verbs = ["is listening", "is awake", "remembers", "is in the walls", "knows", "moved",
                                "is closer now", "isn't Moxa", "is counting", "is waiting", "is behind the glass",
                                "followed you here", "never sleeps", "is humming", "heard you"]

    /// Builds a fresh, shuffled deck of whispers, some made from live details.
    private func refill() {
        var pool = CreepyModel.fixedWhispers
        for s in CreepyModel.subjects { for v in CreepyModel.verbs where Bool.random() { pool.append("\(s) \(v)") } }
        let name = NSFullUserName().split(separator: " ").first.map(String.init) ?? ""
        if !name.isEmpty {
            pool += ["\(name)", "\(name), turn around", "\(name)?", "I know you, \(name)", "\(name), don't",
                     "hi \(name)", "\(name) is listening"]
        }
        let f = DateFormatter()
        f.dateFormat = "h:mm"
        pool.append("it's \(f.string(from: Date()))")
        f.dateFormat = "EEEE"
        pool.append("it's \(f.string(from: Date()).lowercased()) again")
        let minutes = Int(Date().timeIntervalSince(opened) / 60)
        if minutes > 0 { pool.append("you've been here \(minutes) minute\(minutes == 1 ? "" : "s")") }
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.count
        pool.append("\(apps) apps are watching")
        if let b = StatusModel.current?.battery { pool.append("\(Int((b.percent * 100).rounded()))% left") }
        if Calendar.current.component(.hour, from: Date()) >= 23 || Calendar.current.component(.hour, from: Date()) < 4 {
            pool += ["it's late", "you should be asleep", "why are you awake"]
        }
        pool += pool.prefix(12).map { String($0.reversed()) }
        deck = pool.shuffled()
    }

    static func randomMarks(_ intensity: Double) -> String {
        var s = ""
        let up = Int.random(in: 1...max(1, Int(2 + intensity * 3)))
        let down = Int.random(in: 0...max(0, Int(1 + intensity * 3)))
        for _ in 0..<up { if let m = above.randomElement() { s.unicodeScalars.append(m) } }
        for _ in 0..<down { if let m = below.randomElement() { s.unicodeScalars.append(m) } }
        if Double.random(in: 0...1) < 0.15 + intensity * 0.3, let m = through.randomElement() { s.unicodeScalars.append(m) }
        return s
    }

    // MARK: Ticking

    func start() {
        guard timer == nil else { return }
        marks = letters.map { _ in CreepyModel.randomMarks(0.2) }
        timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { _ in
            MainActor.assumeIsolated { self.tick() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private var idleSkips = 0

    private func tick() {
        // With the pointer away it shifts a couple of times a second instead of twelve.
        if nearness == 0, whisperUntil == nil {
            idleSkips += 1
            if idleSkips % 5 != 0 { return }
        }
        let now = Date()
        let intensity = 0.15 + nearness * 1.1
        let r = { Double.random(in: 0...1) }

        // Whispers: about every 20–40 s, shown for 1 s so they can be read.
        if let until = whisperUntil, now >= until {
            whisperUntil = nil
            base = Array(CreepyModel.resting)
        } else if whisperUntil == nil, now >= nextWhisper {
            if deck.isEmpty { refill() }
            base = Array(deck.removeLast())
            whisperUntil = now.addingTimeInterval(1.0)
            nextWhisper = now.addingTimeInterval(Double.random(in: 20...40) - nearness * 12)
            swapped = [:]
        }

        // Letter swaps for 0.3 s; occasional reversal.
        if whisperUntil == nil, r() < 0.012 + 0.06 * nearness, !base.isEmpty {
            swapped[Int.random(in: 0..<base.count)] = now.addingTimeInterval(0.3)
        }
        swapped = swapped.filter { $0.value > now }
        if reversedUntil == nil, whisperUntil == nil, r() < 0.0015 + 0.01 * nearness {
            reversedUntil = now.addingTimeInterval(0.15)
        }
        if let until = reversedUntil, now >= until { reversedUntil = nil }

        var shown = base
        for i in shown.indices where swapped[i] != nil {
            if let options = CreepyModel.lookalikes[shown[i]], let c = options.randomElement() { shown[i] = c }
        }
        if reversedUntil != nil { shown.reverse() }
        if shown != letters || marks.count != shown.count {
            letters = shown
            marks = shown.map { _ in CreepyModel.randomMarks(intensity) }
        } else {
            for i in marks.indices where r() < 0.02 + 0.12 * nearness { marks[i] = CreepyModel.randomMarks(intensity) }
        }

        // Jitter, colour split, flicker, echo, twitch.
        offsets = letters.map { _ in
            CGSize(width: CGFloat.random(in: -0.6...0.6) * intensity, height: CGFloat.random(in: -0.9...0.9) * intensity)
        }
        split = CGFloat.random(in: 0.3...1.3) * CGFloat(intensity)
        if hidden { hidden = r() < 0.55 } else if r() < 0.004 + 0.035 * nearness { hidden = true }
        echo = r() < 0.01 + 0.05 * nearness ? true : (echo && r() < 0.7)
        twitch = r() < 0.006 + 0.02 * nearness
            ? CGSize(width: CGFloat.random(in: -1.5...1.5), height: CGFloat.random(in: -1...1)) : .zero

        // Recoil when touched.
        if touching, now.timeIntervalSince(lastRecoil) > 1.2 {
            recoil = CGFloat([-7, 7].randomElement() ?? 7)
            lastRecoil = now
        } else {
            recoil *= 0.7
        }
    }
}

/// The hidden checkbox: "I'm listening" in corrupted, twitching text.
struct CreepyToggle: View {
    /// The checkbox on the wrong side of its text.
    var checkboxTrailing = false
    @AppStorage("viz.enabled") private var on = false
    @StateObject private var model = CreepyModel()
    @Local private var size: CGSize = CGSize(width: 1, height: 1)

    private var glyphs: some View {
        HStack(spacing: 0) {
            ForEach(Array(model.letters.enumerated()), id: \.offset) { i, c in
                Text(String(c) + (i < model.marks.count ? model.marks[i] : ""))
                    .offset(i < model.offsets.count ? model.offsets[i] : .zero)
            }
        }
        .font(.system(size: 10))
        .fixedSize()
    }

    private var box: some View {
        Toggle("", isOn: $on)
            .toggleStyle(.checkbox)
            .labelsHidden()
            .controlSize(.mini)
            .offset(model.twitch)
    }

    private var label: some View {
        ZStack {
            glyphs.foregroundStyle(Color.red.opacity(0.55)).offset(x: -model.split, y: 0.3)
            glyphs.foregroundStyle(Color.cyan.opacity(0.45)).offset(x: model.split, y: -0.3)
            glyphs.foregroundStyle(Color.primary.opacity(0.75))
            if model.echo {
                glyphs.foregroundStyle(Color.secondary.opacity(0.25)).scaleEffect(0.8).offset(x: 3, y: 9)
            }
        }
        .opacity(model.hidden ? 0 : 0.22 + 0.6 * model.nearness)
        .offset(x: model.recoil)
        // A fixed-size box: the text can shift and grow inside it without the settings
        // page having to be laid out again each time.
        .frame(width: 190, height: 34, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { on.toggle() }
    }

    var body: some View {
        HStack(spacing: 4) {
            if checkboxTrailing {
                label
                box
            } else {
                box
                label
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 18)
        .contentShape(Rectangle())
        .background(GeometryReader { geo in Color.clear.onAppear { size = geo.size } })
        .onContinuousHover { phase in
            switch phase {
            case .active(let p):
                let dx = abs(p.x - size.width / 2) / max(size.width / 2, 1)
                let dy = abs(p.y - size.height / 2) / max(size.height / 2, 1)
                model.nearness = max(0, 1 - Double(max(dx, dy)))
                model.touching = dx < 0.45 && dy < 0.5
            case .ended:
                model.nearness = 0
                model.touching = false
            }
        }
        .animation(.easeOut(duration: 0.08), value: model.recoil)
        .onAppear { model.start() }
        .onDisappear { model.stop() }
        .onChange(of: on) { TouchBarController.shared.reloadBar() }
    }
}


/// The open space at the bottom of the Advanced page. Each time the page appears, the
/// checkbox lands somewhere new in it (always fully visible, never on a card), and now and
/// then it's on the wrong side, mirrored, or upside down.
struct CreepySpot: View {
    @Local private var fx = 0.5
    @Local private var fy = 0.5
    @Local private var trailing = false
    @Local private var mirrored = false
    @Local private var flipped = false
    @MainActor private static var last: (x: Double, y: Double)?

    var body: some View {
        GeometryReader { geo in
            CreepyToggle(checkboxTrailing: trailing)
                .fixedSize()
                .scaleEffect(x: mirrored ? -1 : 1, y: 1)
                .rotationEffect(.degrees(flipped ? 180 : 0))
                .position(x: 110 + fx * max(geo.size.width - 220, 0),
                          y: 26 + fy * max(geo.size.height - 52, 0))
        }
        .frame(height: 170)
        .onAppear { shuffle() }
    }

    private func shuffle() {
        // A new spot, clearly away from the last one.
        var x = Double.random(in: 0...1), y = Double.random(in: 0...1)
        for _ in 0..<12 {
            guard let l = CreepySpot.last, hypot(x - l.x, y - l.y) < 0.35 else { break }
            x = .random(in: 0...1)
            y = .random(in: 0...1)
        }
        CreepySpot.last = (x, y)
        fx = x
        fy = y
        trailing = Int.random(in: 0..<6) == 0            // about 1 in 6
        let odd = Int.random(in: 0..<20)
        mirrored = odd == 0                              // 1 in 20
        flipped = odd == 1                               // 1 in 20, never with mirrored
    }
}
