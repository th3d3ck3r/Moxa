import SwiftUI
import AppKit
import Darwin
import IOKit
import UniformTypeIdentifiers

@MainActor
final class StatusModel: ObservableObject {
    /// The live instance, used by the Touch Bar stats.
    static weak var current: StatusModel?
    @Published var cpu: [Double] = []
    /// History for each processor core (0...1), same length rules as `cpu`.
    @Published var cores: [[Double]] = []
    /// True while the Status page is on screen; heavier checks run more often then.
    var statusVisible = false
    // Temperatures (°C) and power (W) from the SMC; nil where this Mac doesn't report them.
    @Published var cpuTemp: Double?
    @Published var gpuTemp: Double?
    @Published var batteryTemp: Double?
    @Published var systemWatts: Double?
    @Published var inputWatts: Double?
    @Published var tempHistory: [Double] = []
    private var sensorsBusy = false
    /// Status cards currently scrolled into view.
    var onScreen: Set<StatusTile> = []
    func setOnScreen(_ tile: StatusTile, _ visible: Bool) {
        if visible { onScreen.insert(tile) } else { onScreen.remove(tile) }
    }
    private var diskBusy = false
    private var bluetoothBusy = false

    private func applySensors(_ r: SensorReader.Reading) {
        sensorsBusy = false
        cpuTemp = r.cpu
        gpuTemp = r.gpu
        batteryTemp = r.battery ?? battery?.celsius
        systemWatts = r.systemWatts
        inputWatts = r.inputWatts
        if let c = r.cpu {
            tempHistory.append(c)
            if tempHistory.count > Custom.historyCap { tempHistory.removeFirst() }
        }
        if let w = r.systemWatts {
            powerHistory.append(w)
            if powerHistory.count > Custom.historyCap { powerHistory.removeFirst() }
        }
    }
    @Published var powerHistory: [Double] = []
    private var prevCoreTicks: [[UInt32]] = []
    @Published var gpu: [Double] = []
    @Published var gpuAvailable = true
    @Published var netDown: [Double] = []   // bytes per second
    @Published var netUp: [Double] = []
    @Published var processes: [ProcInfo] = []
    @Published var diskRead: [Double] = []   // bytes per second
    @Published var diskWrite: [Double] = []
    @Published var battery: BatteryInfo?
    let batteryHistory = BatteryHistory()
    @Published var batteryBuckets: [BatteryBucket] = []
    @Published var thermal: ProcessInfo.ThermalState = .nominal
    @Published var btDevices: [BTDevice] = []
    private var btHID: [BTDevice] = []
    private var btProfiler: [BTDevice] = []
    private var btBusy = false
    private var prevIO: (read: UInt64, write: UInt64, time: TimeInterval)?
    private var prevNet: (rx: UInt64, tx: UInt64, time: TimeInterval)?
    private var tickCount = 0
    private var procBusy = false
    @Published var memUsed: UInt64 = 0
    @Published var memHistory: [Double] = []   // share of memory in use, last 60 s
    let memTotal = ProcessInfo.processInfo.physicalMemory
    @Published var diskFree: Int64 = 0
    @Published var diskTotal: Int64 = 0
    @Published var uptime: TimeInterval = 0

    private var prevTicks: (UInt32, UInt32, UInt32, UInt32)?
    private var timer: Timer?

    /// Re-checks Bluetooth devices right away (AirPods otherwise update once a minute).
    func refreshBluetooth() {
        btHID = BluetoothReader.hidDevices()
        btDevices = BluetoothReader.merge(hid: btHID, profiler: btProfiler)
        guard !btBusy else { return }
        btBusy = true
        Task.detached(priority: .userInitiated) {
            let found = BluetoothReader.profilerDevices()
            await MainActor.run {
                self.btProfiler = found
                withAnimation(Motion.spring) {
                    self.btDevices = BluetoothReader.merge(hid: self.btHID, profiler: found)
                }
                self.btBusy = false
            }
        }
    }

    private var interval: TimeInterval = 1

    init() {
        StatusModel.current = self
        start()
        // Restart the timer when "Take a reading every" changes in Customize.
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.restartIfIntervalChanged() }
        }
    }

    private func restartIfIntervalChanged() {
        guard Custom.updateInterval != interval else { return }
        stop()
        start()
    }

    func start() {
        guard timer == nil else { return }
        tick()
        interval = Custom.updateInterval
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func stop() { timer?.invalidate(); timer = nil }

    /// Results from background reads wait here and are applied together at the start of the
    /// next tick, so the Status page redraws once a second instead of once per result.
    private var waiting: [() -> Void] = []
    private func later(_ apply: @escaping () -> Void) { waiting.append(apply) }

    func tick() {
        Perf.mark("reading stats")
        defer { Perf.done() }
        let ready = waiting
        waiting = []
        for apply in ready { apply() }
        // CPU: compare tick counters with the previous sample.
        var load = host_cpu_load_info()
        var count = mach_msg_type_number_t(
            MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &load) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        if kr == KERN_SUCCESS {
            let t = load.cpu_ticks // user, system, idle, nice
            if let p = prevTicks {
                let user = Double(t.0 &- p.0), sys = Double(t.1 &- p.1)
                let idle = Double(t.2 &- p.2), nice = Double(t.3 &- p.3)
                let total = user + sys + idle + nice
                if total > 0 {
                    cpu.append((user + sys + nice) / total)
                    if cpu.count > Custom.historyCap { cpu.removeFirst() }
                }
            }
            prevTicks = t
        }

        // Per core: same method as overall CPU, one set of tick counters per core.
        var coreCount: natural_t = 0
        var coreInfo: processor_info_array_t?
        var coreInfoCount: mach_msg_type_number_t = 0
        if host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO,
                               &coreCount, &coreInfo, &coreInfoCount) == KERN_SUCCESS, let coreInfo {
            let n = Int(coreCount)
            var ticks: [[UInt32]] = []
            for i in 0..<n {
                let base = Int(CPU_STATE_MAX) * i
                ticks.append([
                    UInt32(bitPattern: coreInfo[base + Int(CPU_STATE_USER)]),
                    UInt32(bitPattern: coreInfo[base + Int(CPU_STATE_SYSTEM)]),
                    UInt32(bitPattern: coreInfo[base + Int(CPU_STATE_IDLE)]),
                    UInt32(bitPattern: coreInfo[base + Int(CPU_STATE_NICE)]),
                ])
            }
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: coreInfo),
                          vm_size_t(Int(coreInfoCount) * MemoryLayout<integer_t>.stride))
            if prevCoreTicks.count == n {
                var next = cores.count == n ? cores : Array(repeating: [Double](), count: n)
                for i in 0..<n {
                    let p = prevCoreTicks[i], c = ticks[i]
                    let user = Double(c[0] &- p[0]), sys = Double(c[1] &- p[1])
                    let idle = Double(c[2] &- p[2]), nice = Double(c[3] &- p[3])
                    let total = user + sys + idle + nice
                    next[i].append(total > 0 ? (user + sys + nice) / total : 0)
                    if next[i].count > Custom.historyCap { next[i].removeFirst() }
                }
                cores = next
            }
            prevCoreTicks = ticks
        }

        // Memory: active + wired + compressed pages.
        var vm = vm_statistics64()
        var vmCount = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let vr = withUnsafeMutablePointer(to: &vm) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(vmCount)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &vmCount)
            }
        }
        if vr == KERN_SUCCESS {
            let page = UInt64(sysconf(_SC_PAGESIZE))
            memUsed = (UInt64(vm.active_count) + UInt64(vm.wire_count) + UInt64(vm.compressor_page_count)) * page
            memHistory.append(Double(memUsed) / Double(max(memTotal, 1)))
            if memHistory.count > Custom.historyCap { memHistory.removeFirst() }
        }

        // Free space is slow for macOS to work out, so it's read in the background every
        // 30 seconds instead of on the main thread every tick.
        if (tickCount % 30 == 0 || diskTotal == 0) && !diskBusy {
            diskBusy = true
            Task.detached(priority: .utility) {
                let v = try? URL(fileURLWithPath: "/").resourceValues(
                    forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
                let free = v?.volumeAvailableCapacityForImportantUsage ?? 0
                let total = Int64(v?.volumeTotalCapacity ?? 0)
                await MainActor.run { self.later {
                    self.diskBusy = false
                    if total > 0 {
                        self.diskFree = free
                        self.diskTotal = total
                    }
                } }
            }
        }
        uptime = ProcessInfo.processInfo.systemUptime

        // Network: compare byte counters with the last sample.
        let net = NetReader.totals(), now = ProcessInfo.processInfo.systemUptime
        if let p = prevNet, net.rx >= p.rx, net.tx >= p.tx, now > p.time {
            netDown.append(Double(net.rx - p.rx) / (now - p.time))
            netUp.append(Double(net.tx - p.tx) / (now - p.time))
            if netDown.count > Custom.historyCap { netDown.removeFirst(); netUp.removeFirst() }
        }
        prevNet = (net.rx, net.tx, now)

        // Disk activity: bytes read and written by every drive since startup.
        let io = DiskIOReader.totals()
        if let p = prevIO, io.read >= p.read, io.write >= p.write, now > p.time {
            diskRead.append(Double(io.read - p.read) / (now - p.time))
            diskWrite.append(Double(io.write - p.write) / (now - p.time))
            if diskRead.count > Custom.historyCap { diskRead.removeFirst(); diskWrite.removeFirst() }
        }
        prevIO = (io.read, io.write, now)

        battery = BatteryReader.read()
        if let b = battery, tickCount % 60 == 0 {
            batteryHistory.record(b)
            batteryBuckets = batteryHistory.buckets(count: 288)  // 5-minute slots
        }
        thermal = ProcessInfo.processInfo.thermalState

        // Sensors are read in the background so the main thread (and the Touch Bar's
        // animations) never wait on the hardware controller.
        if Custom.sensorsOn && !sensorsBusy {
            sensorsBusy = true
            let hottest = Custom.cpuTempHottest
            Task.detached(priority: .utility) {
                let r = SensorReader.shared.read(hottest: hottest)
                await MainActor.run { self.later { self.applySensors(r) } }
            }
        }
        // Long-term history and daily data totals.
        LongHistory.shared.add(cpu: cpu.last ?? 0, mem: Double(memUsed) / Double(max(memTotal, 1)),
                               downRate: netDown.last ?? 0, upRate: netUp.last ?? 0,
                               seconds: Custom.updateInterval)
        // Controller light bar follows its battery (every 30 readings).
        if tickCount % 30 == 0 { DS4Reader.shared.applyLightBar() }
        // Battery health: once at launch, then every 10 minutes (stored once per day).
        if tickCount % 600 == 0, let b = battery { HealthHistory.shared.record(b) }

        // Bluetooth batteries: quick check every 10 s, AirPods-style check every 60 s.
        if tickCount % 10 == 0 && !bluetoothBusy {
            bluetoothBusy = true
            Task.detached(priority: .utility) {
                let found = BluetoothReader.hidDevices()
                await MainActor.run { self.later {
                    self.bluetoothBusy = false
                    self.btHID = found
                    let merged = BluetoothReader.merge(hid: found, profiler: self.btProfiler)
                    if merged != self.btDevices { self.btDevices = merged }
                } }
            }
        }
        // AirPods-style check: every minute on the Status page, every 5 minutes otherwise.
        if tickCount % (statusVisible && onScreen.contains(.bluetooth) ? 60 : 300) == 0 && !btBusy {
            btBusy = true
            Task.detached(priority: .utility) {
                let found = BluetoothReader.profilerDevices()
                await MainActor.run { self.later {
                    self.btProfiler = found
                    self.btDevices = BluetoothReader.merge(hid: self.btHID, profiler: found)
                    self.btBusy = false
                } }
            }
        }

        // Processes: every 2 seconds on the Status page, every 10 otherwise, off the main thread.
        tickCount += 1
        // Top apps: every 2 seconds while a card that shows them is on screen, otherwise
        // every 30 (kept fresh enough for "What's slowing me down?").
        let wantsApps = statusVisible && (!onScreen.isDisjoint(with: [.processes, .processor, .memory]) || (Look.soft && Soft.hero))
        if tickCount % (wantsApps ? 2 : 30) == 1 && !procBusy {
            procBusy = true
            Task.detached(priority: .utility) {
                let list = ProcReader.all()
                await MainActor.run { self.later {
                    self.processes = list
                    self.procBusy = false
                } }
            }
        }

        if let g = GPUReader.usage() {
            gpu.append(g)
            if gpu.count > Custom.historyCap { gpu.removeFirst() }
        } else {
            gpuAvailable = false
        }
    }
}

enum StatusTile: String, CaseIterable, Identifiable {
    case processor = "Processor", gpu = "Graphics", memory = "Memory", disk = "Startup Disk",
         network = "Network", diskActivity = "Disk Activity", processes = "Top Processes",
         battery = "Battery", bluetooth = "Bluetooth Batteries", thermal = "Thermal",
         cores = "Processor Cores", temps = "Temperatures & Power", health = "Battery Health",
         history = "History", data = "Data Usage",
         wifi = "Wi-Fi", streamCheck = "Stream Check", hostStats = "Host",
         fans = "Fans", uptime = "Uptime"
    var id: String { rawValue }
}

struct StatusView: View {
    @EnvironmentObject private var model: StatusModel
    @EnvironmentObject private var fanModel: FanModel
    /// 0 = Auto: fit as many columns as the window allows.
    @AppStorage("statusLayoutColumns") private var columns = 0
    @AppStorage("statusOrder") private var orderRaw = ""
    @Local private var dragging: StatusTile? = nil
    @AppStorage("statusHidden") private var hiddenRaw = ""
    @Local private var customizing = false
    @Local private var checking = false
    // Card sizes and layout settings (watched so the grid updates the moment they change).
    @AppStorage("cardSizes") private var sizesRaw = ""
    @Local private var scrolling = false
    @Environment(\.controlActiveState) private var activeState
    @AppStorage("graphsFrontOnly") private var frontOnly = false
    @AppStorage("cardResize") private var resizeOn = true
    @AppStorage("cardShrink") private var shrinkOn = true
    @AppStorage("cardPacking") private var packing = "tight"
    @AppStorage("cardMaxSpan") private var maxSpan = "3x3"
    @AppStorage("cardExtras") private var extrasOn = true
    @AppStorage("scrollGutter") private var gutterSetting = "auto"
    @AppStorage("cardDescriptions") private var descriptionsOn = true
    @AppStorage("soft") private var softOn = false
    @AppStorage("glass") private var glassOn = false
    @AppStorage("softHero") private var heroOn = true
    @AppStorage("capsuleCount") private var capsuleCount = 9
    @AppStorage("tickCount") private var tickCount = 26
    @AppStorage("cardFooter") private var footerOn = true

    /// Plain-English descriptions, like the Host cards.
    private static let details: [StatusTile: String] = [
        .processor: "How busy your Mac's processor is.",
        .gpu: "How busy the graphics chip is.",
        .memory: "Memory your apps are using right now.",
        .disk: "Free space on your startup disk.",
        .network: "Download and upload speed right now.",
        .diskActivity: "How fast your disk is reading and writing.",
        .processes: "The apps using the most right now.",
        .battery: "Charge level over the last day.",
        .bluetooth: "Battery levels of connected accessories.",
        .thermal: "Whether your Mac is slowing itself down to cool off.",
        .fans: "How fast the fans are spinning.",
        .uptime: "How long since your Mac last restarted.",
        .cores: "Each processor core on its own.",
        .temps: "Temperatures and how much power your Mac is using.",
        .health: "Battery capacity compared with new, over time.",
        .history: "Average activity over the last day or week.",
        .data: "How much data you've downloaded and uploaded.",
        .wifi: "Signal strength and connection details.",
        .streamCheck: "Ping, jitter and loss for game streaming.",
        .hostStats: "Live stats from your gaming PC.",
    ]

    /// Description, average, min/max footer, graph scale and warning for a card.
    private func meta(_ tile: StatusTile) -> CardMeta {
        let n = Custom.statusSamples
        func pct(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }
        func avg(_ v: [Double]) -> Double { v.isEmpty ? 0 : v.reduce(0, +) / Double(v.count) }
        func graph(_ v: [Double], _ f: (Double) -> String, top: String) -> CardMeta {
            var m = CardMeta()
            if !v.isEmpty {
                m.average = f(avg(v))
                m.footer = ["Min " + f(v.min() ?? 0), "\(v.count) samples", "Max " + f(v.max() ?? 0)]
            }
            m.scaleTop = top
            return m
        }
        var m: CardMeta
        switch tile {
        case .processor:
            let v = Custom.tail(model.cpu, n)
            m = graph(v, pct, top: "100%")
            m.warn = (v.last ?? 0) >= 0.9
        case .gpu:
            let v = Custom.tail(model.gpu, n)
            m = graph(v, pct, top: "100%")
            m.warn = (v.last ?? 0) >= 0.9
        case .network, .diskActivity:
            let a = Custom.tail(tile == .network ? model.netDown : model.diskRead, n)
            let b = Custom.tail(tile == .network ? model.netUp : model.diskWrite, n)
            let (x, y) = tile == .network ? ("↓", "↑") : ("R", "W")
            m = CardMeta()
            if !a.isEmpty {
                m.average = "\(x) \(formatRate(avg(a)))   \(y) \(formatRate(avg(b)))"
                m.footer = ["Peak \(x) " + formatRate(a.max() ?? 0), "\(a.count) samples", "Peak \(y) " + formatRate(b.max() ?? 0)]
            }
            m.scaleTop = formatRate(max(a.max() ?? 0, b.max() ?? 0))
        case .memory:
            m = CardMeta()
            m.label = "Used"
            m.warn = Double(model.memUsed) / Double(max(model.memTotal, 1)) >= 0.9
        case .disk:
            m = CardMeta()
            m.label = "Free"
            m.warn = Double(model.diskFree) / Double(max(model.diskTotal, 1)) < 0.1
        default:
            m = CardMeta()
        }
        m.detail = StatusView.details[tile] ?? ""
        m.stat = Studio.statKey(tile)
        m.icon = Studio.symbol(tile)
        return m
    }

    private func span(_ tile: StatusTile) -> CardSpan { CardSpans.span(tile.rawValue, in: sizesRaw) }

    /// Columns for this width; with shrinking off, enough columns for the widest card.
    private func gridCount(_ width: CGFloat) -> Int {
        let base = columnCount(for: width)
        guard !CardSettings.shrink else { return base }
        return max(base, visible.map { span($0).w }.max() ?? 1)
    }

    /// Graphs grow with the card; when extra details are shown, they share the space.
    private func graphHeight(_ tile: StatusTile) -> CGFloat {
        let base: CGFloat = columns == 1 ? 96 : 48
        let extraRows = CGFloat(span(tile).h - 1) * (CardLook.statusRow + 12)
        return base + (extraView(tile) == nil ? extraRows : max(0, extraRows - 120))
    }

    /// With no extra details below it, a graph may grow to fill any spare room in its card,
    /// so the line and the grid lines always cover the same area.
    private func graphMax(_ tile: StatusTile) -> CGFloat {
        CardSettings.extras && span(tile).h >= 2 ? graphHeight(tile) : .infinity
    }

    /// Extra details for cards two or more rows tall.
    private func extraView(_ tile: StatusTile) -> AnyView? {
        guard CardSettings.extras, span(tile).h >= 2 else { return nil }
        func pct(_ v: Double?) -> String { v.map { "\(Int(($0 * 100).rounded()))%" } ?? "—" }
        let samples = Custom.statusSamples
        switch tile {
        case .processor:
            let top = model.processes.sorted { $0.cpu > $1.cpu }.prefix(5)
            guard !top.isEmpty else { return nil }
            return AnyView(ExtraRows(rows: top.map { ($0.name, String(format: "%.0f%%", $0.cpu)) }))
        case .memory:
            let top = model.processes.sorted { $0.memory > $1.memory }.prefix(5)
            guard !top.isEmpty else { return nil }
            return AnyView(ExtraRows(rows: top.map { ($0.name, formatMemory($0.memory)) }))
        case .gpu:
            let g = Custom.tail(model.gpu, samples)
            guard !g.isEmpty else { return nil }
            return AnyView(ExtraRows(rows: [("Average", pct(g.reduce(0, +) / Double(g.count))), ("Peak", pct(g.max()))]))
        case .cores:
            guard !model.cores.isEmpty else { return nil }
            return AnyView(ExtraRows(rows: model.cores.enumerated().prefix(12).map { ("Core \($0.offset + 1)", pct($0.element.last)) }))
        case .battery:
            guard let b = model.battery else { return nil }
            var rows: [(String, String)] = []
            if let h = b.health { rows.append(("Health", pct(h))) }
            if let c = b.cycles { rows.append(("Cycles", "\(c)")) }
            if let w = b.watts { rows.append((w >= 0 ? "Charging at" : "Using", String(format: "%.1f W", abs(w)))) }
            return rows.isEmpty ? nil : AnyView(ExtraRows(rows: rows))
        case .network:
            var rows: [(String, String)] = []
            if let today = LongHistory.shared.days.last {
                rows.append(("Today ↓", formatBytes(Int64(today.down))))
                rows.append(("Today ↑", formatBytes(Int64(today.up))))
            }
            let down = Custom.tail(model.netDown, samples), up = Custom.tail(model.netUp, samples)
            rows.append(("Peak ↓", formatRate(down.max() ?? 0)))
            rows.append(("Peak ↑", formatRate(up.max() ?? 0)))
            return AnyView(ExtraRows(rows: rows))
        case .diskActivity:
            let r = Custom.tail(model.diskRead, samples), w = Custom.tail(model.diskWrite, samples)
            return AnyView(ExtraRows(rows: [("Peak read", formatRate(r.max() ?? 0)), ("Peak write", formatRate(w.max() ?? 0))]))
        default:
            return nil
        }
    }

    private var hidden: Set<String> { Set(hiddenRaw.split(separator: ",").map(String.init)) }
    /// Cards in your saved order; any new card types are added at the end.
    private var order: [StatusTile] {
        let saved = orderRaw.split(separator: ",").compactMap { StatusTile(rawValue: String($0)) }
        return saved + StatusTile.allCases.filter { !saved.contains($0) }
    }
    private var orderBinding: Binding<[StatusTile]> {
        Binding(get: { order }, set: { orderRaw = $0.map(\.rawValue).joined(separator: ",") })
    }
    private var visible: [StatusTile] { order.filter { !hidden.contains($0.rawValue) } }

    /// Auto: as many 300-pt-wide columns as fit. Working this out ourselves (instead of
    /// letting the grid do it silently) means a change in column count can be animated.
    private func columnCount(for width: CGFloat) -> Int {
        guard columns == 0 else { return columns }
        return max(1, min(max(visible.count, 1), Int((width + 12) / 312)))
    }

    private func gridColumns(for width: CGFloat) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: columnCount(for: width))
    }

    private func binding(for tile: StatusTile) -> Binding<Bool> {
        Binding(get: { !hidden.contains(tile.rawValue) },
                set: { show in
                    var h = hidden
                    if show { h.remove(tile.rawValue) } else { h.insert(tile.rawValue) }
                    hiddenRaw = h.sorted().joined(separator: ",")
                })
    }

    private var uptimeText: String {
        let f = DateComponentsFormatter()
        f.allowedUnits = [.day, .hour, .minute]
        f.unitsStyle = .abbreviated
        return f.string(from: model.uptime) ?? "—"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                Header(title: "Status", subtitle: "Live readings, updated every second. Drag cards to rearrange them.")
                    .onAppear { model.statusVisible = true }
                    .onDisappear { model.statusVisible = false }
                Spacer()
                Button("What's slowing me down?") { checking.toggle() }
                    .popover(isPresented: $checking, arrowEdge: .bottom) { SlowdownView(model: model) }
                Button(hiddenRaw.isEmpty ? "Customize" : "Add Card") { customizing.toggle() }
                    .popover(isPresented: $customizing, arrowEdge: .bottom) { customizeForm }
            }

            if visible.isEmpty {
                Text("No graphs shown. Choose Customize to pick which ones appear.")
                    .foregroundStyle(.secondary)
            }

            let _ = Perf.drew("Status page")
            if softOn && !glassOn && heroOn {
                SoftHero(model: model)
            } else if Studio.on && Studio.hero != "off" {
                StudioHero(model: model).appearIn()
            }
            GeometryReader { geo in
            // The scroll bar gets its own lane (gutter), and a little room all round lets the
            // hover effect grow without being clipped.
            let gridWidth = max(geo.size.width - CardSettings.gutter - 8, 200)
            let cols = gridCount(gridWidth)
            let colStep = (gridWidth - 12 * CGFloat(cols - 1)) / CGFloat(cols) + 12
            ScrollView(CardSettings.shrink ? .vertical : [.vertical, .horizontal]) {
                SpanGrid(columns: cols, spacing: 12, rowHeight: CardLook.statusRow, dense: CardSettings.dense) {
                    ForEach(visible) { tile in
                        tileView(tile)
                            .environment(\.cardExtra, extraView(tile))
                            .environment(\.cardMeta, meta(tile))
                            .onScrollVisibilityChange(threshold: 0.05) { model.setOnScreen(tile, $0) }
                            .environment(\.cardLive, model.onScreen.contains(tile) && !scrolling
                                         && !(frontOnly && activeState == .inactive))
                            .appearIn(delay: Double(visible.firstIndex(of: tile) ?? 0) * 0.035)
                            .opacity(dragging == tile ? 0.35 : 1)
                            .scaleEffect(dragging == tile ? 0.96 : 1)
                            .overlay(
                                RoundedRectangle(cornerRadius: Custom.cornerRadius)
                                    .stroke(Color.crimson, lineWidth: dragging == tile ? 2 : 0)
                            )
                            .onDrag {
                                dragging = tile
                                return NSItemProvider(object: tile.rawValue as NSString)
                            }
                            .onDrop(of: [UTType.text],
                                    delegate: TileDropDelegate(target: tile, order: orderBinding, dragging: $dragging))
                            .cardSizing(span(tile), colStep: colStep, rowStep: CardLook.statusRow + 12) { new in
                                CardSpans.set(tile.rawValue, new, in: &sizesRaw)
                            }
                            .cardSpan(span(tile))
                    }
                }
                .frame(minWidth: CardSettings.shrink ? nil : CGFloat(cols) * 240)
                .animation(Motion.spring, value: visible)
                .animation(Motion.spring, value: dragging)
                // Cards glide to their new spots when the window or a card changes size.
                .animation(Motion.spring, value: cols)
                .animation(Motion.spring, value: sizesRaw)
                .padding(4)
                .padding(.trailing, CardSettings.gutter)
                .padding(.bottom, 8)
            }
            // Graphs stop sliding while you scroll, and catch up when you stop.
            .onScrollPhaseChange { _, phase in scrolling = phase != .idle }
            // Dropping outside a card still ends the drag cleanly.
            .onDrop(of: [UTType.text], isTargeted: nil) { _ in
                withAnimation(Motion.spring) { dragging = nil }
                return true
            }
            }
        }
        .padding(24)
    }

    private static let icons: [StatusTile: String] = [
        .processor: "cpu", .gpu: "square.stack.3d.up", .memory: "memorychip", .disk: "internaldrive",
        .network: "network", .diskActivity: "arrow.up.arrow.down.circle", .processes: "list.bullet",
        .battery: "battery.75percent", .bluetooth: "headphones", .thermal: "thermometer.medium",
        .cores: "square.grid.3x3", .temps: "bolt", .health: "heart.text.square", .history: "clock.arrow.circlepath",
        .data: "chart.bar", .wifi: "wifi", .streamCheck: "gamecontroller", .hostStats: "desktopcomputer",
        .fans: "fan", .uptime: "timer",
    ]

    private func cardRow(_ tile: StatusTile) -> some View {
        HStack(spacing: 10) {
            Image(systemName: StatusView.icons[tile] ?? "square")
                .frame(width: 22)
                .foregroundStyle(Color.crimson)
            VStack(alignment: .leading, spacing: 1) {
                Text(tile.rawValue).font(.callout.weight(.medium))
                Text(StatusView.details[tile] ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: binding(for: tile))
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
        }
        .padding(.vertical, 3)
    }

    private var customizeForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Cards").font(.headline)
            HStack {
                Text("Columns")
                Spacer()
                Picker("", selection: $columns) {
                    Text("Auto").tag(0)
                    ForEach(1...4, id: \.self) { Text("\($0)").tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    let more = StatusTile.allCases.filter { hidden.contains($0.rawValue) }
                    Text("Showing").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(visible) { cardRow($0) }
                    if !more.isEmpty {
                        Text("More cards").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            .padding(.top, 8)
                        ForEach(more) { cardRow($0) }
                    }
                }
                .padding(.trailing, 6)
                .animation(Motion.quick, value: hiddenRaw)
            }
            .frame(maxHeight: 420)
            Divider()
            HStack(alignment: .top, spacing: 12) {
                Text("Auto fits the cards to the window. Drag cards on the page to reorder them.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Reset Layout") { columns = 0; hiddenRaw = ""; orderRaw = "" }
            }
        }
        .padding(16)
        .frame(width: 340)
    }

    @ViewBuilder private func tileView(_ tile: StatusTile) -> some View {
        switch tile {
        case .processor:
            Tile(title: "Processor", value: "\(Int((model.cpu.last ?? 0) * 100))%") {
                Sparkline(values: Custom.tail(model.cpu, Custom.statusSamples),
                          color: Custom.statColor("cpu", level: model.cpu.last),
                          capacity: Custom.statusSamples).frame(minHeight: graphHeight(tile), maxHeight: graphMax(tile)).layoutPriority(1)
            }
        case .gpu:
            Tile(title: "Graphics",
                 value: model.gpu.last.map { "\(Int($0 * 100))%" } ?? "Not available") {
                Sparkline(values: Custom.tail(model.gpu, Custom.statusSamples),
                          color: Custom.statColor("gpu", level: model.gpu.last),
                          capacity: Custom.statusSamples).frame(minHeight: graphHeight(tile), maxHeight: graphMax(tile)).layoutPriority(1)
            }
        case .memory:
            Tile(title: "Memory in use",
                 value: "\(formatMemory(Int64(model.memUsed))) of \(formatMemory(Int64(model.memTotal)))") {
                ProgressView(value: Double(model.memUsed), total: Double(max(model.memTotal, 1)))
                    .tint(Custom.statColor("mem", level: Double(model.memUsed) / Double(max(model.memTotal, 1))))
            }
        case .disk:
            Tile(title: "Startup disk free",
                 value: "\(formatBytes(model.diskFree)) of \(formatBytes(model.diskTotal))") {
                ProgressView(value: Double(model.diskTotal - model.diskFree),
                             total: Double(max(model.diskTotal, 1)))
                    .tint(Custom.statColor("disk", level: nil))
            }
        case .network:
            Tile(title: "Network",
                 value: "↓ \(formatRate(model.netDown.last ?? 0))   ↑ \(formatRate(model.netUp.last ?? 0))") {
                NetworkChart(down: Custom.tail(model.netDown, Custom.statusSamples),
                             up: Custom.tail(model.netUp, Custom.statusSamples), capacity: Custom.statusSamples,
                             color: Custom.statColor("net", level: nil))
                    .frame(minHeight: graphHeight(tile), maxHeight: graphMax(tile)).layoutPriority(1)
            }
        case .diskActivity:
            Tile(title: "Disk Activity",
                 value: "R \(formatRate(model.diskRead.last ?? 0))   W \(formatRate(model.diskWrite.last ?? 0))") {
                NetworkChart(down: Custom.tail(model.diskRead, Custom.statusSamples),
                             up: Custom.tail(model.diskWrite, Custom.statusSamples), capacity: Custom.statusSamples,
                             color: Custom.statColor("disk", level: nil))
                    .frame(minHeight: graphHeight(tile), maxHeight: graphMax(tile)).layoutPriority(1)
            }
        case .battery:
            if let b = model.battery {
                Tile(title: "Battery", value: "\(Int((b.percent * 100).rounded()))%",
                     accessory: AnyView(Text(b.timeText ?? b.stateText).font(.caption).foregroundStyle(.secondary))) {
                    VStack(alignment: .leading, spacing: 10) {
                        BatteryLevelChart(buckets: Custom.lastHours(model.batteryBuckets, Custom.batStatusHours),
                                          hours: Custom.batStatusHours).hostGrid("100%")
                        BatteryDetails(battery: b)
                    }
                }
            } else {
                Tile(title: "Battery", value: "No battery") {
                    Text("This Mac runs on mains power only.").font(.caption).foregroundStyle(.secondary)
                }
            }
        case .bluetooth:
            Tile(title: "Bluetooth Batteries",
                 value: model.btDevices.isEmpty ? "None connected"
                     : model.btDevices.count == 1 ? model.btDevices[0].name : "\(model.btDevices.count) devices",
                 accessory: AnyView(Button { model.refreshBluetooth() } label: {
                     Image(systemName: "arrow.clockwise")
                 }
                 .buttonStyle(.borderless)
                 .help("Check for devices now"))) {
                VStack(alignment: .leading, spacing: 6) {
                    BluetoothDevices(devices: model.btDevices)
                    if UserDefaults.standard.bool(forKey: "showDiagnostics"),
                       DS4Reader.shared.devicesSeen > 0
                        || model.btDevices.contains(where: { $0.symbol == "gamecontroller" }) {
                        Text(DS4Reader.shared.debugText)
                            .font(.caption2).foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
        case .temps:
            Tile(title: "Temperatures & Power", value: formatTemp(model.cpuTemp)) {
                VStack(alignment: .leading, spacing: 8) {
                    Sparkline(values: Custom.tail(model.tempHistory, Custom.statusSamples).map { $0 / 110 },
                              color: Custom.statColor("temp", level: (model.cpuTemp ?? 0) / 100),
                              capacity: Custom.statusSamples)
                        .frame(height: 40).hostGrid(formatTemp(110))
                    SensorRows(model: model)
                }
            }
        case .wifi:
            Tile(title: "Wi-Fi", value: NetworkMonitor.shared.wifi.map { "\($0.quality)%" } ?? "Off") {
                WiFiCardBody(monitor: NetworkMonitor.shared)
            }
        case .streamCheck:
            Tile(title: "Stream Check", value: NetworkMonitor.shared.overall.title) {
                StreamCheckBody(monitor: NetworkMonitor.shared)
            }
        case .hostStats:
            Tile(title: "Host", value: NetworkMonitor.shared.value("hgpu").text + " GPU") {
                HostBody(monitor: NetworkMonitor.shared, compact: true)
            }
        case .history:
            Tile(title: "History", value: "") { HistoryChart().hostGrid("100%") }
        case .data:
            Tile(title: "Data Usage", value: todayDataText() + " today") { DataUsageView() }
        case .health:
            Tile(title: "Battery Health",
                 value: model.battery?.health.map { "\(Int(($0 * 100).rounded()))%" } ?? "—") {
                VStack(alignment: .leading, spacing: 6) {
                    HealthChart(entries: HealthHistory.shared.entries).hostGrid("100%")
                    if let cycles = model.battery?.cycles {
                        Text("\(cycles) charge cycles").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        case .cores:
            Tile(title: "Processor Cores",
                 value: model.cores.isEmpty ? "Measuring…" : "\(model.cores.count) cores") {
                if Custom.coresCombined {
                    MultiCoreGraph(cores: model.cores, samples: Custom.statusSamples).frame(height: 110).hostGrid("100%")
                } else {
                    CoreGrid(cores: model.cores, samples: Custom.statusSamples)
                }
            }
        case .thermal:
            Tile(title: "Thermal Pressure", value: model.thermal.title) {
                ThermalGauge(state: model.thermal)
            }
        case .processes:
            Tile(title: "Top Processes", value: "\(model.processes.count) running",
                 accessory: AnyView(ProcessSortPicker())) {
                TopProcesses(processes: model.processes)
            }
        case .fans:
            Tile(title: "Fans",
                 value: fanModel.fans.isEmpty ? "None"
                     : fanModel.fans.allSatisfy({ $0.actual < 1 }) ? "Stopped (cool)"
                     : fanModel.fans.map { "\(Int($0.actual))" }.joined(separator: " / ") + " rpm") {
                FanControls(showLabels: fanModel.fans.count > 1)
            }
        case .uptime:
            Tile(title: "Up for", value: uptimeText) {
                Text("Since the last restart").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct Tile<Content: View>: View {
    let title: String
    let value: String
    var accessory: AnyView? = nil
    @ViewBuilder var content: Content
    @Local var hovering = false
    @Environment(\.cardExtra) private var extra
    @Environment(\.cardMeta) private var meta
    @AppStorage("cardHover") private var hoverStyle = "grow"
    @AppStorage("cardDescriptions") private var descriptions = true
    @AppStorage("cardBigNumber") private var bigNumber = "now"
    @AppStorage("cardFooter") private var showFooter = true
    @AppStorage("cardGrid") private var showGrid = true

    private var useAverage: Bool { bigNumber == "average" && meta?.average != nil }
    private var bigLabel: String? { meta?.label ?? (meta?.average != nil ? (useAverage ? "Average" : "Now") : nil) }

    private var lit: Bool { hovering && hoverStyle != "none" }

    // MARK: Studio looks (Dusk Glass, Smoke and your own)

    private var studio: Bool { Studio.on }
    private var cardColor: Color { Studio.color(meta?.stat) }
    private var symbol: String { meta?.icon ?? "circle" }
    /// The icon in front of the title, unless the color band already shows it.
    private var showsIcon: Bool { studio && meta?.icon != nil && !Studio.band }

    private var numberColor: Color {
        if meta?.warn == true { return StreamRating.poor.color }
        guard studio else { return Color.crimson }
        switch Studio.number {
        case "card": return cardColor
        case "accent": return Color.crimson
        default: return Color.primary
        }
    }

    private var numberText: some View {
        Text(useAverage ? (meta?.average ?? value) : value)
            .font(.system(size: 24, weight: .semibold)).monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.5)
            .foregroundStyle(numberColor)
            .numericTransition()
            .animation(Motion.smooth, value: value)
    }

    @ViewBuilder private var detailText: some View {
        if descriptions, let d = meta?.detail, !d.isEmpty {
            Text(d).font(.caption).foregroundStyle(.secondary).lineLimit(2)
        }
    }

    /// Title, description and big number, in the order the look asks for.
    @ViewBuilder private var head: some View {
        if studio && Studio.band && meta?.icon != nil {
            StudioBand(symbol: symbol, color: cardColor)
        }
        switch studio ? Studio.order : "moxa" {
        case "numberFirst":
            // Smoke: icon, then the number, then a small title.
            HStack(alignment: .top) {
                if showsIcon { StudioIcon(symbol: symbol, color: cardColor) }
                Spacer()
                if let accessory { accessory }
            }
            VStack(alignment: .leading, spacing: 1) {
                numberText
                Text(bigLabel.map { "\(title) · \($0)" } ?? title)
                    .font(.caption).foregroundStyle(.secondary)
                detailText
            }
        case "iconBeside":
            // Icon next to the number, with the title under the number.
            HStack(alignment: .top) {
                HStack(spacing: 8) {
                    if showsIcon { StudioIcon(symbol: symbol, color: cardColor) }
                    VStack(alignment: .leading, spacing: 0) {
                        numberText
                        Text(title).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if let accessory { accessory }
            }
            detailText
        default:
            // Like the Host cards: title and description, then a labelled big number.
            HStack(alignment: .top) {
                HStack(alignment: .top, spacing: 6) {
                    if showsIcon { StudioIcon(symbol: symbol, color: cardColor) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.headline)
                        detailText
                    }
                }
                Spacer()
                if let accessory { accessory }
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Spacer(minLength: 0)
                if let bigLabel { Text(bigLabel).font(.caption).foregroundStyle(.secondary) }
                numberText
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            head
            Spacer(minLength: 4)
            // The grid sits behind the graph and takes the graph's exact size, so 0 and 100%
            // line up with the line. (It used to stretch to the card's height on its own.)
            content
                .animation(Motion.smooth, value: value) // bars glide to new readings
                .background(alignment: .topLeading) {
                    if showGrid, let top = meta?.scaleTop { GraphGrid(top: top) }
                }
            if showFooter, let f = meta?.footer, f.count == 3 {
                HStack {
                    Text(f[0])
                    Spacer()
                    Text(f[1])
                    Spacer()
                    Text(f[2])
                }
                .font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            }
            if let extra {
                Divider().opacity(0.4)
                extra
            }
        }
        .padding(Custom.cardPadding)
        // Fills its grid cell, so rows line up and bigger cards fill their whole span.
        .frame(maxWidth: .infinity, minHeight: CardLook.statusRow, maxHeight: .infinity, alignment: .topLeading)
        .background {
            // Lavender's pastel shading in the card's own color.
            if studio && Studio.cardTint > 0.01 {
                LinearGradient(colors: [cardColor.opacity(0.04), cardColor.opacity(Studio.cardTint * 0.45)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .clipShape(RoundedRectangle(cornerRadius: Custom.cornerRadius, style: .continuous))
            }
        }
        .background {
            // Smoke's faint glow in the top corner.
            if studio && Studio.glow {
                RadialGradient(colors: [Color(nsColor: Studio.glowNS).opacity(0.28), .clear],
                               center: .topTrailing, startRadius: 0, endRadius: 150)
                    .clipShape(RoundedRectangle(cornerRadius: Custom.cornerRadius, style: .continuous))
            }
        }
        .moxaSurface(Custom.cornerRadius)
        .overlay(RoundedRectangle(cornerRadius: Custom.cornerRadius)
            .stroke(meta?.warn == true ? StreamRating.poor.color.opacity(0.75)
                    : (lit ? Color.crimson.opacity(0.75) : Color.moxaOutline), lineWidth: lit || meta?.warn == true ? 1.5 : 1))
        .shadow(color: Color.crimson.opacity(lit ? (hoverStyle == "lift" ? 0.32 : 0.22) : 0),
                radius: lit ? (hoverStyle == "lift" ? 16 : 12) : 0, y: lit ? (hoverStyle == "lift" ? 6 : 4) : 0)
        // Grow enlarges the card; Lift only brightens and shadows it, so it never changes size.
        .scaleEffect(lit && hoverStyle == "grow" && !Motion.reduce ? 1.012 : 1)
        .onHover { inside in withAnimation(Motion.quick) { hovering = inside } }
    }
}

/// Reads overall GPU use from the graphics driver's statistics (no admin rights needed).
enum GPUReader {
    static func usage() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"),
                                           &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var best: Double?
        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            if let prop = IORegistryEntryCreateCFProperty(entry, "PerformanceStatistics" as CFString,
                                                          kCFAllocatorDefault, 0)?.takeRetainedValue(),
               let stats = prop as? [String: Any],
               let value = (stats["Device Utilization %"] ?? stats["GPU Activity(%)"]) as? NSNumber {
                best = max(best ?? 0, min(1, value.doubleValue / 100))
            }
            IOObjectRelease(entry)
            entry = IOIteratorNext(iterator)
        }
        return best
    }
}

// MARK: - Network

private let rateFormatter: ByteCountFormatter = {
    let f = ByteCountFormatter()
    f.countStyle = .file
    f.allowsNonnumericFormatting = false   // "0 KB/s", not "Zero KB/s"
    f.allowedUnits = [.useKB, .useMB, .useGB]   // never "bytes"
    return f
}()

func formatRate(_ bytesPerSecond: Double) -> String {
    rateFormatter.string(fromByteCount: Int64(max(0, bytesPerSecond))) + "/s"
}

/// Total bytes in and out across Wi-Fi, Ethernet and cellular interfaces.
enum NetReader {
    static func totals() -> (rx: UInt64, tx: UInt64) {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return (0, 0) }
        defer { freeifaddrs(head) }
        var rx: UInt64 = 0, tx: UInt64 = 0
        var cur = head
        while let p = cur {
            let ifa = p.pointee
            let name = String(cString: ifa.ifa_name)
            if let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK),
               let data = ifa.ifa_data, name.hasPrefix("en") || name.hasPrefix("pdp_ip") {
                let d = data.assumingMemoryBound(to: if_data.self).pointee
                rx += UInt64(d.ifi_ibytes)
                tx += UInt64(d.ifi_obytes)
            }
            cur = ifa.ifa_next
        }
        return (rx, tx)
    }
}

/// The line itself, with an animatable sideways shift so each new reading glides in.
/// With `closed`, the shape runs down to the bottom edge for a filled area.
struct SparkShape: Shape {
    var values: [Double]
    var capacity: Int
    var shift: CGFloat
    var closed = false
    var animatableData: CGFloat {
        get { shift }
        set { shift = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard values.count > 1 else { return p }
        // A card is a few hundred pixels wide, so more than 160 points can't be seen. Long
        // histories (up to 2,016 points) are averaged down first; drawing them all, as smooth
        // curves, every second was the main thing stalling the window.
        var values = self.values, capacity = self.capacity
        let limit = 160
        if values.count > limit {
            let group = Int((Double(values.count) / Double(limit)).rounded(.up))
            var fewer: [Double] = []
            fewer.reserveCapacity(values.count / group + 1)
            var i = 0
            while i < values.count {
                let end = min(i + group, values.count)
                var sum = 0.0
                for j in i..<end { sum += values[j] }
                fewer.append(sum / Double(end - i))
                i = end
            }
            capacity = Int((Double(max(capacity, values.count)) / Double(group)).rounded(.up))
            values = fewer
        }
        let slots = max(capacity, values.count)
        let step = rect.width / CGFloat(max(slots - 1, 1))
        let offset = slots - values.count
        let points = values.enumerated().map { i, v in
            CGPoint(x: (CGFloat(i + offset) + shift) * step,
                    y: rect.height * (1 - CGFloat(min(max(v, 0), 1))))
        }
        p.move(to: points[0])
        if Custom.smoothCurves && points.count > 2 {
            // Smooth curve through every reading, kept inside the graph.
            func clamp(_ y: CGFloat) -> CGFloat { min(max(y, 0), rect.height) }
            for i in 0..<(points.count - 1) {
                let p0 = points[max(i - 1, 0)], p1 = points[i], p2 = points[i + 1]
                let p3 = points[min(i + 2, points.count - 1)]
                p.addCurve(to: p2,
                           control1: CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: clamp(p1.y + (p2.y - p0.y) / 6)),
                           control2: CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: clamp(p2.y - (p3.y - p1.y) / 6)))
            }
        } else {
            for pt in points.dropFirst() { p.addLine(to: pt) }
        }
        if closed, let first = points.first, let last = points.last {
            p.addLine(to: CGPoint(x: last.x, y: rect.height))
            p.addLine(to: CGPoint(x: first.x, y: rect.height))
            p.closeSubpath()
        }
        return p
    }
}

/// Bar version: readings grouped into slim bars about 3 points apart.
struct SparkBars: Shape {
    var values: [Double]
    var capacity: Int

    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard !values.isEmpty else { return p }
        let slots = max(capacity, values.count)
        let bins = max(1, Int(rect.width / 3))
        let binWidth = rect.width / CGFloat(bins)
        let offset = slots - values.count
        for b in 0..<bins {
            let start = max(0, b * slots / bins - offset)
            let end = min(values.count, (b + 1) * slots / bins - offset)
            guard start < end else { continue }
            let v = values[start..<end].max() ?? 0
            let h = max(1, rect.height * CGFloat(min(max(v, 0), 1)))
            p.addRoundedRect(in: CGRect(x: CGFloat(b) * binWidth + 0.5, y: rect.height - h,
                                        width: max(1, binWidth - 1), height: h),
                             cornerSize: CGSize(width: 1, height: 1))
        }
        return p
    }
}

/// Live graph. `capacity` is how many readings fill the width. Draws in the style chosen
/// in Customize, and glides smoothly to each new reading unless glide is turned off.
struct Sparkline: View {
    let values: [Double]
    var color: Color = .crimson
    var capacity: Int = 600
    /// How long each glide lasts; nil follows Settings ▸ Graphs. Match it to how often the
    /// graph actually gets a new reading, so it scrolls steadily instead of stop-start.
    var glideSeconds: Double? = nil
    /// Off for graphs that redraw their whole history (nothing to scroll).
    var glides = true
    @Local var shift: CGFloat = 0
    @Environment(\.cardLive) private var live
    @Environment(\.studioOpening) private var opening
    /// Studio looks: line, fill and bar graphs rise from the bottom when they appear
    /// (capsules and ticks already grow bar by bar).
    @Local private var risen = false
    private var rises: Bool {
        Studio.on && Soft.growsBars && Custom.graphStyle != "capsules" && Custom.graphStyle != "ticks"
    }

    private var line: some View {
        // Always drawn in its resting place. The slide is done by moving the finished drawing
        // (below), so the line is built once per reading, not once per frame.
        SparkShape(values: values, capacity: capacity, shift: 0)
            .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
    }

    var body: some View {
        GeometryReader { geo in
            // One reading's width, times how far through the slide we are.
            let slide = shift * geo.size.width / CGFloat(max(max(capacity, values.count) - 1, 1))
            switch Custom.graphStyle {
            case "capsules":
                SparkPills(values: values, capacity: capacity, count: Soft.capsules, color: color, pill: true)
            case "ticks":
                SparkPills(values: values, capacity: capacity, count: Soft.ticks, color: color, pill: false)
            case "bars":
                SparkBars(values: values, capacity: capacity).fill(color)
            case "line":
                line.offset(x: slide)
            default:
                ZStack {
                    SparkShape(values: values, capacity: capacity, shift: 0, closed: true)
                        .fill(color.opacity(0.22))
                    line
                }
                .offset(x: slide)
            }
        }
        .clipped()
        .scaleEffect(x: 1, y: risen || !rises ? 1 : 0.02, anchor: .bottom)
        .onAppear {
            guard rises, !risen else { return }
            withAnimation(Soft.growAnimation(3, pill: true, opening: opening)) { risen = true }
        }
        .onChange(of: values) {
            guard !Motion.reduce, Custom.glide, glides, live, !VizEngine.shared.hasPriority else { return }
            var jump = Transaction()
            jump.disablesAnimations = true
            withTransaction(jump) { shift = 1 }
            let duration = Custom.glideContinuous ? (glideSeconds ?? Custom.glideDuration) : Custom.glideDuration
            DispatchQueue.main.async {
                withAnimation(Custom.glideContinuous ? .linear(duration: duration) : .easeOut(duration: duration)) {
                    shift = 0
                }
            }
        }
    }
}

/// Download in the accent color, upload in grey, on a shared scale.
struct NetworkChart: View {
    let down: [Double]
    let up: [Double]
    var capacity: Int = 600
    var color: Color = .crimson
    var body: some View {
        let peak = max(down.max() ?? 0, up.max() ?? 0, 50_000)
        ZStack {
            Sparkline(values: up.map { $0 / peak }, color: Color(white: 0.55), capacity: capacity)
            Sparkline(values: down.map { $0 / peak }, color: color, capacity: capacity)
        }
    }
}

// MARK: - Processes

struct ProcInfo: Identifiable {
    let pid: Int32
    let name: String
    let cpu: Double      // percent of one core, like Activity Monitor
    let memory: Int64    // bytes
    var id: Int32 { pid }
}

enum ProcReader {
    /// Every process, from the built-in `ps` tool (no admin rights needed).
    static func all() -> [ProcInfo] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-Aceo", "pid=,pcpu=,rss=,comm="]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        var out: [ProcInfo] = []
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard parts.count == 4, let pid = Int32(parts[0]), let cpu = Double(parts[1]),
                  let rss = Int64(parts[2]) else { continue }
            out.append(ProcInfo(pid: pid, name: String(parts[3]), cpu: cpu, memory: rss * 1024))
        }
        return out
    }
}

struct ProcessSortPicker: View {
    @AppStorage("processSortByMemory") private var byMemory = false
    var body: some View {
        Picker("Sort by", selection: $byMemory) {
            Text("CPU").tag(false)
            Text("Memory").tag(true)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.small)
        .frame(width: 130)
    }
}

/// The four busiest processes, with app icons. Right-click an app to quit it.
struct TopProcesses: View {
    let processes: [ProcInfo]
    @AppStorage("processSortByMemory") private var byMemory = false

    private var top: [ProcInfo] {
        Array(processes.sorted { byMemory ? $0.memory > $1.memory : $0.cpu > $1.cpu }.prefix(4))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if processes.isEmpty {
                Text("Reading processes…").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(top) { p in
                let app = NSRunningApplication(processIdentifier: p.pid)
                let name = app?.localizedName ?? p.name
                HStack(spacing: 8) {
                    if let icon = app?.icon {
                        Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                    } else {
                        Image(systemName: "gearshape").foregroundStyle(.secondary).frame(width: 16, height: 16)
                    }
                    Text(name).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(byMemory ? formatMemory(p.memory) : String(format: "%.0f%%", p.cpu))
                        .monospacedDigit().foregroundStyle(.secondary)
                }
                .font(.callout)
                .contentShape(Rectangle())
                .contextMenu {
                    if let app, app.activationPolicy == .regular {
                        Button("Quit \(name)") { app.terminate() }
                    }
                    Button("Copy Process ID (\(p.pid))") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(String(p.pid), forType: .string)
                    }
                }
            }
        }
    }
}


// MARK: - Disk activity

/// Bytes read and written since startup, summed over every drive's statistics.
enum DiskIOReader {
    static func totals() -> (read: UInt64, write: UInt64) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"),
                                           &iterator) == KERN_SUCCESS else { return (0, 0) }
        defer { IOObjectRelease(iterator) }
        var read: UInt64 = 0, write: UInt64 = 0
        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            if let prop = IORegistryEntryCreateCFProperty(entry, "Statistics" as CFString,
                                                          kCFAllocatorDefault, 0)?.takeRetainedValue(),
               let stats = prop as? [String: Any] {
                read += (stats["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
                write += (stats["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
            }
            IOObjectRelease(entry)
            entry = IOIteratorNext(iterator)
        }
        return (read, write)
    }
}

// MARK: - Battery

struct BatteryInfo {
    let percent: Double          // 0...1
    let charging: Bool
    let pluggedIn: Bool
    let fullyCharged: Bool
    let minutesLeft: Int?        // to empty, or to full when charging
    let cycles: Int?
    let health: Double?          // full-charge capacity vs. new, 0...1
    let watts: Double?           // + charging, − draining
    let celsius: Double?

    var stateText: String {
        if fullyCharged || (pluggedIn && percent >= 0.995) { return "Fully charged" }
        if charging { return "Charging" }
        if pluggedIn { return "Plugged in, not charging" }
        return "On battery"
    }

    var timeText: String? {
        guard let m = minutesLeft, m > 0 else { return nil }
        let t = m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m)m"
        return charging ? "\(t) until full" : "\(t) left"
    }
}

/// Reads the battery's own report from IOKit (no admin rights needed).
enum BatteryReader {
    static func read() -> BatteryInfo? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let d = props?.takeRetainedValue() as? [String: Any] else { return nil }

        let inner = d["BatteryData"] as? [String: Any] ?? [:]
        func num(_ k: String) -> Double? {
            ((d[k] as? NSNumber) ?? (inner[k] as? NSNumber))?.doubleValue
        }
        func flag(_ k: String) -> Bool { (d[k] as? NSNumber)?.boolValue ?? false }
        func signed(_ k: String) -> Double? {
            (d[k] as? NSNumber).map { Double(Int64(bitPattern: $0.uint64Value)) }
        }

        guard let current = num("CurrentCapacity"), let maxCap = num("MaxCapacity"), maxCap > 0 else { return nil }
        let charging = flag("IsCharging")

        var minutes: Int?
        if let m = num(charging ? "AvgTimeToFull" : "AvgTimeToEmpty") ?? num("TimeRemaining"), m > 0, m < 65535 {
            minutes = Int(m)
        }

        var health: Double?
        if let full = num("AppleRawMaxCapacity") ?? num("NominalChargeCapacity"),
           let design = num("DesignCapacity"), design > 0, full > 100 {
            health = min(1, full / design)
        }

        var watts: Double?
        if let mv = num("Voltage"), let ma = signed("Amperage") { watts = mv / 1000 * ma / 1000 }

        return BatteryInfo(percent: min(1, current / maxCap),
                           charging: charging,
                           pluggedIn: flag("ExternalConnected"),
                           fullyCharged: flag("FullyCharged"),
                           minutesLeft: minutes,
                           cycles: num("CycleCount").map { Int($0) },
                           health: health,
                           watts: watts,
                           celsius: num("Temperature").map { $0 / 100 })
    }
}

struct BatteryDetails: View {
    let battery: BatteryInfo

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 3) {
            GridRow {
                detail("Health", battery.healthText.map { t in
                    t + (battery.health.map { " (\(Int(($0 * 100).rounded()))%)" } ?? "")
                } ?? "—")
                detail("Cycles", battery.cycles.map(String.init) ?? "—")
            }
            GridRow {
                detail("Power", battery.watts.map { String(format: "%.1f W", abs($0)) } ?? "—")
                detail("Status", battery.stateText)
            }
        }
        .font(.caption)
    }

    private func detail(_ label: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Text(label).foregroundStyle(.secondary)
            Text(value).monospacedDigit()
        }
    }
}


/// Moves the dragged card into the spot it's hovering over, live, so you can see the
/// new arrangement before letting go. The order is saved as it changes.
struct TileDropDelegate: DropDelegate {
    let target: StatusTile
    let order: Binding<[StatusTile]>
    let dragging: Binding<StatusTile?>

    func dropEntered(info: DropInfo) {
        guard let moving = dragging.wrappedValue, moving != target else { return }
        var tiles = order.wrappedValue
        guard let from = tiles.firstIndex(of: moving), let to = tiles.firstIndex(of: target) else { return }
        withAnimation(Motion.spring) {
            tiles.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
            order.wrappedValue = tiles
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        withAnimation(Motion.spring) { dragging.wrappedValue = nil }
        return true
    }
}


/// One small live graph per processor core, with its number and current use.
struct CoreGrid: View {
    let cores: [[Double]]
    let samples: Int

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 58), spacing: 6)], spacing: 6) {
            ForEach(cores.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 2) {
                        Text("\(i + 1)")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                        Text("\(Int(((cores[i].last ?? 0) * 100).rounded()))%")
                            .font(.system(size: 9, weight: .medium))
                            .monospacedDigit()
                    }
                    Sparkline(values: Custom.tail(cores[i], samples),
                              color: Custom.statColor("cpu", level: cores[i].last),
                              capacity: samples)
                        .frame(height: 20)
                }
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
            }
        }
    }
}
