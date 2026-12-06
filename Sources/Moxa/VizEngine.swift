import AppKit
import CoreAudio
import AudioToolbox
import AVFoundation
import Accelerate

// MARK: - Styles and settings

enum VizStyle: String, CaseIterable, Identifiable {
    case springBars, mirrorPulse, aurora, ferrofluid, mercury, lava, warp
    case ribbon, heatStrip, skyline, fountain, arc, liquid, bounce
    var id: String { rawValue }

    var title: String {
        switch self {
        case .springBars: return "Spring bars"
        case .mirrorPulse: return "Mirror pulse"
        case .aurora: return "Aurora"
        case .ferrofluid: return "Ferrofluid"
        case .mercury: return "Mercury"
        case .lava: return "Lava"
        case .warp: return "Warp"
        case .ribbon: return "Ribbon"
        case .heatStrip: return "Heat strip"
        case .skyline: return "Skyline"
        case .fountain: return "Fountain"
        case .arc: return "Arc"
        case .liquid: return "Liquid"
        case .bounce: return "Bounce"
        }
    }

    /// One line on what it looks like, shown under the style picker.
    var blurb: String {
        switch self {
        case .springBars: return "Bouncy bars with glowing caps and a reflection."
        case .mirrorPulse: return "Grows outward from the middle, bass at the centre."
        case .aurora: return "Layered ribbons of light."
        case .ferrofluid: return "Glossy black liquid that swells, with drops that fall back in."
        case .mercury: return "Liquid-metal beads that merge and split."
        case .lava: return "Warm blobs that rise, join and sink."
        case .warp: return "Stars that streak faster as the bass hits."
        case .ribbon: return "The real waveform, glowing, with trails."
        case .heatStrip: return "A scrolling picture of the sound."
        case .skyline: return "A city whose windows light up."
        case .fountain: return "Sparks thrown up by each note."
        case .arc: return "A crackling electric arc."
        case .liquid: return "A surface that sloshes and bubbles."
        case .bounce: return "Balls kicked up by the music."
        }
    }

    /// Which per-style settings apply.
    var usesBars: Bool { [.springBars, .mirrorPulse, .bounce].contains(self) }
    var countLabel: String { self == .bounce ? "Balls" : "Bars" }
    var usesGap: Bool { [.springBars, .mirrorPulse].contains(self) }
    var usesRounded: Bool { [.springBars, .mirrorPulse].contains(self) }
    var usesPeaks: Bool { self == .springBars }
    var amountLabel: String? {
        switch self {
        case .springBars: return "Bounciness"
        case .mirrorPulse: return "Glow"
        case .aurora: return "Ribbons"
        case .ferrofluid: return "Drops"
        case .mercury: return "Beads"
        case .lava: return "Blobs"
        case .warp: return "Stars"
        case .ribbon: return "Trail length"
        case .heatStrip: return "Scroll speed"
        case .skyline: return "Lit windows"
        case .fountain: return "Sparks"
        case .arc: return "Crackle"
        case .liquid: return "Slosh"
        case .bounce: return "Bounce height"
        }
    }
    var defaultBars: Int {
        switch self {
        case .springBars: return 64
        case .mirrorPulse: return 80
        case .bounce: return 40
        default: return 48
        }
    }
}

/// Visualizer settings (Settings ▸ Touch Bar, once the hidden checkbox is ticked).
enum VizSettings {
    private static let d = CachedDefaults()

    static let defaults: [String: Any] = [
        "viz.enabled": false, "viz.source": "system", "viz.style": "springBars", "viz.shuffle": "off",
        "viz.shuffleMinutes": 3, "viz.favorites": "", "viz.autoShow": false, "viz.strip": false,
        "viz.silent": "ripple", "viz.colors": "gradient", "viz.customHex": "E0243F",
        "viz.sensitivity": 1.0, "viz.autoLevel": true, "viz.priority": false, "viz.response": "normal", "viz.smoothing": 0.5, "viz.focus": "full", "viz.fps": 60, "viz.map": "fire",
    ]

    static var enabled: Bool { d.bool(forKey: "viz.enabled") }
    static var source: String { d.string(forKey: "viz.source") ?? "system" }
    static var style: VizStyle { VizStyle(rawValue: d.string(forKey: "viz.style") ?? "") ?? .springBars }
    static var shuffle: String { d.string(forKey: "viz.shuffle") ?? "off" }
    static var shuffleMinutes: Int { max(1, d.integer(forKey: "viz.shuffleMinutes")) }
    static var favorites: [VizStyle] { Custom.list("viz.favorites").compactMap { VizStyle(rawValue: $0) } }
    static var autoShow: Bool { d.bool(forKey: "viz.autoShow") }
    static var strip: Bool { d.bool(forKey: "viz.strip") }
    static var silent: String { d.string(forKey: "viz.silent") ?? "ripple" }
    static var colors: String { d.string(forKey: "viz.colors") ?? "gradient" }
    /// Use the Touch Bar theme's card colors while a Touch Bar theme is on.
    static var themed: Bool { d.bool(forKey: "viz.themed") }
    static var customColor: NSColor { NSColor(hex: d.string(forKey: "viz.customHex") ?? "") ?? Custom.accentNS }
    static var sensitivity: Double { max(0.2, d.double(forKey: "viz.sensitivity")) }
    static var smoothing: Double { d.double(forKey: "viz.smoothing") }
    /// Scales quiet and loud music to fill the visualizer either way.
    static var autoLevel: Bool { d.bool(forKey: "viz.autoLevel") }
    /// "calm", "normal" or "punchy".
    static var response: String { d.string(forKey: "viz.response") ?? "normal" }
    static var focus: String { d.string(forKey: "viz.focus") ?? "full" }
    static var fps: Int { d.integer(forKey: "viz.fps") >= 50 ? 60 : 30 }
    static var map: String { d.string(forKey: "viz.map") ?? "fire" }

    // Per-style settings, each remembered separately.
    static func bars(_ s: VizStyle) -> Int { (d.object(forKey: "viz.\(s.rawValue).bars") as? Int) ?? s.defaultBars }
    static func gap(_ s: VizStyle) -> Double { (d.object(forKey: "viz.\(s.rawValue).gap") as? Double) ?? 2 }
    static func rounded(_ s: VizStyle) -> Bool { (d.object(forKey: "viz.\(s.rawValue).rounded") as? Bool) ?? true }
    static func peaks(_ s: VizStyle) -> Bool { (d.object(forKey: "viz.\(s.rawValue).peaks") as? Bool) ?? true }
    static func amount(_ s: VizStyle) -> Double { (d.object(forKey: "viz.\(s.rawValue).amount") as? Double) ?? 0.5 }
}

// MARK: - Audio in

/// Collects the latest audio from whichever source is running. Fed on an audio thread,
/// read on the main thread.
final class AudioAnalyzer: @unchecked Sendable {
    static let size = 2048
    private let lock = NSLock()
    private var ring = [Float](repeating: 0, count: AudioAnalyzer.size)
    private var index = 0
    private var rate: Double = 48_000
    private var rmsL: Float = 0
    private var rmsR: Float = 0

    func feed(_ left: UnsafePointer<Float>, _ right: UnsafePointer<Float>, frames: Int, stride: Int, sampleRate: Double) {
        guard frames > 0 else { return }
        lock.lock()
        defer { lock.unlock() }
        rate = sampleRate
        var sl: Float = 0, sr: Float = 0
        for i in 0..<frames {
            let l = left[i * stride], r = right[i * stride]
            ring[index] = (l + r) * 0.5
            index = (index + 1) % AudioAnalyzer.size
            sl += l * l
            sr += r * r
        }
        rmsL = (sl / Float(frames)).squareRoot()
        rmsR = (sr / Float(frames)).squareRoot()
    }

    /// The last 2048 samples (oldest first), sample rate and left/right loudness.
    func snapshot() -> (samples: [Float], rate: Double, left: Float, right: Float) {
        lock.lock()
        defer { lock.unlock() }
        let ordered = Array(ring[index...] + ring[..<index])
        return (ordered, rate, rmsL, rmsR)
    }

    func clear() {
        lock.lock()
        ring = [Float](repeating: 0, count: AudioAnalyzer.size)
        rmsL = 0
        rmsR = 0
        lock.unlock()
    }
}

/// Listens to everything the Mac plays, using a Core Audio tap (macOS 14.2+). Nothing is
/// recorded; samples only pass through the analyzer.
final class SystemAudioTap {
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "moxa.visualizer.audio", qos: .userInteractive)

    func start(_ analyzer: AudioAnalyzer) -> Bool {
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        description.uuid = UUID()
        description.muteBehavior = .unmuted
        description.isPrivate = true
        description.name = "Moxa Visualizer"
        var tap = AudioObjectID(kAudioObjectUnknown)
        guard AudioHardwareCreateProcessTap(description, &tap) == noErr else { return false }
        tapID = tap

        guard let outputUID = SystemAudioTap.defaultOutputUID() else { stop(); return false }
        let config: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Moxa Visualizer",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true,
                                               kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        var aggregate = AudioObjectID(kAudioObjectUnknown)
        guard AudioHardwareCreateAggregateDevice(config as CFDictionary, &aggregate) == noErr else { stop(); return false }
        aggregateID = aggregate

        // The tap's sample rate.
        var address = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &format)
        let rate = format.mSampleRate > 0 ? format.mSampleRate : 48_000

        var proc: AudioDeviceIOProcID?
        let status = AudioDeviceCreateIOProcIDWithBlock(&proc, aggregate, queue) { _, input, _, _, _ in
            let list = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            guard list.count > 0, let first = list[0].mData else { return }
            if list.count >= 2, let second = list[1].mData {
                let frames = Int(list[0].mDataByteSize) / MemoryLayout<Float>.size
                analyzer.feed(first.assumingMemoryBound(to: Float.self), second.assumingMemoryBound(to: Float.self),
                              frames: frames, stride: 1, sampleRate: rate)
            } else {
                let channels = Int(max(list[0].mNumberChannels, 1))
                let frames = Int(list[0].mDataByteSize) / MemoryLayout<Float>.size / channels
                let samples = first.assumingMemoryBound(to: Float.self)
                analyzer.feed(samples, channels > 1 ? samples + 1 : samples, frames: frames, stride: channels, sampleRate: rate)
            }
        }
        guard status == noErr, let proc else { stop(); return false }
        procID = proc
        guard AudioDeviceStart(aggregate, proc) == noErr else { stop(); return false }
        return true
    }

    func stop() {
        if aggregateID != kAudioObjectUnknown {
            if let procID {
                AudioDeviceStop(aggregateID, procID)
                AudioDeviceDestroyIOProcID(aggregateID, procID)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        procID = nil
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        tapID = AudioObjectID(kAudioObjectUnknown)
    }

    static func defaultOutputUID() -> String? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultSystemOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr
        else { return nil }
        address.mSelector = kAudioDevicePropertyDeviceUID
        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &uid) == noErr, let uid else { return nil }
        return uid.takeRetainedValue() as String
    }
}

/// Microphone mode: reacts to sound around the Mac.
final class MicCapture {
    private let engine = AVAudioEngine()

    func start(_ analyzer: AudioAnalyzer) -> Bool {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { return false }
        let rate = format.sampleRate
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            guard let data = buffer.floatChannelData else { return }
            let left = data[0]
            let right = buffer.format.channelCount > 1 ? data[1] : data[0]
            analyzer.feed(left, right, frames: Int(buffer.frameLength), stride: 1, sampleRate: rate)
        }
        do {
            try engine.start()
            return true
        } catch {
            input.removeTap(onBus: 0)
            return false
        }
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }
}

// MARK: - Analysis

/// 2048-point spectrum with a Hann window.
final class SpectrumFFT {
    let n = AudioAnalyzer.size
    private let log2n = vDSP_Length(11)
    private let setup: FFTSetup
    private var window: [Float]

    init() {
        setup = vDSP_create_fftsetup(vDSP_Length(11), FFTRadix(kFFTRadix2))!
        window = [Float](repeating: 0, count: AudioAnalyzer.size)
        vDSP_hann_window(&window, vDSP_Length(AudioAnalyzer.size), Int32(vDSP_HANN_NORM))
    }

    func magnitudes(_ samples: [Float]) -> [Float] {
        var windowed = [Float](repeating: 0, count: n)
        vDSP_vmul(samples, 1, window, 1, &windowed, 1, vDSP_Length(n))
        var real = [Float](repeating: 0, count: n / 2)
        var imag = [Float](repeating: 0, count: n / 2)
        var mags = [Float](repeating: 0, count: n / 2)
        let half = n / 2, log2n = self.log2n, setup = self.setup
        real.withUnsafeMutableBufferPointer { rp in
            imag.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                windowed.withUnsafeBufferPointer { wp in
                    wp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: half) {
                        vDSP_ctoz($0, 2, &split, 1, vDSP_Length(half))
                    }
                }
                vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvabs(&split, 1, &mags, 1, vDSP_Length(half))
            }
        }
        let scale = 1 / Float(n)
        return mags.map { $0 * scale }
    }
}

/// One frame of everything the styles draw from.
struct VizFrame {
    var bands: [Float] = []        // 0…1 per band, low to high
    var peaks: [Float] = []        // slowly falling peak per band
    var leftBands: [Float] = []
    var rightBands: [Float] = []
    var wave: [Float] = []         // -1…1, recent waveform
    var left: Float = 0            // 0…1 loudness
    var right: Float = 0
    var bass: Float = 0
    var beat = false
    var silent = true
    var time: Double = 0
}

// MARK: - Engine

/// Runs audio capture only while something needs it (the Visualizer tab, auto-show or the
/// Control Strip mini visualizer), and turns audio into frames for the Touch Bar.
@MainActor final class VizEngine {
    static let shared = VizEngine()

    let analyzer = AudioAnalyzer()
    private let fft = SpectrumFFT()
    private var users = 0
    private var tap: SystemAudioTap?
    private var mic: MicCapture?
    private(set) var captureFailed = false
    /// Touch Bar visualizers on screen right now.
    var viewsShowing = 0
    /// While the visualizer shows, window graphs skip their sliding so it stays smooth.
    var hasPriority: Bool { viewsShowing > 0 && UserDefaults.standard.bool(forKey: "viz.priority") }

    /// Smoothing for each band count in use (the Touch Bar and the Control Strip ask for
    /// different counts; sharing one state made each reset the other every frame).
    private struct BandState {
        var smooth: [Float]
        var peaks: [Float]
        var prev: [Float]
        var used: Double
        var seenBeat: Int
    }
    private var states: [Int: BandState] = [:]
    private var levelPeak: Float = 0.6
    private var fluxAverage: Float = 0
    private var beatCount = 0
    private var smooth: [Float] = []
    private var peakValues: [Float] = []
    private var bassAverage: Float = 0
    private var lastBeat: Double = 0
    private var silentSince: Double?
    private var loudSince: Double?
    private var newSong = false
    private var shuffled: VizStyle?
    private var lastShuffle = Date()

    // Background duties
    private var heartbeat: Timer?
    private var stripTimer: Timer?
    private var holding = false
    private var autoSwitched = false
    private var previousTab = "all"

    /// The style to draw now (with Shuffle, the current pick).
    var style: VizStyle { VizSettings.shuffle == "off" ? VizSettings.style : (shuffled ?? VizSettings.style) }

    var isSilent: Bool { silentSince.map { CFAbsoluteTimeGetCurrent() - $0 > 1.5 } ?? (loudSince == nil) }

    // MARK: Capture

    private var pendingStop: DispatchWorkItem?

    func acquire() {
        pendingStop?.cancel()
        pendingStop = nil
        users += 1
        if users == 1 && tap == nil && mic == nil { startCapture() }
    }

    /// Stops listening two seconds after the last visualizer goes away. When the Touch Bar is
    /// rebuilt, the old visualizer lets go and a new one takes over a moment later; stopping
    /// at once meant restarting audio capture each time, which froze it for about a second.
    func release() {
        users = max(0, users - 1)
        guard users == 0 else { return }
        pendingStop?.cancel()
        let work = DispatchWorkItem {
            MainActor.assumeIsolated {
                let engine = VizEngine.shared
                if engine.users == 0 { engine.stopCapture() }
            }
        }
        pendingStop = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    /// After switching between system audio and the microphone.
    func restartCapture() {
        guard users > 0 else { return }
        stopCapture()
        startCapture()
    }

    private var starting = false

    /// Starts listening in the background. Setting up audio capture can take macOS several
    /// seconds; on the main thread that froze the whole app (3.6 s in one freeze report).
    private func startCapture() {
        guard !starting else { return }
        starting = true
        analyzer.clear()
        let analyzer = self.analyzer
        let useMic = VizSettings.source == "mic"
        DispatchQueue.global(qos: .userInitiated).async {
            let newMic = useMic ? MicCapture() : nil
            let newTap = useMic ? nil : SystemAudioTap()
            let ok = useMic ? (newMic?.start(analyzer) ?? false) : (newTap?.start(analyzer) ?? false)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let engine = VizEngine.shared
                    engine.starting = false
                    if ok, engine.users > 0, engine.tap == nil, engine.mic == nil {
                        engine.tap = newTap
                        engine.mic = newMic
                        engine.captureFailed = false
                    } else {
                        // Not needed any more (or it failed): let go of it, also in the background.
                        if engine.users > 0 { engine.captureFailed = !ok }
                        DispatchQueue.global(qos: .utility).async {
                            newTap?.stop()
                            newMic?.stop()
                        }
                    }
                }
            }
        }
    }

    /// Stops listening. Tearing audio capture down is slow too, so that also happens in the background.
    private func stopCapture() {
        let oldTap = tap, oldMic = mic
        tap = nil
        mic = nil
        analyzer.clear()
        DispatchQueue.global(qos: .utility).async {
            oldTap?.stop()
            oldMic?.stop()
        }
    }

    // MARK: Frames

    func frame(bands count: Int) -> VizFrame {
        let now = CFAbsoluteTimeGetCurrent()
        let snap = analyzer.snapshot()
        var f = VizFrame()
        f.time = now
        let sensitivity = Float(VizSettings.sensitivity)

        // Silence and song changes (a gap of silence between sounds).
        let loudness = (snap.left + snap.right) / 2
        if loudness < 0.0008 {
            if silentSince == nil { silentSince = now }
            loudSince = nil
        } else {
            if let s = silentSince, now - s > 2 { newSong = true }
            silentSince = nil
            if loudSince == nil { loudSince = now }
        }
        f.silent = isSilent

        // Spectrum into bands.
        let n = max(4, min(count, 128))
        let mags = fft.magnitudes(snap.samples)
        let (lo, hi): (Double, Double) = VizSettings.focus == "bass" ? (30, 400)
            : VizSettings.focus == "vocals" ? (200, 8_000) : (35, 16_000)
        let binHz = snap.rate / Double(fft.n)
        // How fast bars rise and fall: rises are quick, falls follow Smoothing.
        var decay = Float(0.55 + 0.4 * VizSettings.smoothing)
        let attack: Float
        switch VizSettings.response {
        case "calm":
            attack = 0.45
            decay = min(0.96, decay + 0.08)
        case "punchy":
            attack = 1
            decay *= 0.85
        default:
            attack = 0.75
        }
        var pre = [Float](repeating: 0, count: n)
        for b in 0..<n {
            let f0 = lo * pow(hi / lo, Double(b) / Double(n))
            let f1 = lo * pow(hi / lo, Double(b + 1) / Double(n))
            let i0 = min(max(Int(f0 / binHz), 1), mags.count - 1)
            let i1 = min(max(Int(f1 / binHz), i0 + 1), mags.count)
            var m: Float = 0
            for i in i0..<i1 { m = max(m, mags[i]) }
            let db = 20 * log10(m + 1e-7)
            let tilt = Float(b) / Float(n) * 8          // highs are naturally quieter
            pre[b] = max(0, (db + tilt + 72) / 60)
        }
        // Auto level: follow how loud the music has been lately, so the loud parts reach near
        // the top at any volume. It adapts over a few seconds and never boosts near-silence.
        var gain: Float = 1
        if VizSettings.autoLevel {
            if loudness >= 0.0008 { levelPeak = max(pre.max() ?? 0, levelPeak * 0.997) }
            levelPeak = max(levelPeak, 0.22)
            gain = 0.92 / levelPeak
        }
        var raw = [Float](repeating: 0, count: n)
        for b in 0..<n { raw[b] = min(max(pre[b] * gain * sensitivity, 0), 1) }

        // This band count's own smoothing.
        states = states.filter { now - $0.value.used < 1 || $0.key == n }
        var st = states[n] ?? BandState(smooth: [Float](repeating: 0, count: n), peaks: [Float](repeating: 0, count: n),
                                        prev: [Float](repeating: 0, count: n), used: now, seenBeat: beatCount)
        for b in 0..<n {
            let v = raw[b]
            st.smooth[b] = v > st.smooth[b] ? st.smooth[b] + (v - st.smooth[b]) * attack : st.smooth[b] * decay + v * (1 - decay)
            st.peaks[b] = max(st.peaks[b] - 0.012, st.smooth[b])
        }
        // Beats: a sudden rise across the low and middle notes, compared with the recent
        // average. Only the most detailed visualizer showing does this, and every visualizer
        // showing gets each beat exactly once.
        if n >= (states.keys.max() ?? n) {
            let lowMid = max(1, n * 2 / 5)
            var flux: Float = 0
            for b in 0..<lowMid { flux += max(0, raw[b] - st.prev[b]) }
            flux /= Float(lowMid)
            if flux > fluxAverage * 1.5 + 0.02 && flux > 0.04 && now - lastBeat > 0.15 {
                beatCount += 1
                lastBeat = now
            }
            fluxAverage = fluxAverage * 0.92 + flux * 0.08
        }
        st.prev = raw
        st.used = now
        f.beat = st.seenBeat != beatCount
        st.seenBeat = beatCount
        states[n] = st
        smooth = st.smooth
        f.bands = st.smooth
        f.peaks = st.peaks

        // Loudness per side (for stereo styles and VU meters).
        func level(_ rms: Float) -> Float { min(max((20 * log10(rms + 1e-7) + 50) / 50 * sensitivity, 0), 1) }
        f.left = level(snap.left)
        f.right = level(snap.right)
        let mean = max((f.left + f.right) / 2, 0.001)
        f.leftBands = st.smooth.map { min($0 * f.left / mean, 1) }
        f.rightBands = st.smooth.map { min($0 * f.right / mean, 1) }

        let bassCount = max(1, n / 6)
        f.bass = st.smooth.prefix(bassCount).reduce(0, +) / Float(bassCount)
        bassAverage = bassAverage * 0.95 + f.bass * 0.05

        // Recent waveform, 256 points.
        let recent = snap.samples.suffix(512)
        var wave: [Float] = []
        wave.reserveCapacity(256)
        var i = recent.startIndex
        while i < recent.endIndex {
            wave.append(min(max(recent[i] * 3 * sensitivity, -1), 1))
            i = recent.index(i, offsetBy: 2, limitedBy: recent.endIndex) ?? recent.endIndex
        }
        f.wave = wave

        updateShuffle()
        return f
    }

    private func updateShuffle() {
        switch VizSettings.shuffle {
        case "song":
            if newSong || shuffled == nil { pickStyle() }
        case "minutes":
            if shuffled == nil || Date().timeIntervalSince(lastShuffle) > Double(VizSettings.shuffleMinutes * 60) { pickStyle() }
        default:
            shuffled = nil
        }
        newSong = false
    }

    private func pickStyle() {
        let pool = VizSettings.favorites.isEmpty ? VizStyle.allCases : VizSettings.favorites
        shuffled = pool.filter { $0 != shuffled }.randomElement() ?? pool.first
        lastShuffle = Date()
    }

    // MARK: Auto-show and the Control Strip mini visualizer

    func startHeartbeat() {
        guard heartbeat == nil else { return }
        heartbeat = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { VizEngine.shared.beat() }
        }
    }

    private func beat() {
        let controller = TouchBarController.shared
        let wantsBackground = VizSettings.enabled
            && (VizSettings.strip || (VizSettings.autoShow && controller.isBarOpen))
        if wantsBackground != holding {
            holding = wantsBackground
            holding ? acquire() : release()
        }

        // Control Strip mini visualizer, about 20 times a second while sound plays.
        let wantsStrip = VizSettings.enabled && VizSettings.strip
        if wantsStrip && stripTimer == nil {
            stripTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
                MainActor.assumeIsolated { VizEngine.shared.drawStrip() }
            }
        } else if !wantsStrip, let t = stripTimer {
            t.invalidate()
            stripTimer = nil
            controller.setStripOverride(nil)
        }

        // Auto-show: switch to the Visualizer tab when music starts, back when it stops.
        guard VizSettings.enabled, VizSettings.autoShow, controller.isBarOpen else { autoSwitched = false; return }
        let now = CFAbsoluteTimeGetCurrent()
        if !autoSwitched, controller.currentTabKey != "viz", let loud = loudSince, now - loud > 2 {
            previousTab = controller.currentTabKey
            autoSwitched = true
            controller.show(tabKey: "viz")
        } else if autoSwitched, let quiet = silentSince, now - quiet > 8 {
            autoSwitched = false
            if controller.currentTabKey == "viz" { controller.show(tabKey: previousTab) }
        }
    }

    private func drawStrip() {
        let f = frame(bands: 12)
        guard !f.silent else {
            TouchBarController.shared.setStripOverride(nil)
            return
        }
        let size = NSSize(width: 64, height: 26)
        let image = NSImage(size: size, flipped: false) { rect in
            let n = f.bands.count, gap: CGFloat = 2
            let w = (rect.width - gap * CGFloat(n - 1)) / CGFloat(n)
            for (i, v) in f.bands.enumerated() {
                let h = max(2, rect.height * CGFloat(v))
                VizColors.color(i, n, v).setFill()
                NSBezierPath(roundedRect: NSRect(x: CGFloat(i) * (w + gap), y: 0, width: w, height: h),
                             xRadius: 1.5, yRadius: 1.5).fill()
            }
            return true
        }
        TouchBarController.shared.setStripOverride(image)
    }
}

/// Visualizer colors.
enum VizColors {
    nonisolated(unsafe) private static var accentKept: (color: NSColor, at: CFAbsoluteTime)?

    /// The accent color, worked out at most twice a second (it's asked for once per bar).
    static var accent: NSColor {
        let now = CFAbsoluteTimeGetCurrent()
        if let kept = accentKept, now - kept.at < 0.5 { return kept.color }
        let color = Custom.accentNS
        accentKept = (color, now)
        return color
    }

    nonisolated(unsafe) private static var paletteKept: (colors: [NSColor], at: CFAbsoluteTime)?

    /// The theme's card colors, worked out at most twice a second.
    private static var palette: [NSColor]? {
        guard VizSettings.themed, TBTheme.active else { return nil }
        let now = CFAbsoluteTimeGetCurrent()
        if let kept = paletteKept, now - kept.at < 0.5 { return kept.colors }
        let colors = ["cpu", "gpu", "mem", "net", "disk", "fan"].map { TBTheme.statColor($0) }
        paletteKept = (colors, now)
        return colors
    }

    static func color(_ i: Int, _ n: Int, _ v: Float) -> NSColor {
        if let palette, !palette.isEmpty {
            // Bars sweep through the theme's card colors, brightening as they get louder.
            let c = palette[min(palette.count - 1, i * palette.count / max(n, 1))]
            return c.blended(withFraction: CGFloat(v) * 0.45, of: .white) ?? c
        }
        let accent = VizColors.accent
        switch VizSettings.colors {
        case "rainbow": return NSColor(hue: CGFloat(i) / CGFloat(max(n, 1)) * 0.85, saturation: 0.75, brightness: 1, alpha: 1)
        case "vu":
            return v > 0.85 ? NSColor(srgbRed: 1, green: 0.27, blue: 0.23, alpha: 1)
                : v > 0.6 ? NSColor(srgbRed: 1, green: 0.84, blue: 0.04, alpha: 1)
                : NSColor(srgbRed: 0.19, green: 0.82, blue: 0.35, alpha: 1)
        case "custom": return VizSettings.customColor
        case "accent": return accent
        default: return accent.blended(withFraction: CGFloat(v) * 0.7, of: .white) ?? accent
        }
    }

    /// Spectrogram heat maps.
    static func heat(_ v: Float) -> NSColor {
        let x = CGFloat(min(max(v, 0), 1))
        switch VizSettings.map {
        case "ice": return NSColor(srgbRed: x * 0.6, green: 0.3 + x * 0.6, blue: 0.5 + x * 0.5, alpha: 0.15 + x * 0.85)
        case "accent": return Custom.accentNS.withAlphaComponent(0.1 + x * 0.9)
        default: return NSColor(srgbRed: min(1, x * 2), green: max(0, x * 1.6 - 0.5), blue: max(0, x * 2 - 1.6), alpha: 0.15 + x * 0.85)
        }
    }
}


/// Remembers preferences for half a second. Drawing code asks for the same settings many
/// times a frame; this makes each of those a quick lookup instead of a real preferences read.
/// A changed setting is picked up within half a second.
final class CachedDefaults: @unchecked Sendable {
    private var values: [String: Any] = [:]
    private var missing: Set<String> = []
    private var stamp: CFAbsoluteTime = 0

    private func value(_ key: String) -> Any? {
        let now = CFAbsoluteTimeGetCurrent()
        if now - stamp > 0.5 {
            values.removeAll(keepingCapacity: true)
            missing.removeAll(keepingCapacity: true)
            stamp = now
        }
        if let v = values[key] { return v }
        if missing.contains(key) { return nil }
        if let v = UserDefaults.standard.object(forKey: key) {
            values[key] = v
            return v
        }
        missing.insert(key)
        return nil
    }

    func object(forKey key: String) -> Any? { value(key) }
    func string(forKey key: String) -> String? { value(key) as? String }
    func bool(forKey key: String) -> Bool { (value(key) as? NSNumber)?.boolValue ?? false }
    func double(forKey key: String) -> Double { (value(key) as? NSNumber)?.doubleValue ?? 0 }
    func integer(forKey key: String) -> Int { (value(key) as? NSNumber)?.intValue ?? 0 }
}
