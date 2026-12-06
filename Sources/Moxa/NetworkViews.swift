import SwiftUI
import AppKit

// MARK: - Cards

/// Wi-Fi details with a signal graph.
struct WiFiCardBody: View {
    @ObservedObject var monitor: NetworkMonitor

    private func cell(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.callout.weight(.medium)).monospacedDigit()
        }
    }

    var body: some View {
        if let w = monitor.wifi {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(w.ssid ?? "Wi-Fi").font(.headline)
                    Spacer()
                    Text("\(w.quality)%").font(.title3.weight(.semibold)).monospacedDigit()
                }
                Sparkline(values: Array(monitor.rssiHistory.suffix(Custom.statusSamples)).map { min(max(($0 + 100) / 60, 0), 1) },
                          color: Custom.statColor("net", level: nil), capacity: Custom.statusSamples, glideSeconds: 1)
                    .frame(height: 36)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), alignment: .leading)], alignment: .leading, spacing: 6) {
                    cell("Signal", "\(w.rssi) dBm")
                    cell("Noise", "\(w.noise) dBm")
                    cell("Signal quality", "\(w.snr) dB")
                    cell("Band", w.band)
                    cell("Channel", "\(w.channel) · \(w.width)")
                    cell("Speed", "\(Int(w.txRate)) Mbps")
                    cell("Type", w.generation)
                }
                if w.ssid == nil {
                    Button("Show the network name…") { LocationPermission.shared.request() }
                        .buttonStyle(.borderless).font(.caption)
                }
            }
        } else {
            Text("Wi-Fi is off or not in use (on Ethernet?).").foregroundStyle(.secondary)
        }
    }
}

/// Ping, jitter and loss to each target, with a rating for streaming.
struct StreamCheckBody: View {
    @ObservedObject var monitor: NetworkMonitor

    private func ms(_ v: Double?) -> String {
        v.map { $0 < 10 ? String(format: "%.1f ms", $0) : "\(Int($0.rounded())) ms" } ?? "—"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("For streaming").foregroundStyle(.secondary)
                Spacer()
                Text(monitor.overall.title)
                    .font(.headline)
                    .padding(.horizontal, 10).padding(.vertical, 3)
                    .background(Capsule().fill(monitor.overall.color.opacity(0.22)))
                    .foregroundStyle(monitor.overall.color)
            }
            if monitor.targets.isEmpty {
                Text("Stream Check is off. Turn it on in Settings ▸ Network.").foregroundStyle(.secondary)
            }
            ForEach(monitor.targets) { t in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Circle().fill(monitor.rating(t).color).frame(width: 7, height: 7)
                        Text(t.name).font(.callout.weight(.medium))
                        Text(t.address).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        Spacer()
                        Text(ms(t.latest)).monospacedDigit()
                        Text("± " + ms(t.jitter)).foregroundStyle(.secondary).monospacedDigit()
                        Text(String(format: "%.1f%% loss", t.loss))
                            .foregroundStyle(t.loss > 0 ? Color.orange : Color.secondary).monospacedDigit()
                    }
                    .font(.caption)
                    Sparkline(values: t.samples.suffix(120).map { min(($0 ?? 100) / 100, 1) },
                              color: monitor.rating(t).color, capacity: 120, glideSeconds: 1)
                        .frame(height: 22)
                }
            }
        }
    }
}

/// Your host's CPU, GPU, encoder and memory, from Vibepollo and/or LibreHardwareMonitor.
struct HostBody: View {
    @ObservedObject var monitor: NetworkMonitor
    var compact = false

    private func bar(_ title: String, _ value: Double?) -> some View {
        HStack(spacing: 8) {
            Text(title).frame(width: 92, alignment: .leading)
            ProgressView(value: min(max((value ?? 0) / 100, 0), 1))
                .tint(Custom.statColor("gpu", level: (value ?? 0) / 100))
            Text(value.map { "\(Int($0.rounded()))%" } ?? "—").monospacedDigit().frame(width: 40, alignment: .trailing)
        }
        .font(.caption)
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.callout.weight(.medium)).monospacedDigit()
        }
    }

    private func source(_ name: String, _ status: String) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(status == "Connected" ? Color.green : status == "Off" ? Color.gray : Color.orange)
                .frame(width: 7, height: 7)
            Text("\(name): \(status)").foregroundStyle(.secondary)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if NetSettings.hostAddress.isEmpty {
                Text("No host yet. Moxa looks for Vibepollo on your network, or you can add it in Settings ▸ Network.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack {
                    Image(systemName: "desktopcomputer")
                    Text(NetSettings.hostName.isEmpty ? NetSettings.hostAddress : NetSettings.hostName).font(.headline)
                    Spacer()
                    if !compact {
                        Button("Host Settings") {
                            if let url = URL(string: "https://\(NetSettings.hostAddress):\(HostPorts.web)") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                }
                bar("CPU", monitor.host.cpu)
                bar("GPU", monitor.host.gpu)
                bar("Encoder", monitor.host.encoder)
                bar("Video memory", monitor.host.vramPercent)
                HStack(spacing: 18) {
                    stat("GPU temp", formatTemp(monitor.host.gpuTemp))
                    stat("CPU temp", formatTemp(monitor.host.cpuTemp))
                    if let mb = monitor.host.vramUsedMB { stat("VRAM used", String(format: "%.1f GB", mb / 1024)) }
                }
                HStack(spacing: 14) {
                    source("Vibepollo", monitor.vibepolloStatus)
                    source("LibreHardwareMonitor", monitor.lhmStatus)
                }
                .font(.caption)
            }
        }
    }
}

// MARK: - Network tab

struct NetworkView: View {
    @ObservedObject private var monitor = NetworkMonitor.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    Header(title: "Network", subtitle: "Wi-Fi, connection quality for streaming, and your host.")
                    Spacer()
                    Button("Restart Checks") { monitor.restart() }
                }
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        CardHeader(title: "Wi-Fi", detail: "Signal strength and connection details.",
                                   value: monitor.wifi.map { "\($0.quality)%" }, label: "Signal",
                                   warn: (monitor.wifi?.quality ?? 100) < 40)
                        WiFiCardBody(monitor: monitor)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .moxaCard()
                    VStack(alignment: .leading, spacing: 8) {
                        CardHeader(title: "Stream Check", detail: "Ping, jitter and loss for game streaming.",
                                   value: monitor.overall.title, label: "Rating", warn: monitor.overall == .poor)
                        if Detail.full(.network) { StreamCheckBody(monitor: monitor) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .moxaCard()
                }
                let _ = Perf.drew("Network page")
                if Detail.full(.network) {
                VStack(alignment: .leading, spacing: 10) {
                    CardHeader(title: "Host", detail: "Your gaming PC: reachability, open ports and live stats.",
                               value: HostDash.shared.status == "Connected" ? "Connected" : "Waiting", label: "Vibepollo",
                               warn: HostDash.shared.status != "Connected" && HostDash.shared.status != "Off")
                    HostBody(monitor: monitor)
                    HStack {
                        Button("Check Ports") { monitor.checkPorts() }
                            .disabled(NetSettings.hostAddress.isEmpty)
                        Spacer()
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), alignment: .leading)], alignment: .leading, spacing: 4) {
                        ForEach(monitor.ports) { p in
                            Label("\(p.name): \(String(p.port))",
                                  systemImage: p.open == nil ? "circle.dotted" : (p.open == true ? "checkmark.circle.fill" : "xmark.circle.fill"))
                                .foregroundStyle(p.open == nil ? Color.secondary : (p.open == true ? Color.green : Color.red))
                                .font(.caption)
                        }
                    }
                    if !monitor.discovered.isEmpty {
                        Text("Found on your network: " + monitor.discovered.map { "\($0.name) (\($0.address))" }.joined(separator: ", "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .moxaCard()
                if !monitor.tips.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Tips").font(.headline)
                        ForEach(monitor.tips, id: \.self) { tip in
                            Label(tip, systemImage: "lightbulb").font(.callout)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .moxaCard()
                }
                }
            }
            .padding(24)
            .padding(.trailing, CardSettings.gutter)
        }
        .onAppear {
            monitor.start()
            HostDash.shared.viewers += 1
        }
        .onDisappear { HostDash.shared.viewers = max(0, HostDash.shared.viewers - 1) }
    }
}

// MARK: - Settings ▸ Network

struct NetworkSettingsSections: View {
    @AppStorage("netMonitor") private var monitorOn = true
    @AppStorage("netBackground") private var background = "slow"
    @AppStorage("netRouter") private var router = true
    @AppStorage("netInternet") private var internet = "1.1.1.1"
    @AppStorage("netGoodPing") private var goodPing = 20.0
    @AppStorage("netPoorPing") private var poorPing = 50.0
    @AppStorage("netGoodJitter") private var goodJitter = 4.0
    @AppStorage("netPoorJitter") private var poorJitter = 12.0
    @AppStorage("netGoodLoss") private var goodLoss = 0.5
    @AppStorage("netPoorLoss") private var poorLoss = 2.0
    @AppStorage("host.address") private var address = ""
    @AppStorage("host.name") private var name = ""
    @AppStorage("host.basePort") private var basePort = 47989
    @AppStorage("host.port.web") private var webPort = 0
    @AppStorage("host.port.https") private var httpsPort = 0
    @AppStorage("host.port.http") private var httpPort = 0
    @AppStorage("host.port.rtsp") private var rtspPort = 0
    @AppStorage("host.lhmPort") private var lhmPort = 8085
    @AppStorage("host.vibepollo") private var vibepollo = true
    @AppStorage("host.lhm") private var lhm = false
    @AppStorage("host.prefer") private var prefer = "vibepollo"
    @AppStorage("host.interval") private var interval = 2
    @ObservedObject private var monitor = NetworkMonitor.shared
    @Local private var tokenDraft = ""
    @Local private var tokenSaved = !(HostDash.shared.savedToken ?? "").isEmpty
    @Local private var pendingRestart: DispatchWorkItem? = nil

    /// Restarts checks a second after you stop typing, not on every keystroke.
    private func restartSoon() {
        pendingRestart?.cancel()
        let work = DispatchWorkItem { MainActor.assumeIsolated { NetworkMonitor.shared.restart() } }
        pendingRestart = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>,
                        _ unit: String, step: Double = 1) -> some View {
        HStack {
            Text(title)
            Slider(value: value, in: range, step: step)
            Text(step < 1 ? String(format: "%.1f %@", value.wrappedValue, unit) : "\(Int(value.wrappedValue)) \(unit)")
                .monospacedDigit().frame(width: 60, alignment: .trailing)
        }
    }

    /// A port field: empty follows the base port (shown as the hint), or type your own.
    private func portField(_ title: String, _ value: Binding<Int>, auto: Int) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField(String(auto), value: Binding<Int?>(get: { value.wrappedValue == 0 ? nil : value.wrappedValue },
                                                       set: { value.wrappedValue = $0 ?? 0 }),
                      format: .number.grouping(.never))
                .multilineTextAlignment(.trailing)
                .frame(width: 100)
        }
    }

    var body: some View {
        Group {
            Section {
                Toggle("Stream Check", isOn: $monitorOn)
                Picker("When nothing is showing it", selection: $background) {
                    Text("Check every 10 s").tag("slow")
                    Text("Pause").tag("pause")
                    Text("Keep every second").tag("full")
                }
                Toggle("Test the router", isOn: $router)
                HStack {
                    Text("Internet test address")
                    Spacer()
                    TextField("1.1.1.1", text: $internet).frame(width: 180)
                }
            } header: {
                Text("Stream Check")
            } footer: {
                Text("Pings once a second. Your host is tested too once one is set.")
            }
            Section {
                slider("Good ping up to", $goodPing, 5...60, "ms")
                slider("Poor ping above", $poorPing, 20...200, "ms")
                slider("Good jitter up to", $goodJitter, 1...20, "ms")
                slider("Poor jitter above", $poorJitter, 3...50, "ms")
                slider("Good loss up to", $goodLoss, 0...5, "%", step: 0.5)
                slider("Poor loss above", $poorLoss, 0.5...10, "%", step: 0.5)
            } header: {
                Text("Streaming rating")
            }
            Section {
                HStack {
                    Text("Address")
                    Spacer()
                    TextField("192.168.1.20 or gaming-pc.local", text: $address).frame(width: 240)
                }
                HStack {
                    Text("Name")
                    Spacer()
                    TextField("Gaming PC", text: $name).frame(width: 240)
                }
                ForEach(monitor.discovered) { h in
                    HStack {
                        Image(systemName: "desktopcomputer").foregroundStyle(.secondary)
                        Text(h.name)
                        Text(h.address).foregroundStyle(.secondary)
                        Spacer()
                        Button("Use") {
                            address = h.address
                            name = h.name
                        }
                    }
                }
            } header: {
                Text("Host")
            } footer: {
                Text("Found automatically when Vibepollo announces itself on your network. Also works with IP addresses, .local names, and VPN addresses like Tailscale.")
            }
            Section {
                HStack {
                    Text("Base port")
                    Spacer()
                    TextField("47989", value: $basePort, format: .number.grouping(.never))
                        .multilineTextAlignment(.trailing).frame(width: 100)
                }
                portField("Web UI and API", $webPort, auto: basePort + 1)
                portField("Pairing / HTTPS", $httpsPort, auto: basePort - 5)
                portField("Server info", $httpPort, auto: basePort)
                portField("Stream setup (RTSP)", $rtspPort, auto: basePort + 21)
                HStack {
                    Text("LibreHardwareMonitor")
                    Spacer()
                    TextField("8085", value: $lhmPort, format: .number.grouping(.never))
                        .multilineTextAlignment(.trailing).frame(width: 100)
                }
                Button("Check Ports") { monitor.checkPorts() }
                    .disabled(address.isEmpty)
            } header: {
                Text("Ports")
            } footer: {
                Text("Vibepollo works out its ports from one base port (its \u{201C}port\u{201D} setting). Leave the others empty to follow it, or type any port yourself.")
            }
            Section {
                Toggle("Vibepollo", isOn: $vibepollo)
                HStack {
                    SecureField(tokenSaved ? "Replace the saved token" : "API token", text: $tokenDraft)
                    Button("Save") {
                        Keychain.set("vibepollo.token", tokenDraft)
                        HostDash.shared.tokenChanged(tokenDraft)
                        tokenSaved = !tokenDraft.isEmpty
                        tokenDraft = ""
                    }
                    .disabled(tokenDraft.isEmpty)
                }
                if tokenSaved {
                    HStack {
                        Label("Token saved in your Keychain", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                        Spacer()
                        Button("Remove") {
                            Keychain.set("vibepollo.token", nil)
                            HostDash.shared.tokenChanged(nil)
                            tokenSaved = false
                        }
                    }
                }
                Text("Vibepollo: \(monitor.vibepolloStatus)").font(.caption).foregroundStyle(.secondary)
                Toggle("LibreHardwareMonitor", isOn: $lhm)
                Text("LibreHardwareMonitor: \(monitor.lhmStatus)").font(.caption).foregroundStyle(.secondary)
                Picker("When both have a reading, use", selection: $prefer) {
                    Text("Vibepollo").tag("vibepollo")
                    Text("LibreHardwareMonitor").tag("lhm")
                }
                .pickerStyle(.segmented)
                Picker("Refresh every", selection: $interval) {
                    Text("1 second").tag(1)
                    Text("2 seconds").tag(2)
                    Text("5 seconds").tag(5)
                }
                Button("Forget Host Certificate") { monitor.forgetCertificate() }
            } header: {
                Text("Host stats")
            } footer: {
                Text("Vibepollo: in its Web UI, open API Tokens and create one that only allows reading host stats. LibreHardwareMonitor: on the PC, choose Options ▸ Remote Web Server ▸ Run. Forget the certificate after reinstalling Vibepollo.")
            }
            Section {
                Button("Allow Location to Show the Wi-Fi Name") { LocationPermission.shared.request() }
            } header: {
                Text("Wi-Fi")
            } footer: {
                Text("macOS only shares the Wi-Fi network's name with apps that have Location permission. Signal, channel and speed work without it.")
            }
        }
        .onChange(of: monitorOn) { monitor.restart() }
        .onChange(of: router) { monitor.restart() }
        .onChange(of: internet) { restartSoon() }
        .onChange(of: address) { restartSoon() }
        .onChange(of: name) { restartSoon() }
    }
}
