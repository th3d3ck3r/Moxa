import SwiftUI
import AppKit

// MARK: - Card

/// One stat, laid out like Vibepollo's Statistics cards: title, description, the big
/// session (or current) value, a graph with its scale, and min / samples / max.
struct HostMetricCard: View {
    let key: String
    var span = CardSpan()
    var rowStep: CGFloat = 0
    @ObservedObject private var dash = HostDash.shared
    @AppStorage("hostBigNumber") private var big = "session"
    @AppStorage("hostDescriptions") private var showDescription = true
    @AppStorage("hostMinMax") private var showMinMax = true
    @AppStorage("hostMarker") private var showMarker = true
    @AppStorage("hostWindow") private var window = 0
    @AppStorage("cardExtras") private var extrasOn = true

    private var showExtras: Bool { extrasOn && span.h >= 2 }

    var body: some View {
        let info = HostDash.info(key)
        let values = dash.windowed(key)
        let top = dash.scale(key)
        let color = dash.color(key)
        let warn = dash.warning(key)
        let shown = big == "session" ? dash.average(key) : dash.current[key]
        VStack(alignment: .leading, spacing: 8) {
            Text(info.title).font(.headline)
            if showDescription {
                Text(info.detail).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Spacer()
                Text(big == "session" ? "Full session" : "Now").font(.caption).foregroundStyle(.secondary)
                Text(HostDash.format(key, shown))
                    .font(.system(size: 26, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(warn ? StreamRating.poor.color : color)
            }
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    ForEach(0..<4, id: \.self) { _ in
                        Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
                        Spacer(minLength: 0)
                    }
                    Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
                }
                // A time window has fixed slots, so the line scrolls. "Whole session" redraws
                // its full history instead, without a glide.
                Sparkline(values: values.map { min($0 / top, 1) }, color: color,
                          capacity: window > 0 ? max(2, window / NetSettings.hostInterval) : max(values.count, 2),
                          glideSeconds: Double(NetSettings.hostInterval), glides: window > 0)
                    .padding(.vertical, 1)
                if showMarker && dash.sawStart && window == 0 && !values.isEmpty {
                    HStack(alignment: .top, spacing: 4) {
                        Rectangle().fill(color.opacity(0.7)).frame(width: 1)
                        Text("stream started").font(.caption2).foregroundStyle(.secondary)
                            .padding(.top, 16)
                        Spacer()
                    }
                }
                VStack(alignment: .leading) {
                    Text(HostDash.compact(key, top)).font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    Text("0").font(.caption2).foregroundStyle(.secondary)
                }
                .padding(.leading, 2)
                .offset(x: -2)
                .allowsHitTesting(false)
                .opacity(0.8)
            }
            .frame(height: 110 + max(0, CGFloat(span.h - 1) * rowStep - (showExtras ? 90 : 0)))
            if showMinMax {
                HStack {
                    Text("Min " + HostDash.format(key, values.min()))
                    Spacer()
                    Text("\(values.count) samples")
                    Spacer()
                    Text("Max " + HostDash.format(key, values.max()))
                }
                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            if showExtras {
                Divider().opacity(0.4)
                ExtraRows(rows: [("Average", HostDash.format(key, dash.average(key))),
                                 ("Now", HostDash.format(key, dash.current[key])),
                                 ("Peak", HostDash.format(key, (dash.series[key] ?? []).max())),
                                 ("Low", HostDash.format(key, (dash.series[key] ?? []).min()))])
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .moxaCard()
        .overlay {
            if warn {
                RoundedRectangle(cornerRadius: Custom.cornerRadius).stroke(StreamRating.poor.color.opacity(0.75), lineWidth: 1.5)
            }
        }
    }
}

// MARK: - Host tab

struct HostDashboardView: View {
    @ObservedObject private var dash = HostDash.shared
    @AppStorage("hostCards") private var cards = HostDash.defaultCards
    @AppStorage("hostColumns") private var columns = 0
    @AppStorage("hostCardSizes") private var hostSizes = ""
    @AppStorage("hostResizable") private var hostResizable = true
    @AppStorage("cardResize") private var resizeOn = true
    @AppStorage("cardPacking") private var packing = "tight"
    @AppStorage("cardShrink") private var shrinkOn = true
    @AppStorage("hostDescriptions") private var descriptions = true
    @AppStorage("scrollGutter") private var gutterSetting = "auto"
    @Local private var width: CGFloat = 800

    private var shownKeys: [String] {
        let all = cards.split(separator: ",").map(String.init).filter { dash.available($0) }
        return Detail.full(.host) ? all : Array(all.prefix(4))
    }
    private var rowHeight: CGFloat { descriptions ? 300 : 260 }
    private var spanCols: Int {
        let auto = columns == 0 ? max(1, Int((width + 14) / 274)) : columns
        guard !CardSettings.shrink else { return auto }
        return max(auto, shownKeys.map { CardSpans.span($0, in: hostSizes).w }.max() ?? 1)
    }

    private var infoLine: String {
        var parts: [String] = []
        if !dash.cpuModel.isEmpty { parts.append(dash.cpuModel) }
        if !dash.gpuModel.isEmpty { parts.append(dash.gpuModel) }
        if let ram = dash.ramTotal { parts.append(String(format: "%.0f GB RAM", ram / 1_073_741_824)) }
        if let vram = dash.vramTotal { parts.append(String(format: "%.0f GB VRAM", vram / 1_073_741_824)) }
        return parts.isEmpty ? "Live statistics from Vibepollo on your gaming PC." : parts.joined(separator: " · ")
    }

    private var grid: [GridItem] {
        columns == 0
            ? [GridItem(.adaptive(minimum: 260), spacing: 14)]
            : Array(repeating: GridItem(.flexible(), spacing: 14), count: columns)
    }

    private func chip(_ text: String) -> some View {
        Text(text).font(.caption.weight(.medium))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(Color.moxaCard))
            .overlay(Capsule().stroke(Color.moxaOutline))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    Header(title: NetSettings.hostName.isEmpty ? "Host" : NetSettings.hostName, subtitle: infoLine)
                    Spacer()
                    HStack(spacing: 6) {
                        Circle()
                            .fill(dash.status == "Connected" ? (dash.stream == nil ? Color.secondary : Color.green) : Color.orange)
                            .frame(width: 8, height: 8)
                        Text(dash.status != "Connected" ? "Waiting…"
                             : dash.stream == nil ? "Not streaming" : (dash.stream?.paused == true ? "Paused" : "Streaming"))
                            .font(.callout.weight(.medium))
                    }
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(Color.moxaCard))
                    .overlay(Capsule().stroke(Color.moxaOutline))
                }
                if let s = dash.stream {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            if !s.app.isEmpty { chip(s.app) }
                            if !s.client.isEmpty { chip("to " + s.client) }
                            if s.width > 0 { chip("\(s.width)×\(s.height)") }
                            if !s.codec.isEmpty { chip(s.codec + (s.hdr ? " HDR" : "")) }
                            if let t = s.targetFPS { chip("\(Int(t)) fps target") }
                            if let r = s.requestedMbps { chip(String(format: "%.0f Mbps requested", r)) }
                            if let e = s.encoderMbps { chip(String(format: "%.0f Mbps encoder", e)) }
                            chip(Duration.seconds(s.uptime).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))
                        }
                    }
                }
                let _ = Perf.drew("Host page")
                if let problem = dash.problem {
                    HStack(alignment: .top, spacing: 12) {
                        ProgressView().controlSize(.small)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Waiting for Vibepollo…").font(.headline)
                            Text(problem).font(.callout).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            if let tried = dash.lastTried {
                                Text("Last tried \(tried.formatted(.relative(presentation: .named)))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if dash.status == "Certificate changed" {
                            Button("Trust New Certificate") {
                                NetworkMonitor.shared.forgetCertificate()
                                UserDefaults.standard.removeObject(forKey: "host.pinMismatch")
                                dash.reconnect()
                            }
                        } else {
                            Button("Reconnect") { dash.reconnect() }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .moxaCard()
                }
                if CardSettings.resizable && hostResizable {
                    let cols = spanCols
                    let colStep = (width - 14 * CGFloat(cols - 1)) / CGFloat(cols) + 14
                    SpanGrid(columns: cols, spacing: 14, rowHeight: rowHeight, dense: CardSettings.dense) {
                        ForEach(shownKeys, id: \.self) { key in
                            let s = CardSpans.span(key, in: hostSizes)
                            HostMetricCard(key: key, span: s, rowStep: rowHeight + 14)
                                .cardSizing(s, colStep: colStep, rowStep: rowHeight + 14, spacing: 14) { new in
                                    CardSpans.set(key, new, in: &hostSizes)
                                }
                                .cardSpan(s)
                        }
                    }
                    .animation(Motion.spring, value: hostSizes)
                    .animation(Motion.spring, value: cols)
                } else {
                    LazyVGrid(columns: grid, alignment: .leading, spacing: 14) {
                        ForEach(shownKeys, id: \.self) { key in
                            HostMetricCard(key: key)
                        }
                    }
                }
                if dash.status == "Connected" && dash.stream == nil {
                    Text("Stream stats (encode latency, throughput, connection quality, frame rate) appear while you're streaming.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(24)
            .padding(.trailing, CardSettings.gutter)
            .onGeometryChange(for: CGFloat.self) { $0.size.width - 48 - CardSettings.gutter } action: { width = $0 }
        }
        .onAppear {
            NetworkMonitor.shared.start()
            HostDash.shared.viewers += 1
        }
        .onDisappear { HostDash.shared.viewers = max(0, HostDash.shared.viewers - 1) }
    }
}

// MARK: - Settings ▸ Host Dashboard

struct HostDashSettings: View {
    @ObservedObject private var dash = HostDash.shared
    @AppStorage("hostCards") private var cards = HostDash.defaultCards
    @AppStorage("hostBigNumber") private var big = "session"
    @AppStorage("hostDescriptions") private var descriptions = true
    @AppStorage("hostMinMax") private var minMax = true
    @AppStorage("hostMarker") private var marker = true
    @AppStorage("hostColumns") private var columns = 0
    @AppStorage("hostWindow") private var window = 0
    @AppStorage("hostColors") private var colors = "each"
    @AppStorage("hostWarnEnc") private var warnEnc = 10.0
    @AppStorage("hostWarnFps") private var warnFps = 0.9
    @AppStorage("hostWarnTemp") private var warnTemp = 85.0
    @AppStorage("hostWarnQual") private var warnQual = true
    @AppStorage("tbHostCards") private var tbHostCards = "vp.enc,vp.thr,vp.qual,vp.fps,vp.cpu,vp.gpu"

    private var cardChoices: [CustomChoice] {
        HostDash.metrics.map {
            CustomChoice(key: $0.key, title: $0.title + (dash.status == "Connected" && !dash.available($0.key)
                ? ($0.isStream ? " (while streaming)" : " (not reported by your host)") : ""))
        }
    }

    var body: some View {
        Group {
            Section {
                OrderedToggleList(raw: $cards, options: cardChoices, minimum: 0)
            } header: {
                Text("Cards")
            } footer: {
                Text("Tick cards to show and use the arrows to order them. Stats your host doesn't report stay hidden automatically.")
            }
            Section("Look") {
                Picker("Big number", selection: $big) {
                    Text("Full session").tag("session")
                    Text("Now").tag("now")
                }
                .pickerStyle(.segmented)
                Picker("Cards per row", selection: $columns) {
                    Text("Auto").tag(0)
                    Text("2").tag(2)
                    Text("3").tag(3)
                    Text("4").tag(4)
                }
                .pickerStyle(.segmented)
                Picker("Graph shows", selection: $window) {
                    Text("Whole session").tag(0)
                    Text("1 min").tag(60)
                    Text("5 min").tag(300)
                    Text("10 min").tag(600)
                }
                Picker("Colors", selection: $colors) {
                    Text("Each stat").tag("each")
                    Text("Accent").tag("accent")
                }
                .pickerStyle(.segmented)
                Toggle("Descriptions", isOn: $descriptions)
                Toggle("Min, samples and max", isOn: $minMax)
                Toggle("\u{201C}Stream started\u{201D} marker", isOn: $marker)
            }
            Section {
                HStack {
                    Text("Encode latency above")
                    Slider(value: $warnEnc, in: 2...40, step: 1)
                    Text("\(Int(warnEnc)) ms").monospacedDigit().frame(width: 50, alignment: .trailing)
                }
                HStack {
                    Text("Frame rate below")
                    Slider(value: $warnFps, in: 0.5...1, step: 0.05)
                    Text("\(Int((warnFps * 100).rounded()))%").monospacedDigit().frame(width: 50, alignment: .trailing)
                }
                HStack {
                    Text("Temperature above")
                    Slider(value: $warnTemp, in: 60...100, step: 1)
                    Text(formatTemp(warnTemp)).monospacedDigit().frame(width: 56, alignment: .trailing)
                }
                Toggle("Any connection-quality event", isOn: $warnQual)
            } header: {
                Text("Turn red when")
            } footer: {
                Text("Frame rate is compared with the stream's target. Cards, the Touch Bar and the menu bar all turn red.")
            }
            Section {
                OrderedToggleList(raw: $tbHostCards, options: HostDash.barChoices, minimum: 0)
            } header: {
                Text("Touch Bar Host tab")
            } footer: {
                Text("All of these are also choices for the Main, Custom and Game tabs, the Control Strip button and the menu bar.")
            }
        }
        .onChange(of: tbHostCards) { TouchBarController.shared.reloadBar() }
    }
}
