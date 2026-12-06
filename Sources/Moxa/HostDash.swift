import SwiftUI
import AppKit

/// One stat on the Host dashboard.
struct HostMetricInfo: Identifiable {
    var id: String { key }
    let key: String
    let title: String
    let short: String          // Touch Bar / menu bar label
    let detail: String         // plain-English description
    let rgb: (Double, Double, Double)
    let isStream: Bool         // only exists while streaming
}

/// What's being streamed right now.
struct StreamInfo {
    var app: String
    var client: String
    var codec: String
    var width: Int
    var height: Int
    var hdr: Bool
    var targetFPS: Double?
    var requestedMbps: Double?
    var encoderMbps: Double?
    var uptime: Double
    var paused: Bool
}

/// Reads Vibepollo's admin API with a read-only token, exactly like its Statistics page:
/// /api/host/stats, /api/history/sessions/active, /api/rtsp/sessions, /api/session/status
/// and /api/host/info. Readings of -1 mean "not reported" and are left out, so their
/// cards stay hidden.
@MainActor final class HostDash: ObservableObject {
    static let shared = HostDash()

    nonisolated static let metrics: [HostMetricInfo] = [
        HostMetricInfo(key: "enc", title: "Encode Latency", short: "ENC",
                       detail: "How long the host's GPU spends encoding each frame. Lower is snappier.",
                       rgb: (0.40, 0.76, 1.00), isStream: true),
        HostMetricInfo(key: "thr", title: "Network Throughput", short: "MBPS",
                       detail: "Video and audio actually being sent to your Mac, in megabits per second.",
                       rgb: (0.35, 0.86, 0.62), isStream: true),
        HostMetricInfo(key: "qual", title: "Connection Quality", short: "LOSS",
                       detail: "Packet losses, full-frame requests and frame fix-ups reported during the stream. 0 is perfect.",
                       rgb: (0.98, 0.76, 0.30), isStream: true),
        HostMetricInfo(key: "fps", title: "Actual Frame Rate", short: "FPS",
                       detail: "Frames per second actually sent to your Mac, compared with the target.",
                       rgb: (0.72, 0.56, 1.00), isStream: true),
        HostMetricInfo(key: "pace", title: "Frame Pacing", short: "PACE",
                       detail: "How unevenly frames are spaced. Closer to 0 ms feels smoother.",
                       rgb: (1.00, 0.55, 0.62), isStream: true),
        HostMetricInfo(key: "cpu", title: "CPU", short: "HCPU",
                       detail: "The host's processor load.", rgb: (0.40, 0.76, 1.00), isStream: false),
        HostMetricInfo(key: "gpu", title: "GPU", short: "HGPU",
                       detail: "The host's graphics card load.", rgb: (0.35, 0.86, 0.62), isStream: false),
        HostMetricInfo(key: "genc", title: "Encoder", short: "HENC",
                       detail: "How busy the host's video encoder is.", rgb: (0.30, 0.85, 0.85), isStream: false),
        HostMetricInfo(key: "ram", title: "RAM", short: "HRAM",
                       detail: "The host's memory in use.", rgb: (0.98, 0.76, 0.30), isStream: false),
        HostMetricInfo(key: "vram", title: "VRAM", short: "VRAM",
                       detail: "The host's graphics memory in use.", rgb: (0.72, 0.56, 1.00), isStream: false),
        HostMetricInfo(key: "gtemp", title: "GPU Temperature", short: "GTMP",
                       detail: "How hot the host's graphics card is.", rgb: (1.00, 0.52, 0.35), isStream: false),
        HostMetricInfo(key: "ctemp", title: "CPU Temperature", short: "CTMP",
                       detail: "How hot the host's processor is.", rgb: (1.00, 0.52, 0.35), isStream: false),
        HostMetricInfo(key: "rx", title: "Download (RX)", short: "RX",
                       detail: "Data the host is receiving, in megabits per second.", rgb: (0.35, 0.86, 0.62), isStream: false),
        HostMetricInfo(key: "tx", title: "Upload (TX)", short: "TX",
                       detail: "Data the host is sending, in megabits per second.", rgb: (0.40, 0.76, 1.00), isStream: false),
    ]

    nonisolated static let defaultCards = "enc,thr,qual,fps,cpu,gpu,ram,vram,rx,tx,gtemp,pace,genc,ctemp"

    /// Choices for Touch Bar, menu bar and Control Strip lists ("vp." keeps them apart from
    /// this Mac's own stats).
    nonisolated static let barChoices: [CustomChoice] = metrics.map {
        CustomChoice(key: "vp." + $0.key, title: "Host: " + $0.title)
    }

    nonisolated static func info(_ key: String) -> HostMetricInfo {
        metrics.first { $0.key == key } ?? metrics[0]
    }

    @Published private(set) var current: [String: Double] = [:]
    @Published private(set) var series: [String: [Double]] = [:]
    @Published private(set) var stream: StreamInfo?
    @Published private(set) var status = "Off"
    @Published private(set) var cpuModel = ""
    @Published private(set) var gpuModel = ""
    @Published private(set) var ramTotal: Double?
    @Published private(set) var vramTotal: Double?
    /// True when Moxa saw this stream begin, so graphs can mark "stream started".
    @Published private(set) var sawStart = false

    /// The graph scale actually shown per stat: jumps up to fit a new peak at once,
    /// eases back down slowly, and always lands on a round number.
    private var shownScale: [String: Double] = [:]
    /// Screens showing host stats right now (the Host and Network tabs).
    var viewers = 0

    private var sessionID: String?
    private var lastEvents: Double?
    private var totals: (bytes: Double, frames: Double, uptime: Double)?
    private var vramUsedBytes: Double?
    private var timer: Timer?
    private var busy = false
    private var tick = 0
    private let session = URLSession(configuration: .ephemeral, delegate: PinningDelegate(), delegateQueue: nil)

    /// Failed attempts in a row; retries back off from 3 s to 15 s.
    private(set) var failures = 0
    private var nextPoll = Date.distantPast
    @Published private(set) var lastTried: Date?

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated {
                let dash = HostDash.shared
                dash.tick += 1
                if Date() >= dash.nextPoll { dash.poll() }
            }
        }
        poll()
    }

    /// When to try next: the normal rhythm while connected (full speed while host stats are
    /// on screen, every 10 s otherwise), quick retries backing off from 3 s to 15 s while down.
    private func schedule() {
        let seconds: Int
        if status == "Connected" {
            seconds = needsFast ? NetSettings.hostInterval : max(10, NetSettings.hostInterval)
        } else if ["Off", "No host set", "Add an API token"].contains(status) {
            seconds = 5
        } else {
            seconds = [3, 3, 5, 5, 10][min(failures, 4)] + (failures > 4 ? 5 : 0)
        }
        nextPoll = Date().addingTimeInterval(Double(seconds))
    }

    private var reconnectPending = false
    private var tokenCache: (value: String?, at: Date)?

    /// The API token, re-read from the Keychain at most once a minute (the Keychain can be
    /// slow to answer, and this used to be asked on the main thread every couple of seconds).
    var savedToken: String? {
        if tokenCache == nil || Date().timeIntervalSince(tokenCache?.at ?? .distantPast) > 60 { refreshToken() }
        return tokenCache?.value
    }

    private var tokenLoading = false

    /// Reads the token off the main thread. The first read after a rebuild can take
    /// seconds; done on the main thread it froze Moxa for that long at launch.
    private func refreshToken() {
        guard !tokenLoading else { return }
        tokenLoading = true
        Task.detached(priority: .utility) {
            let value = Keychain.get("vibepollo.token")
            await MainActor.run {
                let dash = HostDash.shared
                dash.tokenLoading = false
                let first = dash.tokenCache == nil
                dash.tokenCache = (value, Date())
                if first { dash.nextPoll = .distantPast }     // now there's a token to try
            }
        }
    }

    /// A fresh start: refetch host info and poll right away. Used when Vibepollo reappears
    /// (announces itself, or answers pings again) and by the Reconnect button. The network
    /// connection is never closed here: a fetch in progress finishes first, then this runs.
    /// Call after the token is saved or removed in Settings.
    func tokenChanged(_ value: String?) { tokenCache = (value, Date()) }

    func reconnect() {
        tokenCache = nil
        cpuModel = ""
        failures = 0
        nextPoll = .distantPast
        if busy {
            reconnectPending = true
        } else {
            poll()
        }
    }

    /// A plain-language reason for the Host tab while not connected.
    var problem: String? {
        switch status {
        case "Connected", "Off": return nil
        case "No host set": return "No host yet. Add your PC's address in Settings ▸ Network, or start Vibepollo so Moxa can find it."
        case "Add an API token": return "Add your Vibepollo API token in Settings ▸ Network."
        case "Certificate changed":
            return "Your PC answered with a different security certificate than the one Moxa saved. That's normal after reinstalling or resetting Vibepollo. If that's what happened, trust the new one."
        case "Not reachable": return "Can't reach your PC. Is it awake, and is Vibepollo running? Moxa keeps trying."
        case "Realtime stats off": return "Vibepollo answered, but its realtime stats look turned off (realtime_stats_enabled)."
        default:
            return status.hasPrefix("Token rejected")
                ? "Vibepollo rejected the token. Check it allows GET for /api/host/stats, /api/host/info, /api/session/status, /api/rtsp/sessions and /api/history/sessions/active."
                : "Vibepollo answered with \(status.lowercased()). Moxa keeps trying."
        }
    }

    /// True while host stats are on screen: the Host or Network tab, the Touch Bar, or a
    /// host stat in the menu bar or on the Control Strip button.
    var needsFast: Bool {
        viewers > 0 || TouchBarController.shared.isBarOpen
            || Custom.list("mbItems").contains { $0.hasPrefix("vp.") }
            || Custom.list("stripStats").contains { $0.hasPrefix("vp.") }
    }

    /// Values for the Network tab's Host card.
    var hostSample: HostSample? {
        guard status == "Connected" else { return nil }
        return HostSample(cpu: current["cpu"], cpuTemp: current["ctemp"], gpu: current["gpu"],
                          gpuTemp: current["gtemp"], encoder: current["genc"],
                          vramUsedMB: vramUsedBytes.map { $0 / 1_048_576 }, vramPercent: current["vram"])
    }

    func available(_ key: String) -> Bool { current[key] != nil }

    // MARK: Polling

    private func poll() {
        guard NetSettings.vibepolloOn else { status = "Off"; reset(); schedule(); return }
        let address = NetSettings.hostAddress
        guard !address.isEmpty else { status = "No host set"; schedule(); return }
        if tokenCache == nil {
            // Not read yet: ask for it and come back in a moment.
            refreshToken()
            nextPoll = Date().addingTimeInterval(1)
            return
        }
        guard let token = savedToken, !token.isEmpty else { status = "Add an API token"; schedule(); return }
        guard !busy else { return }
        busy = true
        lastTried = Date()
        let base = "https://\(address):\(HostPorts.web)"
        let session = self.session
        let needInfo = cpuModel.isEmpty || tick % 60 == 0
        Task {
            async let hostStats = HostDash.get(session, base + "/api/host/stats", token)
            async let history = HostDash.get(session, base + "/api/history/sessions/active", token)
            async let rtsp = HostDash.get(session, base + "/api/rtsp/sessions", token)
            async let state = HostDash.get(session, base + "/api/session/status", token)
            var info: (Any?, Int) = (nil, 200)
            if needInfo { info = await HostDash.get(session, base + "/api/host/info", token) }
            let (a, b, c, d) = await (hostStats, history, rtsp, state)
            apply(host: a, history: b, rtsp: c, state: d, info: info)
            busy = false
            if reconnectPending {
                reconnectPending = false
                poll()
            } else {
                schedule()
            }
        }
    }

    nonisolated static func get(_ session: URLSession, _ url: String, _ token: String) async -> (Any?, Int) {
        guard let u = URL(string: url) else { return (nil, 0) }
        var request = URLRequest(url: u, timeoutInterval: 3)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        do {
            let (data, response) = try await session.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            return (code == 200 ? try? JSONSerialization.jsonObject(with: data) : nil, code)
        } catch {
            return (nil, 0)
        }
    }

    /// A number from the JSON, or nil when missing or reported as "not available" (-1).
    private func num(_ dict: [String: Any]?, _ key: String) -> Double? {
        guard let v = (dict?[key] as? NSNumber)?.doubleValue, v >= 0 else { return nil }
        return v
    }

    private func apply(host: (Any?, Int), history: (Any?, Int), rtsp: (Any?, Int), state: (Any?, Int), info: (Any?, Int)) {
        Perf.mark("host stats")
        defer { Perf.done() }
        let codes = [host.1, history.1, rtsp.1, state.1]
        if codes.contains(401) || codes.contains(403) {
            status = "Token rejected (check its paths)"
        } else if host.1 == 0 {
            status = UserDefaults.standard.string(forKey: "host.pinMismatch") == NetSettings.hostAddress
                ? "Certificate changed" : "Not reachable"
        } else if host.1 != 200 {
            status = "Error \(host.1)"
        } else if let h = host.0 as? [String: Any], h.isEmpty {
            status = "Realtime stats off"
        } else {
            status = "Connected"
        }
        if status == "Connected" {
            failures = 0
        } else {
            // Don't show the last readings as if they were live.
            failures += 1
            current = [:]
            stream = nil
            sessionID = nil
            lastEvents = nil
            totals = nil
            return
        }

        if let i = info.0 as? [String: Any] {
            cpuModel = (i["cpu_model"] as? String) ?? cpuModel
            gpuModel = (i["gpu_model"] as? String) ?? gpuModel
            ramTotal = num(i, "ram_total_bytes") ?? ramTotal
            vramTotal = num(i, "vram_total_bytes") ?? vramTotal
        }

        var now: [String: Double] = [:]
        let h = host.0 as? [String: Any]
        now["cpu"] = num(h, "cpu_percent")
        now["gpu"] = num(h, "gpu_percent")
        now["genc"] = num(h, "gpu_encoder_percent")
        now["ram"] = num(h, "ram_percent")
        now["vram"] = num(h, "vram_percent")
        now["gtemp"] = num(h, "gpu_temp_c")
        now["ctemp"] = num(h, "cpu_temp_c")
        now["rx"] = num(h, "net_rx_bps").map { $0 / 1_000_000 }
        now["tx"] = num(h, "net_tx_bps").map { $0 / 1_000_000 }
        vramUsedBytes = num(h, "vram_used_bytes")

        let sessions = (history.0 as? [String: Any])?["sessions"] as? [[String: Any]] ?? []
        let rtspSessions = (rtsp.0 as? [String: Any])?["sessions"] as? [[String: Any]] ?? []
        let paused = ((state.0 as? [String: Any])?["paused"] as? Bool) ?? false
        if let s = sessions.first {
            let uuid = s["uuid"] as? String
            let r = rtspSessions.first { ($0["uuid"] as? String) == uuid } ?? rtspSessions.first
            let uptime = num(s, "uptime_seconds") ?? 0
            if uuid != sessionID {
                // A new stream: start every graph fresh, like Vibepollo's Stats page.
                sessionID = uuid
                series = [:]
                shownScale = [:]
                lastEvents = nil
                sawStart = uptime < Double(NetSettings.hostInterval) * 3 + 2
            }
            now["enc"] = num(s, "encode_latency_ms") ?? num(r, "encode_latency_ms")
            now["thr"] = num(s, "actual_bitrate_kbps").map { $0 / 1000 }
            now["fps"] = num(s, "actual_fps")
            now["pace"] = num(s, "frame_interval_jitter_ms")
            let events = (num(r, "client_reported_losses") ?? num(s, "client_reported_losses") ?? 0)
                + (num(r, "idr_requests") ?? num(s, "idr_requests") ?? 0)
                + (num(r, "invalidate_ref_count") ?? 0)
            now["qual"] = lastEvents.map { max(0, events - $0) } ?? 0
            lastEvents = events
            let bytes = num(s, "bytes_sent") ?? 0, frames = num(s, "frames_sent") ?? 0
            totals = uptime > 0 ? (bytes, frames, uptime) : nil
            stream = StreamInfo(app: (s["app_name"] as? String) ?? "", client: (s["client_name"] as? String) ?? (s["device_name"] as? String) ?? "",
                                codec: (s["codec"] as? String) ?? "", width: Int(num(s, "width") ?? 0), height: Int(num(s, "height") ?? 0),
                                hdr: (s["hdr"] as? Bool) ?? false, targetFPS: num(s, "target_fps") ?? num(r, "fps"),
                                requestedMbps: num(s, "requested_bitrate_kbps").map { $0 / 1000 },
                                encoderMbps: num(s, "encoder_bitrate_kbps").map { $0 / 1000 },
                                uptime: uptime, paused: paused)
        } else {
            sessionID = nil
            stream = nil
            lastEvents = nil
            totals = nil
        }

        current = now
        for (key, value) in now {
            var list = series[key] ?? []
            list.append(value)
            if list.count > 3_600 { list.removeFirst(list.count - 3_600) }
            series[key] = list
            // Scale from what's visible, rounded; up at once, down gently.
            let target = HostDash.nice(rawTop(key, windowed(key)))
            let old = shownScale[key] ?? target
            shownScale[key] = target >= old ? target : max(target, old - (old - target) * 0.3)
        }
    }

    private func reset() {
        current = [:]
        series = [:]
        shownScale = [:]
        stream = nil
        sessionID = nil
    }

    // MARK: Values

    /// The samples inside the chosen graph window (0 = the whole session).
    func windowed(_ key: String) -> [Double] {
        let all = series[key] ?? []
        let seconds = UserDefaults.standard.integer(forKey: "hostWindow")
        guard seconds > 0 else { return all }
        return Array(all.suffix(max(2, seconds / NetSettings.hostInterval)))
    }

    /// Whole-session figure: exact from Vibepollo's totals where it has them, otherwise
    /// the average of Moxa's readings.
    func average(_ key: String) -> Double? {
        if let t = totals {
            if key == "thr" { return t.bytes * 8 / t.uptime / 1_000_000 }
            if key == "fps" { return t.frames / t.uptime }
        }
        let values = series[key] ?? []
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    /// The top of a graph's scale, as shown.
    func scale(_ key: String) -> Double {
        shownScale[key] ?? HostDash.nice(rawTop(key, windowed(key)))
    }

    /// Rounds up to 1, 2, 2.5 or 5 times a power of ten (10, 20, 25, 50, 100…).
    nonisolated static func nice(_ x: Double) -> Double {
        guard x > 0 else { return 1 }
        let e = pow(10, floor(log10(x)))
        for m in [1.0, 2.0, 2.5, 5.0, 10.0] where m * e >= x - 1e-9 { return m * e }
        return 10 * e
    }

    /// The scale a stat needs for these readings.
    private func rawTop(_ key: String, _ values: [Double]) -> Double {
        let peak = values.max() ?? 0
        switch key {
        case "enc": return max(20, peak * 1.15)
        case "pace": return max(2, peak * 1.15)
        case "fps": return max((stream?.targetFPS ?? 60) * 1.2, peak * 1.1)
        case "thr": return max(10, peak * 1.15)
        case "rx", "tx": return max(1, peak * 1.15)
        case "qual": return max(5, peak * 1.15)
        default: return 100
        }
    }

    func color(_ key: String) -> Color { Color(nsColor: nsColor(key)) }

    func nsColor(_ key: String) -> NSColor {
        if UserDefaults.standard.string(forKey: "hostColors") == "accent" { return Custom.accentNS }
        let c = HostDash.info(key).rgb
        return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
    }

    /// True when a stat crosses the warning limit set in Settings ▸ Host Dashboard.
    func warning(_ key: String) -> Bool {
        guard let v = current[key] else { return false }
        let d = UserDefaults.standard
        switch key {
        case "enc": return v > d.double(forKey: "hostWarnEnc")
        case "fps":
            guard let target = stream?.targetFPS, target > 0 else { return false }
            return v < target * d.double(forKey: "hostWarnFps")
        case "qual": return d.bool(forKey: "hostWarnQual") && v > 0
        case "gtemp", "ctemp": return v > d.double(forKey: "hostWarnTemp")
        case "cpu", "gpu", "ram", "vram", "genc": return v > 95
        default: return false
        }
    }

    nonisolated static func format(_ key: String, _ v: Double?) -> String {
        guard let v else { return "—" }
        switch key {
        case "enc": return String(format: v < 10 ? "%.1f ms" : "%.0f ms", v)
        case "pace": return String(format: "%.2f ms", v)
        case "thr", "rx", "tx": return String(format: v < 10 ? "%.2f Mbps" : "%.1f Mbps", v)
        case "qual": return v == v.rounded() ? String(format: "%.0f", v) : String(format: "%.1f", v)
        case "fps": return String(format: "%.1f fps", v)
        case "gtemp", "ctemp": return formatTemp(v)
        default: return String(format: "%.1f%%", v)
        }
    }

    /// Short form for the Touch Bar and menu bar.
    nonisolated static func compact(_ key: String, _ v: Double?) -> String {
        guard let v else { return "—" }
        switch key {
        case "enc", "pace": return String(format: v < 10 ? "%.1fms" : "%.0fms", v)
        case "thr", "rx", "tx": return String(format: v < 10 ? "%.1fM" : "%.0fM", v)
        case "qual", "fps": return String(format: "%.0f", v)
        case "gtemp", "ctemp": return formatTemp(v)
        default: return "\(Int(v.rounded()))%"
        }
    }

    /// Text, availability, history (0…1) and color for a Touch Bar / menu bar item.
    func value(_ key: String) -> (text: String, available: Bool, level: Double?, series: [Double], color: NSColor) {
        let top = scale(key)
        let v = current[key]
        let color = warning(key) ? StreamRating.poor.ns : nsColor(key)
        return (HostDash.compact(key, v), v != nil, v.map { min($0 / top, 1) },
                (series[key] ?? []).map { min($0 / top, 1) }, color)
    }
}
