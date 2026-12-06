import SwiftUI
import AppKit
import Carbon

// MARK: - Settings

enum CleaningSettings {
    private static var d: UserDefaults { .standard }

    static let defaults: [String: Any] = [
        "cm.lockKeyboard": true, "cm.lockMouse": true, "cm.lockTouchBar": true, "cm.screen": "black",
        "cm.timer": 300, "cm.key1": 55, "cm.key2": 54, "cm.countdown": true, "cm.animation": "vacuum",
    ]

    static var lockKeyboard: Bool { d.bool(forKey: "cm.lockKeyboard") }
    static var lockMouse: Bool { d.bool(forKey: "cm.lockMouse") }
    static var lockTouchBar: Bool { d.bool(forKey: "cm.lockTouchBar") }
    static var screen: String { d.string(forKey: "cm.screen") ?? "black" }
    static var timer: Int { max(30, d.integer(forKey: "cm.timer")) }
    static var key1: Int64 { Int64(d.integer(forKey: "cm.key1")) }
    /// Never the same key as the first one (that would make it a one-key unlock).
    static var key2: Int64 {
        let k = Int64(d.integer(forKey: "cm.key2"))
        return k == key1 ? (key1 == 54 ? 55 : 54) : k
    }
    static var countdown: Bool { d.bool(forKey: "cm.countdown") }
    static var animation: String { d.string(forKey: "cm.animation") ?? "vacuum" }

    /// Keys you can hold to unlock (key code, name).
    static let keys: [(Int64, String)] = [
        (55, "Left ⌘"), (54, "Right ⌘"), (56, "Left ⇧"), (60, "Right ⇧"), (58, "Left ⌥"), (61, "Right ⌥"),
        (59, "Left ⌃"), (62, "Right ⌃"), (63, "fn"), (53, "Esc"), (49, "Space"), (36, "Return"), (51, "Delete"),
    ]

    /// Adds the Cleaning Mode button to an existing menu bar panel layout, once.
    static func addPanelRowOnce() {
        guard !d.bool(forKey: "cm.rowAdded") else { return }
        d.set(true, forKey: "cm.rowAdded")
        guard let rows = d.object(forKey: "menuRows") as? String, !rows.contains("cleanmode") else { return }
        d.set(rows + ",cleanmode", forKey: "menuRows")
    }

    static func name(_ code: Int64) -> String { keys.first { $0.0 == code }?.1 ?? "Key \(code)" }
}

// MARK: - The input lock (runs on the main run loop)

/// The system-level event tap. Its state lives in plain statics because the callback is a
/// C function that can't carry anything with it.
enum CleaningTap {
    nonisolated(unsafe) static var port: CFMachPort?
    nonisolated(unsafe) static var source: CFRunLoopSource?
    nonisolated(unsafe) static var held: Set<Int64> = []
    nonisolated(unsafe) static var bothSince: CFAbsoluteTime?
    nonisolated(unsafe) static var lockKeys = true
    nonisolated(unsafe) static var lockPointer = true
    nonisolated(unsafe) static var key1: Int64 = 55
    nonisolated(unsafe) static var key2: Int64 = 54

    /// Left/right modifier keys, told apart by their device flag.
    static let modifierMasks: [Int64: UInt64] = [
        59: 0x01, 56: 0x02, 60: 0x04, 55: 0x08, 54: 0x10, 58: 0x20, 61: 0x40, 62: 0x2000, 63: 0x800000,
    ]

    static func track(_ type: CGEventType, _ event: CGEvent) {
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        if type == .flagsChanged {
            if let mask = modifierMasks[code] {
                if event.flags.rawValue & mask != 0 { held.insert(code) } else { held.remove(code) }
            }
        } else if type == .keyDown {
            held.insert(code)
        } else if type == .keyUp {
            held.remove(code)
        }
        if held.contains(key1) && held.contains(key2) {
            if bothSince == nil { bothSince = CFAbsoluteTimeGetCurrent() }
        } else {
            bothSince = nil
        }
    }

    static func start() -> Bool {
        var mask: CGEventMask = 0
        // Mouse buttons and movement, keys, media keys, scrolling, tablet, trackpad gestures.
        for t in [1, 2, 3, 4, 5, 6, 7, 10, 11, 12, 14, 18, 19, 20, 22, 23, 24, 25, 26, 27, 29, 30, 31, 32, 34] {
            mask |= CGEventMask(1) << CGEventMask(t)
        }
        held = []
        bothSince = nil
        guard let tap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: cleaningTapCallback, userInfo: nil)
        else { return false }
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        port = tap
        source = src
        return true
    }

    static func stop() {
        if let port {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
        }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        port = nil
        source = nil
        held = []
        bothSince = nil
    }
}

/// Drops locked input. Keys are still watched so holding the two unlock keys works.
private func cleaningTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                                 refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let port = CleaningTap.port { CGEvent.tapEnable(tap: port, enable: true) }
        return Unmanaged.passUnretained(event)
    }
    let raw = type.rawValue
    let isKeyboard = raw == CGEventType.keyDown.rawValue || raw == CGEventType.keyUp.rawValue
        || raw == CGEventType.flagsChanged.rawValue || raw == 14
    if isKeyboard {
        if raw != 14 { CleaningTap.track(type, event) }
        return CleaningTap.lockKeys ? nil : Unmanaged.passUnretained(event)
    }
    return CleaningTap.lockPointer ? nil : Unmanaged.passUnretained(event)
}

// MARK: - Cleaning Mode

@MainActor final class CleaningMode: ObservableObject {
    static let shared = CleaningMode()

    enum Phase: Equatable { case off, countdown(Int), locked }

    @Published private(set) var phase: Phase = .off
    @Published private(set) var remaining = 0
    @Published private(set) var holdProgress: Double = 0
    /// Held long enough: unlocks as soon as both keys are let go.
    @Published private(set) var armed = false

    private var timer: Timer?
    private var countdownLeft = 3
    private var lockedAt = Date()
    private var overlays: [NSWindow] = []
    private var sleepObservers: [NSObjectProtocol] = []
    private var awake: NSObjectProtocol?
    private var pointerFrozen = false
    private var previousApp: NSRunningApplication?

    var isActive: Bool { phase != .off }

    func toggle() { isActive ? stop() : start() }

    func start() {
        guard phase == .off else { return }
        // Needs Accessibility permission to hold back keys and clicks.
        guard AXIsProcessTrusted() else {
            // The first time, macOS shows its own request (and adds Moxa to the list).
            // After that, Moxa's own reminder, so there's never two dialogs at once.
            if !UserDefaults.standard.bool(forKey: "cm.askedAccess") {
                UserDefaults.standard.set(true, forKey: "cm.askedAccess")
                let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                _ = AXIsProcessTrustedWithOptions(prompt)
                return
            }
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "Cleaning Mode needs Accessibility access"
            alert.informativeText = "To lock the keyboard and trackpad, turn Moxa on in System Settings ▸ Privacy & Security ▸ Accessibility, then start Cleaning Mode again. (After rebuilding Moxa you may need to switch it off and on there.)"
            alert.addButton(withTitle: "Open System Settings")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn,
               let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
            return
        }
        // Another app's password field can let keys slip past the lock.
        if IsSecureEventInputEnabled() {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "Some keys might get through"
            alert.informativeText = "Another app is using secure typing (often a password field). While it is, macOS sends keystrokes straight to it, past Cleaning Mode. Close or click away from the password field first, or continue anyway."
            alert.addButton(withTitle: "Continue")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        PanelWindowStyler.closePanel()
        showOverlays()
        if CleaningSettings.countdown {
            countdownLeft = 3
            phase = .countdown(3)
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
                MainActor.assumeIsolated { CleaningMode.shared.countDown() }
            }
        } else {
            lock()
        }
    }

    private func countDown() {
        countdownLeft -= 1
        if countdownLeft > 0 { phase = .countdown(countdownLeft) } else { lock() }
    }

    private func lock() {
        timer?.invalidate()
        CleaningTap.lockKeys = CleaningSettings.lockKeyboard
        CleaningTap.lockPointer = CleaningSettings.lockMouse
        CleaningTap.key1 = CleaningSettings.key1
        CleaningTap.key2 = CleaningSettings.key2
        guard CleaningTap.start() else {
            stop()
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "Couldn't lock input"
            alert.informativeText = "macOS didn't let Moxa hold back input. Check Moxa is on in System Settings ▸ Privacy & Security ▸ Accessibility (switch it off and on after rebuilding)."
            alert.runModal()
            return
        }
        if CleaningSettings.lockTouchBar { TouchBarController.shared.showCleaningBar(true) }
        if CleaningSettings.lockMouse {
            // Blocking clicks doesn't stop the pointer itself moving, so it's frozen in place
            // and hidden; otherwise wiping the trackpad could push it into a hot corner.
            // macOS only honours this for the frontmost app, so Moxa comes forward meanwhile.
            previousApp = NSWorkspace.shared.frontmostApplication
            NSApp.activate(ignoringOtherApps: true)
            CGAssociateMouseAndMouseCursorPosition(0)
            CGDisplayHideCursor(CGMainDisplayID())
            pointerFrozen = true
        }
        // Keep the display awake, so display sleep can't end Cleaning Mode early.
        awake = ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled, .userInitiated],
                                                      reason: "Cleaning Mode")
        armed = false
        lockedAt = Date()
        remaining = CleaningSettings.timer
        phase = .locked
        // Sleeping or closing the lid always unlocks.
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            sleepObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { CleaningMode.shared.stop() }
            })
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
            MainActor.assumeIsolated { CleaningMode.shared.tick() }
        }
    }

    private func tick() {
        remaining = max(0, CleaningSettings.timer - Int(Date().timeIntervalSince(lockedAt)))
        if let since = CleaningTap.bothSince {
            holdProgress = min(1, (CFAbsoluteTimeGetCurrent() - since) / 3)
        } else {
            holdProgress = 0
        }
        // Unlock only after both keys are released, so nothing pressed while they're still
        // down can land as a ⌘ shortcut.
        if holdProgress >= 1 { armed = true }
        let released = !CleaningTap.held.contains(CleaningTap.key1) && !CleaningTap.held.contains(CleaningTap.key2)
        if remaining == 0 || (armed && released) { stop() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        CleaningTap.stop()
        TouchBarController.shared.showCleaningBar(false)
        for o in sleepObservers { NSWorkspace.shared.notificationCenter.removeObserver(o) }
        sleepObservers = []
        for w in overlays {
            w.contentView = nil      // takes the vacuum out of its window, which stops its timer
            w.orderOut(nil)
        }
        overlays = []
        if pointerFrozen {
            CGAssociateMouseAndMouseCursorPosition(1)
            CGDisplayShowCursor(CGMainDisplayID())
            pointerFrozen = false
            previousApp?.activate()
            previousApp = nil
        }
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        awake = nil
        armed = false
        holdProgress = 0
        phase = .off
    }

    // MARK: Screen

    private func showOverlays() {
        let style = CleaningSettings.screen
        for (i, screen) in NSScreen.screens.enumerated() {
            let main = i == 0
            let frame: NSRect
            if style == "none" {
                guard main else { continue }
                frame = NSRect(x: screen.frame.midX - 230, y: screen.frame.midY - 90, width: 460, height: 180)
            } else {
                frame = screen.frame
            }
            let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.level = .screenSaver
            window.isOpaque = style == "black" || style == "white"
            window.backgroundColor = style == "white" ? .white : style == "dim" ? NSColor.black.withAlphaComponent(0.65)
                : style == "none" ? .clear : .black
            window.ignoresMouseEvents = true
            window.hasShadow = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            let animated = CleaningSettings.animation == "vacuum" && (style == "black" || style == "dim")
            window.contentView = NSHostingView(rootView: CleaningOverlay(showsText: main, onWhite: style == "white",
                                                                         boxed: style == "none", animated: animated))
            window.orderFrontRegardless()
            overlays.append(window)
        }
    }
}

/// The on-screen display: the robot vacuum (on a dark screen) and a timer ring, faint so
/// they don't get in the way of spotting dust.
struct CleaningOverlay: View {
    let showsText: Bool
    let onWhite: Bool
    let boxed: Bool
    var animated = false
    @ObservedObject private var mode = CleaningMode.shared

    private var ink: Color { onWhite ? Color.black.opacity(0.35) : Color.white.opacity(boxed ? 0.85 : 0.45) }
    private var timeText: String { "\(mode.remaining / 60):\(String(format: "%02d", mode.remaining % 60))" }
    private var fraction: Double { Double(mode.remaining) / Double(max(CleaningSettings.timer, 1)) }

    var body: some View {
        ZStack {
            if boxed { RoundedRectangle(cornerRadius: 18).fill(.ultraThinMaterial) }
            if animated { VacuumScene() }
            if showsText {
                VStack(spacing: 14) {
                    switch mode.phase {
                    case .countdown(let n):
                        Text("Locking in").font(.title3)
                        Text("\(n)").font(.system(size: 64, weight: .bold)).monospacedDigit()
                    default:
                        ZStack {
                            Circle().stroke(ink.opacity(0.25), lineWidth: 6)
                            Circle().trim(from: 0, to: fraction)
                                .stroke(ink, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .animation(.linear(duration: 0.25), value: fraction)
                            Text(timeText).font(.system(size: 40, weight: .medium)).monospacedDigit()
                        }
                        .frame(width: 160, height: 160)
                        Text(mode.armed ? "Let go of both keys to unlock"
                             : "Hold \(CleaningSettings.name(CleaningSettings.key1)) + \(CleaningSettings.name(CleaningSettings.key2)) for 3 seconds to unlock")
                            .font(.callout)
                        ProgressView(value: mode.holdProgress).frame(width: 220).tint(ink)
                            .opacity(mode.holdProgress > 0 ? 1 : 0)
                    }
                }
                .foregroundStyle(ink)
                .multilineTextAlignment(.center)
                .padding(24)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A robot vacuum roaming a dusty black screen, leaving clean trails while dust slowly
/// settles back, so it never runs out of work.
struct VacuumScene: NSViewRepresentable {
    func makeNSView(context: Context) -> VacuumView { VacuumView() }
    func updateNSView(_ view: VacuumView, context: Context) {}
}

final class VacuumView: NSView {
    private var dust: CGContext?
    private var timer: Timer?
    private var pos = CGPoint(x: 200, y: 200)
    private var angle: CGFloat = 0.6
    private var turn: CGFloat = 0
    private var time: Double = 0
    private let scale: CGFloat = 0.5          // the dust layer is half resolution; plenty for specks
    private let radius: CGFloat = 40
    private let speed: CGFloat = 2.4

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        timer?.invalidate()
        timer = nil
        guard window != nil else { return }
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            if self == nil { timer.invalidate(); return }
            MainActor.assumeIsolated { self?.step() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func makeDust() {
        let w = Int(bounds.width * scale), h = Int(bounds.height * scale)
        guard w > 0, h > 0 else { return }
        dust = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                         space: CGColorSpace(name: CGColorSpace.sRGB)!,
                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        sprinkle(w * h / 70)
        pos = CGPoint(x: bounds.midX * 0.6, y: bounds.midY * 0.7)
    }

    private func sprinkle(_ count: Int) {
        guard let d = dust else { return }
        for _ in 0..<count {
            d.setFillColor(CGColor(srgbRed: 0.78, green: 0.75, blue: 0.67, alpha: .random(in: 0.15...0.4)))
            let s: CGFloat = Double.random(in: 0...1) < 0.9 ? 1 : 2
            d.fill(CGRect(x: .random(in: 0..<CGFloat(d.width)), y: .random(in: 0..<CGFloat(d.height)), width: s, height: s))
        }
    }

    private func step() {
        if dust == nil || dust?.width != Int(bounds.width * scale) { makeDust() }
        guard let d = dust else { return }
        time += 1.0 / 60
        // Wander gently; bounce off the edges with a random turn, like a real robot vacuum.
        if Double.random(in: 0...1) < 0.01 { turn = .random(in: -0.02...0.02) }
        angle += turn
        pos.x += cos(angle) * speed
        pos.y += sin(angle) * speed
        if pos.x < radius || pos.x > bounds.width - radius || pos.y < radius || pos.y > bounds.height - radius {
            angle += .pi * 0.6 + .random(in: 0...0.8)
            pos.x = min(max(pos.x, radius), bounds.width - radius)
            pos.y = min(max(pos.y, radius), bounds.height - radius)
        }
        let r = (radius + 6) * scale
        d.setBlendMode(.clear)
        d.fillEllipse(in: CGRect(x: pos.x * scale - r, y: pos.y * scale - r, width: r * 2, height: r * 2))
        d.setBlendMode(.normal)
        sprinkle(3)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        if let image = dust?.makeImage() { cg.draw(image, in: bounds) }
        cg.saveGState()
        cg.translateBy(x: pos.x, y: pos.y)
        cg.rotate(by: angle)
        // Side brushes
        for side: CGFloat in [-1, 1] {
            cg.saveGState()
            cg.translateBy(x: radius * 0.75, y: side * radius * 0.75)
            cg.rotate(by: CGFloat(time * 8) * side)
            cg.setStrokeColor(CGColor(gray: 0.8, alpha: 0.35))
            cg.setLineWidth(1.5)
            for i in 0..<3 {
                cg.rotate(by: .pi * 2 / 3 * CGFloat(i == 0 ? 0 : 1))
                cg.move(to: .zero)
                cg.addLine(to: CGPoint(x: 18, y: 0))
                cg.strokePath()
            }
            cg.restoreGState()
        }
        // Body, bumper, top button and status light
        let body = CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)
        cg.setFillColor(CGColor(srgbRed: 0.11, green: 0.11, blue: 0.13, alpha: 1))
        cg.fillEllipse(in: body)
        cg.setStrokeColor(CGColor(gray: 1, alpha: 0.28))
        cg.setLineWidth(3)
        cg.strokeEllipse(in: body)
        cg.setStrokeColor(CGColor(gray: 1, alpha: 0.14))
        cg.setLineWidth(4)
        cg.addArc(center: .zero, radius: radius - 6, startAngle: -.pi / 3, endAngle: .pi / 3, clockwise: false)
        cg.strokePath()
        cg.setFillColor(CGColor(gray: 1, alpha: 0.16))
        cg.fillEllipse(in: CGRect(x: -13, y: -13, width: 26, height: 26))
        let blink = time.truncatingRemainder(dividingBy: 1) < 0.5
        cg.setFillColor(CGColor(srgbRed: 0.35, green: 0.86, blue: 0.55, alpha: blink ? 0.85 : 0.3))
        cg.fillEllipse(in: CGRect(x: radius * 0.62, y: -4, width: 8, height: 8))
        cg.restoreGState()
    }
}

// MARK: - Buttons and settings

/// The menu bar panel's Cleaning Mode button.
struct CleaningModeRow: View {
    var body: some View {
        Button { CleaningMode.shared.start() } label: {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                VStack(alignment: .leading, spacing: 1) {
                    Text("Cleaning Mode").font(.callout.weight(.medium))
                    Text("Lock the keyboard and trackpad to wipe them").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct CleaningModeSettings: View {
    @AppStorage("cm.lockKeyboard") private var keyboard = true
    @AppStorage("cm.lockMouse") private var mouse = true
    @AppStorage("cm.lockTouchBar") private var touchBar = true
    @AppStorage("cm.screen") private var screen = "black"
    @AppStorage("cm.timer") private var timer = 300
    @AppStorage("cm.key1") private var key1 = 55
    @AppStorage("cm.key2") private var key2 = 54
    @AppStorage("cm.countdown") private var countdown = true
    @AppStorage("cm.animation") private var animation = "vacuum"

    var body: some View {
        Section {
            HStack {
                Spacer()
                Button("Start Cleaning Mode") { CleaningMode.shared.start() }
                    .controlSize(.large)
            }
            Toggle("Lock the keyboard", isOn: $keyboard)
            Toggle("Lock the trackpad and mouse", isOn: $mouse)
            Toggle("Lock the Touch Bar (it goes black)", isOn: $touchBar)
            Picker("Screen", selection: $screen) {
                Text("Black").tag("black")
                Text("White").tag("white")
                Text("Dimmed").tag("dim")
                Text("Unchanged").tag("none")
            }
            .pickerStyle(.segmented)
            Picker("Animation", selection: $animation) {
                Text("Robot vacuum").tag("vacuum")
                Text("None").tag("none")
            }
            .pickerStyle(.segmented)
            HStack {
                Text("Unlock by holding")
                Spacer()
                Picker("", selection: $key1) {
                    ForEach(Array(CleaningSettings.keys.enumerated()), id: \.offset) { Text($0.element.1).tag(Int($0.element.0)) }
                }
                .labelsHidden().fixedSize()
                Text("+")
                Picker("", selection: $key2) {
                    ForEach(Array(CleaningSettings.keys.enumerated()), id: \.offset) { Text($0.element.1).tag(Int($0.element.0)) }
                }
                .labelsHidden().fixedSize()
                Text("for 3 s")
            }
            Picker("Unlock by itself after", selection: $timer) {
                Text("1 min").tag(60)
                Text("2 min").tag(120)
                Text("5 min").tag(300)
                Text("10 min").tag(600)
            }
            .pickerStyle(.segmented)
            Toggle("3-2-1 countdown before locking", isOn: $countdown)
        } header: {
            Text("Cleaning Mode")
        } footer: {
            Text("Locks input so you can wipe your Mac without typing or clicking anything. It always unlocks by itself after the time above, and when your Mac sleeps or the lid closes. The power button and Touch ID still work. Needs Accessibility permission the first time.")
        }
        .onChange(of: key1) { if key1 == key2 { key2 = key1 == 54 ? 55 : 54 } }
        .onChange(of: key2) { if key2 == key1 { key1 = key2 == 55 ? 54 : 55 } }
    }
}
