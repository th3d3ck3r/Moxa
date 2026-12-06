import SwiftUI
import AppKit
import CoreWLAN
import CoreLocation
import Network
import CryptoKit
import Security

// MARK: - Settings

/// Network and host settings (Settings ▸ Network).
enum NetSettings {
    private static var d: UserDefaults { .standard }

    static let defaults: [String: Any] = [
        "netBackground": "slow", "netMonitor": true, "netRouter": true, "netInternet": "1.1.1.1",
        "netGoodPing": 20.0, "netPoorPing": 50.0, "netGoodJitter": 4.0, "netPoorJitter": 12.0,
        "netGoodLoss": 0.5, "netPoorLoss": 2.0,
        "host.address": "", "host.name": "", "host.basePort": 47989,
        "host.port.web": 0, "host.port.https": 0, "host.port.http": 0, "host.port.rtsp": 0,
        "host.lhmPort": 8085, "host.vibepollo": true, "host.lhm": false, "host.prefer": "vibepollo",
        "host.interval": 2,
        "tbStreamCards": "rating,ping,jitter,loss,wifi,ctl", "tbHostCards": "vp.enc,vp.thr,vp.qual,vp.fps,vp.cpu,vp.gpu",
        "hostCards": HostDash.defaultCards, "hostBigNumber": "session", "hostDescriptions": true, "hostMinMax": true,
        "hostMarker": true, "hostColumns": 0, "hostWindow": 0, "hostColors": "each",
        "hostWarnEnc": 10.0, "hostWarnFps": 0.9, "hostWarnTemp": 85.0, "hostWarnQual": true,
    ]

    static var monitorOn: Bool { d.bool(forKey: "netMonitor") }
    /// What the checks do while nothing is showing them: "slow" (every 10 s), "pause" or "full".
    static var background: String { d.string(forKey: "netBackground") ?? "slow" }
    static var routerOn: Bool { d.bool(forKey: "netRouter") }
    static var internetHost: String { d.string(forKey: "netInternet") ?? "1.1.1.1" }
    static var goodPing: Double { d.double(forKey: "netGoodPing") }
    static var poorPing: Double { d.double(forKey: "netPoorPing") }
    static var goodJitter: Double { d.double(forKey: "netGoodJitter") }
    static var poorJitter: Double { d.double(forKey: "netPoorJitter") }
    static var goodLoss: Double { d.double(forKey: "netGoodLoss") }
    static var poorLoss: Double { d.double(forKey: "netPoorLoss") }

    static var hostAddress: String { (d.string(forKey: "host.address") ?? "").trimmingCharacters(in: .whitespaces) }
    static var hostName: String { d.string(forKey: "host.name") ?? "" }
    static var vibepolloOn: Bool { d.bool(forKey: "host.vibepollo") }
    static var lhmOn: Bool { d.bool(forKey: "host.lhm") }
    static var preferLHM: Bool { d.string(forKey: "host.prefer") == "lhm" }
    static var hostInterval: Int { max(1, d.integer(forKey: "host.interval")) }
}

/// Vibepollo's ports. Like Sunshine, it works out its ports from one base port;
/// any of them can be overridden separately (0 means "work it out").
enum HostPorts {
    private static var d: UserDefaults { .standard }
    static var base: Int { let v = d.integer(forKey: "host.basePort"); return v > 0 ? v : 47989 }
    private static func port(_ key: String, _ offset: Int) -> Int {
        let v = d.integer(forKey: "host.port." + key)
        return v > 0 ? v : base + offset
    }
    static var http: Int { port("http", 0) }       // server info
    static var https: Int { port("https", -5) }    // pairing / streaming HTTPS
    static var web: Int { port("web", 1) }         // Web UI and its API
    static var rtsp: Int { port("rtsp", 21) }      // stream setup
    static var lhm: Int { let v = d.integer(forKey: "host.lhmPort"); return v > 0 ? v : 8085 }

    static func auto(_ key: String) -> Int {
        switch key {
        case "http": return base
        case "https": return base - 5
        case "web": return base + 1
        default: return base + 21
        }
    }
}

// MARK: - Keychain

/// Small helper for secrets, like the Vibepollo API token.
enum Keychain {
    private static let service = "com.th3d3ck3r.moxa"

    static func get(_ account: String) -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service, kSecAttrAccount as String: account,
                                    kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ account: String, _ value: String?) {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service, kSecAttrAccount as String: account]
        SecItemDelete(query as CFDictionary)
        guard let value, !value.isEmpty, let data = value.data(using: .utf8) else { return }
        var add = query
        add[kSecValueData as String] = data
        SecItemAdd(add as CFDictionary, nil)
    }
}

// MARK - Data

struct PingStats: Identifiable {
    let id: String
    var name: String
    var address: String
    /// Round-trip times in milliseconds; nil means the ping was lost.
    var samples: [Double?] = []

    var latest: Double? { samples.last ?? nil }
    var average: Double? {
        let v = samples.suffix(30).compactMap { $0 }
        return v.isEmpty ? nil : v.reduce(0, +) / Double(v.count)
    }
    /// Average change between consecutive pings: the "smoothness" that matters for streaming.
    var jitter: Double? {
        let v = samples.suffix(30).compactMap { $0 }
        guard v.count > 1 else { return nil }
        var total = 0.0
        for i in 1..<v.count { total += abs(v[i] - v[i - 1]) }
        return total / Double(v.count - 1)
    }
    /// Percent of the last 60 pings that were lost.
    var loss: Double {
        let s = samples.suffix(60)
        guard !s.isEmpty else { return 0 }
        return Double(s.filter { $0 == nil }.count) / Double(s.count) * 100
    }
}

struct WiFiInfo {
    var ssid: String?
    var rssi: Int
    var noise: Int
    var channel: Int
    var band: String
    var width: String
    var txRate: Double
    var generation: String
    var interface: String

    var snr: Int { rssi - noise }
    /// 0–100: -50 dBm or better is 100, -100 dBm is 0.
    var quality: Int { min(100, max(0, (rssi + 100) * 2)) }
}

struct HostSample {
    var cpu: Double?        // percent
    var cpuTemp: Double?    // °C
    var gpu: Double?
    var gpuTemp: Double?
    var encoder: Double?    // video encoder load, percent
    var vramUsedMB: Double?
    var vramPercent: Double?

    /// Fills anything missing from `other`.
    func filled(from other: HostSample?) -> HostSample {
        guard let o = other else { return self }
        return HostSample(cpu: cpu ?? o.cpu, cpuTemp: cpuTemp ?? o.cpuTemp, gpu: gpu ?? o.gpu,
                          gpuTemp: gpuTemp ?? o.gpuTemp, encoder: encoder ?? o.encoder,
                          vramUsedMB: vramUsedMB ?? o.vramUsedMB, vramPercent: vramPercent ?? o.vramPercent)
    }
}

struct PortResult: Identifiable {
    var id: String { name }
    let name: String
    let port: Int
    var open: Bool?
}

struct DiscoveredHost: Identifiable, Equatable {
    var id: String { name + address }
    let name: String
    let address: String
}

enum StreamRating {
    case good, ok, poor, unknown
    var title: String {
        switch self {
        case .good: return "Good"
        case .ok: return "OK"
        case .poor: return "Poor"
        case .unknown: return "—"
        }
    }
    var ns: NSColor {
        switch self {
        case .good: return NSColor(srgbRed: 0.19, green: 0.82, blue: 0.35, alpha: 1)
        case .ok: return NSColor(srgbRed: 1, green: 0.84, blue: 0.04, alpha: 1)
        case .poor: return NSColor(srgbRed: 1, green: 0.27, blue: 0.23, alpha: 1)
        case .unknown: return NSColor(white: 0.6, alpha: 1)
        }
    }
    var color: Color { Color(nsColor: ns) }
}

// MARK: - Monitor

/// Everything network: Wi-Fi details, Stream Check pings to the router, internet and
/// your host, host discovery and port checks, and host stats from Vibepollo and
/// LibreHardwareMonitor.
@MainActor final class NetworkMonitor: ObservableObject {
    static let shared = NetworkMonitor()

    @Published var targets: [PingStats] = []
    @Published var wifi: WiFiInfo?
    @Published var rssiHistory: [Double] = []
    @Published var host = HostSample()
    @Published var hostHistory: [String: [Double]] = [:]
    @Published var vibepolloStatus = "Off"
    @Published var lhmStatus = "Off"
    @Published var discovered: [DiscoveredHost] = []
    @Published var ports: [PortResult] = []

    private var processes: [String: Process] = [:]
    private var timer: Timer?
    private var tick = 0
    private var hostBusy = false
    private var browser: HostBrowser?
    private lazy var session = URLSession(configuration: .ephemeral, delegate: PinningDelegate(), delegateQueue: nil)

    // MARK: Running

    func start() {
        guard timer == nil else { return }
        restart()
        startDiscovery()
        HostDash.shared.start()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { NetworkMonitor.shared.step() }
        }
        step()
    }

    /// Re-reads settings (targets, host, ports) and restarts the pings.
    func restart() {
        for p in processes.values { p.terminate() }
        processes = [:]
        guard NetSettings.monitorOn else { targets = []; return }
        var list: [PingStats] = []
        if !NetSettings.hostAddress.isEmpty {
            list.append(PingStats(id: "host", name: NetSettings.hostName.isEmpty ? "Host" : NetSettings.hostName,
                                  address: NetSettings.hostAddress))
        }
        if NetSettings.routerOn { list.append(PingStats(id: "router", name: "Router", address: "")) }
        if !NetSettings.internetHost.isEmpty {
            list.append(PingStats(id: "internet", name: "Internet", address: NetSettings.internetHost))
        }
        targets = list
        for t in list where !t.address.isEmpty { startPing(t.id, t.address) }
        if NetSettings.routerOn {
            Task.detached {
                let out = NetworkMonitor.capture("/sbin/route", ["-n", "get", "default"])
                let gateway = out.components(separatedBy: "\n")
                    .first { $0.contains("gateway:") }?
                    .components(separatedBy: "gateway:").last?.trimmingCharacters(in: .whitespaces) ?? ""
                await MainActor.run {
                    guard !gateway.isEmpty, let i = self.targets.firstIndex(where: { $0.id == "router" }) else { return }
                    self.targets[i].address = gateway
                    self.startPing("router", gateway)
                }
            }
        }
    }

    /// Seconds between pings right now; 0 means paused.
    private var pingInterval = 1

    /// True while network stats are on screen: the Status, Network or Host page, the Touch
    /// Bar, Game Mode, or a network stat in the menu bar or on the Control Strip button.
    private var needsFast: Bool {
        func isNet(_ k: String) -> Bool { NetworkMonitor.keys.contains(k) || ["stream", "wifi", "host"].contains(k) }
        return HostDash.shared.viewers > 0 || TouchBarController.shared.isBarOpen
            || StatusModel.current?.statusVisible == true || GameMode.shared.active
            || Custom.list("mbItems").contains(where: isNet) || Custom.list("stripStats").contains(where: isNet)
    }

    /// Switches the pings between every second and the background rhythm, keeping their history.
    private func matchPingRate() {
        let want: Int
        if needsFast { want = 1 } else {
            switch NetSettings.background {
            case "pause": want = 0
            case "full": want = 1
            default: want = 10
            }
        }
        guard want != pingInterval else { return }
        pingInterval = want
        for p in processes.values { p.terminate() }
        processes = [:]
        for t in targets where !t.address.isEmpty { startPing(t.id, t.address) }
    }

    private func step() {
        Perf.mark("network checks")
        defer { Perf.done() }
        addWaitingPings()
        matchPingRate()
        // Wi-Fi details follow the same rhythm.
        if pingInterval == 1 || tick % 10 == 0 { readWiFi() }
        tick += 1
        if tick % NetSettings.hostInterval == 0 { pollHost() }
    }

    nonisolated static func capture(_ path: String, _ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }

    // MARK: Pings

    private func startPing(_ id: String, _ address: String) {
        processes[id]?.terminate()
        guard pingInterval > 0 else { return }      // paused while nothing shows network stats
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/sbin/ping")
        p.arguments = ["-i", String(pingInterval), "-W", "1000", address]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        let buffer = LineBuffer()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            buffer.text += text
            var lines = buffer.text.components(separatedBy: "\n")
            buffer.text = lines.removeLast()
            for line in lines {
                var sample: Double?? = nil
                if let r = line.range(of: "time=") {
                    let rest = line[r.upperBound...].prefix { $0.isNumber || $0 == "." }
                    if let ms = Double(rest) { sample = .some(ms) }
                } else if line.contains("Request timeout") || line.contains("No route") || line.contains("Host is down") {
                    sample = .some(nil)
                }
                if let s = sample {
                    Task { @MainActor in NetworkMonitor.shared.add(id, s) }
                }
            }
        }
        p.terminationHandler = { _ in
            pipe.fileHandleForReading.readabilityHandler = nil
            // Try again shortly (for example after the network comes back).
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                let monitor = NetworkMonitor.shared
                if monitor.processes[id] === p, let t = monitor.targets.first(where: { $0.id == id }), !t.address.isEmpty {
                    monitor.startPing(id, t.address)
                }
            }
        }
        do {
            try p.run()
            processes[id] = p
        } catch {}
    }

    private func add(_ id: String, _ sample: Double?) {
        guard let i = targets.firstIndex(where: { $0.id == id }) else { return }
        // The host answering again after being silent: reconnect host stats right away.
        let last: Double?? = waitingPings[id]?.last ?? targets[i].samples.last
        if id == "host", sample != nil, let previous = last, previous == nil,
           HostDash.shared.status != "Connected", NetSettings.vibepolloOn {
            HostDash.shared.reconnect()
        }
        waitingPings[id, default: []].append(sample)
    }

    /// Pings that arrived since the last second. They're added together once a second, so
    /// views that show them redraw once instead of once per ping.
    private var waitingPings: [String: [Double?]] = [:]

    private func addWaitingPings() {
        guard !waitingPings.isEmpty else { return }
        var list = targets
        for (id, samples) in waitingPings {
            guard let i = list.firstIndex(where: { $0.id == id }) else { continue }
            list[i].samples.append(contentsOf: samples)
            if list[i].samples.count > 600 { list[i].samples.removeFirst(list[i].samples.count - 600) }
        }
        waitingPings = [:]
        targets = list
    }

    /// The target that matters most for streaming: your host, otherwise the internet.
    var primary: PingStats? {
        targets.first { $0.id == "host" && !$0.samples.isEmpty }
            ?? targets.first { $0.id == "internet" && !$0.samples.isEmpty }
            ?? targets.first { !$0.samples.isEmpty }
    }

    func rating(_ t: PingStats?) -> StreamRating {
        guard let t, let ping = t.average else { return .unknown }
        let jitter = t.jitter ?? 0, loss = t.loss
        if ping > NetSettings.poorPing || jitter > NetSettings.poorJitter || loss > NetSettings.poorLoss { return .poor }
        if ping <= NetSettings.goodPing && jitter <= NetSettings.goodJitter && loss <= NetSettings.goodLoss { return .good }
        return .ok
    }

    var overall: StreamRating { rating(primary) }

    // MARK: Wi-Fi

    private var wifiBusy = false

    /// Wi-Fi details come from a system service that can be slow to answer, so they're
    /// read in the background.
    private func readWiFi() {
        guard !wifiBusy else { return }
        wifiBusy = true
        Task.detached(priority: .utility) {
            let info = NetworkMonitor.wifiSnapshot()
            await MainActor.run {
                let monitor = NetworkMonitor.shared
                monitor.wifiBusy = false
                monitor.wifi = info
                if let info {
                    monitor.rssiHistory.append(Double(info.rssi))
                    if monitor.rssiHistory.count > 600 { monitor.rssiHistory.removeFirst() }
                }
            }
        }
    }

    nonisolated static func wifiSnapshot() -> WiFiInfo? {
        guard let iface = CWWiFiClient.shared().interface(), iface.powerOn(), iface.rssiValue() != 0 else {
            return nil
        }
        let ch = iface.wlanChannel()
        let band: String
        switch ch?.channelBand {
        case .band2GHz?: band = "2.4 GHz"
        case .band5GHz?: band = "5 GHz"
        case .band6GHz?: band = "6 GHz"
        default: band = "—"
        }
        let width: String
        switch ch?.channelWidth {
        case .width20MHz?: width = "20 MHz"
        case .width40MHz?: width = "40 MHz"
        case .width80MHz?: width = "80 MHz"
        case .width160MHz?: width = "160 MHz"
        default: width = "—"
        }
        let generation: String
        switch iface.activePHYMode() {
        case .mode11ax: generation = "Wi-Fi 6"
        case .mode11ac: generation = "Wi-Fi 5"
        case .mode11n: generation = "Wi-Fi 4"
        case .mode11a, .mode11b, .mode11g: generation = "Older Wi-Fi"
        default: generation = "—"
        }
        return WiFiInfo(ssid: iface.ssid(), rssi: iface.rssiValue(), noise: iface.noiseMeasurement(),
                        channel: ch?.channelNumber ?? 0, band: band, width: width,
                        txRate: iface.transmitRate(), generation: generation,
                        interface: iface.interfaceName ?? "Wi-Fi")
    }

    /// Plain-language suggestions for smoother streaming.
    var tips: [String] {
        var out: [String] = []
        if let w = wifi {
            if w.band == "2.4 GHz" { out.append("You're on 2.4 GHz. Switch to your router's 5 GHz or 6 GHz network for streaming.") }
            if w.rssi < -70 { out.append("Weak Wi-Fi signal (\(w.rssi) dBm). Move closer to the router or use Ethernet.") }
            if w.snr < 20 { out.append("Lots of Wi-Fi noise. A less crowded channel on your router could help.") }
            if w.band == "5 GHz" && w.width == "20 MHz" { out.append("Narrow 20 MHz channel. Your router can likely use 80 MHz for more headroom.") }
        }
        if let p = primary {
            if p.loss > NetSettings.poorLoss { out.append("Packets are being lost on the way to \(p.name). Expect stutter until that improves.") }
            if (p.jitter ?? 0) > NetSettings.poorJitter { out.append("High jitter to \(p.name). Ethernet, or Streaming Mode (coming next), usually fixes this.") }
        }
        return out
    }

    // MARK: Host discovery and ports

    private func startDiscovery() {
        let b = HostBrowser { name, address in
            Task { @MainActor in
                let host = DiscoveredHost(name: name, address: address)
                let monitor = NetworkMonitor.shared
                if !monitor.discovered.contains(host) { monitor.discovered.append(host) }
                // Vibepollo just announced itself: if it's our host and we're not connected, reconnect.
                if address == NetSettings.hostAddress || name == NetSettings.hostName,
                   HostDash.shared.status != "Connected" {
                    HostDash.shared.reconnect()
                }
                // First host found and none set yet: use it.
                // (Not once an API token is saved: the token must only go to a host you chose.)
                if NetSettings.hostAddress.isEmpty, (HostDash.shared.savedToken ?? "").isEmpty {
                    UserDefaults.standard.set(address, forKey: "host.address")
                    UserDefaults.standard.set(name, forKey: "host.name")
                    monitor.restart()
                }
            }
        }
        b.start()
        browser = b
    }

    /// Checks which of the host's ports answer.
    func checkPorts() {
        let address = NetSettings.hostAddress
        guard !address.isEmpty else { return }
        var list = [("Server info", HostPorts.http), ("Pairing / HTTPS", HostPorts.https),
                    ("Web UI and API", HostPorts.web), ("Stream setup (RTSP)", HostPorts.rtsp)]
        if NetSettings.lhmOn { list.append(("LibreHardwareMonitor", HostPorts.lhm)) }
        ports = list.map { PortResult(name: $0.0, port: $0.1, open: nil) }
        for (i, item) in list.enumerated() {
            guard let port = NWEndpoint.Port(rawValue: UInt16(clamping: item.1)) else { continue }
            let queue = DispatchQueue(label: "moxa.portcheck.\(i)")
            let connection = NWConnection(host: NWEndpoint.Host(address), port: port, using: .tcp)
            let once = Once()
            let finish: (Bool) -> Void = { open in
                guard !once.done else { return }
                once.done = true
                connection.cancel()
                Task { @MainActor in
                    let monitor = NetworkMonitor.shared
                    if i < monitor.ports.count { monitor.ports[i].open = open }
                }
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(true)
                case .failed, .waiting: finish(false)
                default: break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 3) { finish(false) }
        }
    }

    // MARK: Host stats

    private func pollHost() {
        let address = NetSettings.hostAddress
        guard !hostBusy, !address.isEmpty, NetSettings.vibepolloOn || NetSettings.lhmOn else {
            if address.isEmpty { vibepolloStatus = NetSettings.vibepolloOn ? "No host set" : "Off" }
            return
        }
        hostBusy = true
        let session = self.session
        Task {
            async let l = NetworkMonitor.fetchLHM(address, session)
            let lhm = await l
            let dash = HostDash.shared
            let vib: (HostSample?, String) = NetSettings.vibepolloOn ? (dash.hostSample, dash.status) : (nil, "Off")
            vibepolloStatus = vib.1
            lhmStatus = lhm.1
            let merged: HostSample? = NetSettings.preferLHM
                ? (lhm.0?.filled(from: vib.0) ?? vib.0)
                : (vib.0?.filled(from: lhm.0) ?? lhm.0)
            host = merged ?? HostSample()
            for (key, value) in [("hcpu", host.cpu), ("hgpu", host.gpu), ("htemp", host.gpuTemp),
                                 ("henc", host.encoder), ("hvram", host.vramPercent)] {
                guard let value else { continue }
                var h = hostHistory[key] ?? []
                h.append(value)
                if h.count > 600 { h.removeFirst() }
                hostHistory[key] = h
            }
            hostBusy = false
        }
    }

    /// Vibepollo's Web UI API: /api/host/stats with a read-only API token.
    nonisolated static func fetchVibepollo(_ address: String, _ session: URLSession) async -> (HostSample?, String) {
        guard NetSettings.vibepolloOn else { return (nil, "Off") }
        guard let token = Keychain.get("vibepollo.token"), !token.isEmpty else { return (nil, "Add an API token") }
        guard let url = URL(string: "https://\(address):\(HostPorts.web)/api/host/stats") else { return (nil, "Check the address") }
        var request = URLRequest(url: url, timeoutInterval: 3)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        do {
            let (data, response) = try await session.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if code == 401 || code == 403 { return (nil, "Token rejected") }
            if code == 404 { return (nil, "Stats not found (older Vibepollo?)") }
            guard code == 200, let json = try? JSONSerialization.jsonObject(with: data) else { return (nil, "Error \(code)") }
            var s = HostSample()
            s.cpu = find(json, ["cpu_percent", "cpu_usage_percent"])
            s.cpuTemp = find(json, ["cpu_temp_c", "cpu_temperature_c"])
            s.gpu = find(json, ["gpu_percent", "gpu_usage_percent"])
            s.gpuTemp = find(json, ["gpu_temp_c", "gpu_temperature_c"])
            s.encoder = find(json, ["gpu_encoder_percent", "encoder_percent"])
            s.vramPercent = find(json, ["vram_percent", "gpu_vram_usage_percent"])
            if let bytes = find(json, ["vram_used_bytes"]) { s.vramUsedMB = bytes / 1_048_576 }
            else { s.vramUsedMB = find(json, ["gpu_vram_used_mb"]) }
            return (s, "Connected")
        } catch {
            return (nil, "Not reachable")
        }
    }

    /// LibreHardwareMonitor's Remote Web Server: data.json.
    nonisolated static func fetchLHM(_ address: String, _ session: URLSession) async -> (HostSample?, String) {
        guard NetSettings.lhmOn else { return (nil, "Off") }
        guard let url = URL(string: "http://\(address):\(HostPorts.lhm)/data.json") else { return (nil, "Check the address") }
        do {
            let (data, response) = try await session.data(for: URLRequest(url: url, timeoutInterval: 3))
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200, let json = try? JSONSerialization.jsonObject(with: data) else { return (nil, "Error \(code)") }
            return (parseLHM(json), "Connected")
        } catch {
            return (nil, "Not reachable")
        }
    }

    /// First number found under any of `keys`, anywhere in the JSON.
    nonisolated static func find(_ json: Any, _ keys: [String]) -> Double? {
        if let dict = json as? [String: Any] {
            for key in keys {
                if let n = dict[key] as? NSNumber { return n.doubleValue }
                if let s = dict[key] as? String, let n = Double(s) { return n }
            }
            for value in dict.values { if let n = find(value, keys) { return n } }
        } else if let array = json as? [Any] {
            for value in array { if let n = find(value, keys) { return n } }
        }
        return nil
    }

    /// Picks CPU and GPU readings out of LibreHardwareMonitor's sensor tree.
    nonisolated static func parseLHM(_ json: Any) -> HostSample {
        var s = HostSample()
        func number(_ text: String) -> Double? {
            Double(text.split(separator: " ").first.map { $0.replacingOccurrences(of: ",", with: ".") } ?? "")
        }
        func walk(_ node: Any, _ path: [String]) {
            guard let dict = node as? [String: Any] else { return }
            let text = dict["Text"] as? String ?? ""
            let here = path + [text]
            let children = dict["Children"] as? [Any] ?? []
            if children.isEmpty, let value = dict["Value"] as? String, let n = number(value), here.count >= 2 {
                let lower = here.map { $0.lowercased() }
                let leaf = lower[lower.count - 1], group = lower[lower.count - 2]
                let isGPU = lower.contains { $0.contains("nvidia") || $0.contains("geforce") || $0.contains("radeon")
                    || $0.contains("intel arc") || $0.hasPrefix("gpu") }
                let isCPU = !isGPU && lower.contains { $0.contains("cpu") || $0.contains("ryzen") || $0.contains("intel core") }
                if isGPU {
                    if group == "load" && leaf == "gpu core" { s.gpu = s.gpu ?? n }
                    if group == "load" && leaf.contains("video engine") { s.encoder = s.encoder ?? n }
                    if group == "load" && leaf == "gpu memory" { s.vramPercent = s.vramPercent ?? n }
                    if group == "temperatures" && leaf == "gpu core" { s.gpuTemp = s.gpuTemp ?? n }
                    if group.contains("data") && leaf.contains("gpu memory used") { s.vramUsedMB = s.vramUsedMB ?? n }
                } else if isCPU {
                    if group == "load" && leaf == "cpu total" { s.cpu = s.cpu ?? n }
                    if group == "temperatures" && (leaf.contains("package") || leaf.contains("tctl")) { s.cpuTemp = s.cpuTemp ?? n }
                }
            }
            for child in children { walk(child, here) }
        }
        walk(json, [])
        return s
    }

    /// Forgets the host's saved certificate (after reinstalling Vibepollo, for example).
    func forgetCertificate() {
        for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix("host.pin.") {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    // MARK: Values for cards, menu bar and Control Strip

    nonisolated static let keys: Set<String> = ["ping", "jitter", "loss", "wifi", "rating", "hcpu", "hgpu", "htemp", "henc", "hvram"]

    nonisolated static func label(_ key: String) -> (short: String, full: String, widest: String) {
        switch key {
        case "ping": return ("P", "PING", "999 ms")
        case "jitter": return ("J", "JIT", "99.9 ms")
        case "loss": return ("L", "LOSS", "100%")
        case "wifi": return ("W", "WIFI", "100%")
        case "rating": return ("S", "STRM", "Good")
        case "hcpu": return ("HC", "HCPU", "100%")
        case "hgpu": return ("HG", "HGPU", "100%")
        case "htemp": return ("HT", "HTMP", "100°C")
        case "henc": return ("E", "ENC", "100%")
        default: return ("V", "VRAM", "100%")
        }
    }

    /// Text, level (0…1), history and color for a network or host stat.
    func value(_ key: String) -> (text: String, level: Double?, series: [Double], color: NSColor) {
        let p = primary
        let r = overall
        func pct(_ v: Double?) -> String { v.map { "\(Int($0.rounded()))%" } ?? "—" }
        func ms(_ v: Double?) -> String { v.map { $0 < 10 ? String(format: "%.1f ms", $0) : "\(Int($0.rounded())) ms" } ?? "—" }
        switch key {
        case "ping":
            return (ms(p?.latest), p?.latest.map { min($0 / 100, 1) },
                    (p?.samples ?? []).map { min(($0 ?? 100) / 100, 1) }, r.ns)
        case "jitter":
            return (ms(p?.jitter), p?.jitter.map { min($0 / 20, 1) }, [], r.ns)
        case "loss":
            return (p.map { String(format: "%.1f%%", $0.loss) } ?? "—", p.map { min($0.loss / 10, 1) },
                    (p?.samples ?? []).map { $0 == nil ? 1 : 0 }, r.ns)
        case "wifi":
            return (wifi.map { "\($0.quality)%" } ?? "Off", wifi.map { Double($0.quality) / 100 },
                    rssiHistory.map { min(max(($0 + 100) / 60, 0), 1) }, Custom.statNS("net", level: nil))
        case "rating":
            return (r.title, r == .good ? 0.25 : r == .ok ? 0.6 : r == .poor ? 1 : nil, [], r.ns)
        case "htemp":
            return (formatTemp(host.gpuTemp), host.gpuTemp.map { $0 / 100 },
                    (hostHistory["htemp"] ?? []).map { $0 / 100 }, Custom.statNS("temp", level: (host.gpuTemp ?? 0) / 100))
        default:
            let v: Double? = key == "hcpu" ? host.cpu : key == "hgpu" ? host.gpu : key == "henc" ? host.encoder : host.vramPercent
            return (pct(v), v.map { $0 / 100 }, (hostHistory[key] ?? []).map { $0 / 100 },
                    Custom.statNS(key == "hcpu" ? "cpu" : "gpu", level: v.map { $0 / 100 }))
        }
    }
}

/// Holds a partial line of output between reads.
final class LineBuffer: @unchecked Sendable {
    var text = ""
}

/// A flag set once, from whichever finishes first (connected or timed out).
final class Once: @unchecked Sendable {
    var done = false
}

/// Trusts the host's own certificate the first time (Vibepollo makes its own), then only
/// that exact certificate, so nothing else can pretend to be your host.
final class PinningDelegate: NSObject, URLSessionDelegate {
    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust,
              let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate], let leaf = chain.first else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        let data = SecCertificateCopyData(leaf) as Data
        let fingerprint = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let key = "host.pin." + challenge.protectionSpace.host
        let saved = UserDefaults.standard.string(forKey: key)
        if saved == nil { UserDefaults.standard.set(fingerprint, forKey: key) }
        let host = challenge.protectionSpace.host
        if saved == nil || saved == fingerprint {
            if UserDefaults.standard.string(forKey: "host.pinMismatch") == host {
                UserDefaults.standard.removeObject(forKey: "host.pinMismatch")
            }
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            // Remember that this host answered with a different certificate than the saved
            // one, so Moxa can say so instead of "not reachable".
            UserDefaults.standard.set(host, forKey: "host.pinMismatch")
            completionHandler(.cancelAuthenticationChallenge, nil)
        }
    }
}

/// Finds Moonlight hosts (Vibepollo, Apollo, Sunshine) announcing themselves on the network.
final class HostBrowser: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
    private let browser = NetServiceBrowser()
    private var services: [NetService] = []
    private let found: (String, String) -> Void

    init(found: @escaping (String, String) -> Void) {
        self.found = found
    }

    func start() {
        browser.delegate = self
        browser.searchForServices(ofType: "_nvstream._tcp.", inDomain: "local.")
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        services.append(service)
        service.delegate = self
        service.resolve(withTimeout: 5)
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        guard let host = sender.hostName else { return }
        found(sender.name, host.hasSuffix(".") ? String(host.dropLast()) : host)
    }
}

/// Asks for Location permission, which macOS requires for apps to see Wi-Fi network names.
final class LocationPermission: NSObject, CLLocationManagerDelegate {
    static let shared = LocationPermission()
    private let manager = CLLocationManager()

    var granted: Bool {
        let s = manager.authorizationStatus
        return s == .authorizedAlways || s == .authorized
    }

    func request() {
        manager.delegate = self
        manager.requestWhenInUseAuthorization()
    }
}
