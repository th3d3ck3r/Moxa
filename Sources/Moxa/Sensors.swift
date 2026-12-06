import SwiftUI
import AppKit
import MoxaSMC

// MARK: - Temperatures and power

/// Temperatures and power from the Mac's System Management Controller. Reading needs no
/// password. Each Mac model names its sensors differently, so Moxa tries the known names
/// once, remembers which ones answer with a sensible value, and uses those from then on.
final class SensorReader: @unchecked Sendable {
    static let shared = SensorReader()
    /// nil if the sensor controller can't be opened; readings then just show "—".
    private let smc = SMC()

    // Apple silicon (M1, M2, M3 and later) and Intel sensor names.
    private static let cpuKeys = ["Tp01", "Tp05", "Tp09", "Tp0D", "Tp0H", "Tp0L", "Tp0P", "Tp0T", "Tp0X",
                                  "Tp0b", "Tp0f", "Tp0j", "Tp1h", "Tp1l", "Tp1p", "Tp1t", "Te05", "Te0L",
                                  "Te0P", "Te0S", "Tf04", "Tf09", "Tf0A", "Tf0B", "Tf0D", "Tf0E",
                                  "TC0P", "TC0D", "TC0E", "TC0F"]
    private static let gpuKeys = ["Tg05", "Tg0D", "Tg0L", "Tg0T", "Tg0f", "Tg0j", "Tf14", "Tf18", "Tf19",
                                  "Tf1A", "Tf24", "Tf28", "Tf29", "Tf2A", "TG0P", "TG0D"]
    private static let batteryKeys = ["TB0T", "TB1T", "TB2T"]

    struct Reading {
        var cpu: Double?
        var gpu: Double?
        var battery: Double?
        var systemWatts: Double?
        var inputWatts: Double?
    }

    private var cpuFound: [String]?
    private var gpuFound: [String]?
    private var batteryFound: [String]?

    func read(hottest: Bool) -> Reading {
        Reading(cpu: combine(&cpuFound, Self.cpuKeys, hottest: hottest),
                gpu: combine(&gpuFound, Self.gpuKeys, hottest: hottest),
                battery: combine(&batteryFound, Self.batteryKeys, hottest: false),
                systemWatts: watts("PSTR"),
                inputWatts: watts("PDTR"))
    }

    private func combine(_ found: inout [String]?, _ keys: [String], hottest: Bool) -> Double? {
        if found == nil { found = keys.filter { valid(smc?.number($0)) != nil } }
        let values = (found ?? []).compactMap { valid(smc?.number($0)) }
        guard !values.isEmpty else { return nil }
        return hottest ? values.max() : values.reduce(0, +) / Double(values.count)
    }

    private func valid(_ v: Double?) -> Double? {
        guard let v, v > 5, v < 125 else { return nil }
        return v
    }

    private func watts(_ key: String) -> Double? {
        guard let v = smc?.number(key), v >= 0, v < 500 else { return nil }
        return v
    }
}

/// "62°C" or "144°F", following Settings ▸ Sensors.
func formatTemp(_ celsius: Double?) -> String {
    guard let c = celsius else { return "—" }
    if Custom.tempFahrenheit { return "\(Int((c * 9 / 5 + 32).rounded()))°F" }
    return "\(Int(c.rounded()))°C"
}

func formatWatts(_ w: Double?) -> String {
    guard let w else { return "—" }
    return w < 10 ? String(format: "%.1f W", w) : "\(Int(w.rounded())) W"
}

/// The small readings under the temperature graph, showing only what's turned on and
/// what this Mac actually reports.
struct SensorRows: View {
    @ObservedObject var model: StatusModel

    private func cell(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.callout.weight(.medium)).monospacedDigit()
        }
    }

    var body: some View {
        HStack(spacing: 14) {
            cell(Custom.cpuTempHottest ? "CPU (hottest)" : "CPU", formatTemp(model.cpuTemp))
            if Custom.showGPUTemp, model.gpuTemp != nil { cell("GPU", formatTemp(model.gpuTemp)) }
            if Custom.showBatteryTemp, model.batteryTemp != nil { cell("Battery", formatTemp(model.batteryTemp)) }
            if Custom.showPower, model.systemWatts != nil { cell("Using", formatWatts(model.systemWatts)) }
            if Custom.showPower, let w = model.inputWatts, w > 0.5 { cell("Charger", formatWatts(w)) }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Battery health over time

struct HealthEntry: Codable, Equatable {
    let day: String       // yyyy-MM-dd
    let health: Double    // 0...1
    let cycles: Int?
}

/// One battery health reading per day, kept across launches, so wear shows over months.
final class HealthHistory {
    static let shared = HealthHistory()
    private(set) var entries: [HealthEntry] = []

    private let url: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Moxa", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("battery-health.json")
    }()

    init() {
        if let saved = SafeFile.load([HealthEntry].self, from: url) {
            entries = saved
        }
    }

    func record(_ b: BatteryInfo) {
        guard Custom.healthHistoryOn, let health = b.health else { return }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        let entry = HealthEntry(day: f.string(from: Date()), health: health, cycles: b.cycles)
        if entries.last?.day == entry.day {
            guard entries.last != entry else { return }
            entries[entries.count - 1] = entry
        } else {
            entries.append(entry)
        }
        save()
    }

    func clear() {
        entries = []
        save()
    }

    private func save() {
        SafeFile.save(entries, to: url)
    }
}

/// Health over time as a line, scaled so small changes are visible.
struct HealthChart: View {
    let entries: [HealthEntry]

    var body: some View {
        let values = entries.map { $0.health }
        let low = min((values.min() ?? 0.9) - 0.03, 0.9)
        VStack(alignment: .leading, spacing: 4) {
            if values.count > 1 {
                Sparkline(values: values.map { ($0 - low) / max(1 - low, 0.01) },
                          color: BatteryColors.color(level: values.last ?? 1, charging: false),
                          capacity: values.count)
                    .frame(height: 44)
                if let first = entries.first, let last = entries.last {
                    Text("\(first.day): \(Int((first.health * 100).rounded()))%  →  \(last.day): \(Int((last.health * 100).rounded()))%")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text(Custom.healthHistoryOn
                     ? "Moxa records your battery's health once a day. The chart appears after the second day."
                     : "Health history is off. Turn it on in Settings ▸ Battery.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - What's slowing me down?

struct SlowdownFinding: Identifiable {
    enum Action {
        case quit(pid_t, String)
        case boostFans
    }
    let id = UUID()
    let icon: String
    let title: String
    let detail: String
    var action: Action?
}

enum SlowdownCheck {
    /// Looks at what's happening right now and names the likely culprits, using the
    /// thresholds in Settings ▸ Sensors.
    @MainActor static func run(_ s: StatusModel) -> [SlowdownFinding] {
        var found: [SlowdownFinding] = []

        func quitAction(_ p: ProcInfo) -> SlowdownFinding.Action? {
            NSRunningApplication(processIdentifier: p.pid) != nil ? .quit(p.pid, p.name) : nil
        }

        if let top = s.processes.max(by: { $0.cpu < $1.cpu }), top.cpu >= Custom.slowAppPercent {
            found.append(SlowdownFinding(
                icon: "cpu", title: "\(top.name) is working hard",
                detail: "Using \(Int(top.cpu.rounded()))% of a processor core.", action: quitAction(top)))
        }

        let memUsed = Double(s.memUsed) / Double(max(s.memTotal, 1))
        if memUsed >= Custom.slowMemory {
            let top = s.processes.max(by: { $0.memory < $1.memory })
            found.append(SlowdownFinding(
                icon: "memorychip", title: "Memory is nearly full",
                detail: "\(Int((memUsed * 100).rounded()))% in use"
                    + (top.map { ". \($0.name) is using the most (\(formatMemory($0.memory)))." } ?? "."),
                action: top.flatMap(quitAction)))
        }

        let hot = (s.cpuTemp ?? 0) >= Custom.slowHotCelsius
            || s.thermal == .serious || s.thermal == .critical
        if hot {
            found.append(SlowdownFinding(
                icon: "thermometer.high", title: "Your Mac is running hot",
                detail: "macOS slows the processor down to cool it. CPU at \(formatTemp(s.cpuTemp)).",
                action: FanHelper.isInstalled ? .boostFans : nil))
        }

        let free = Double(s.diskFree) / Double(max(s.diskTotal, 1))
        if s.diskTotal > 0, free <= Custom.slowDiskFree {
            found.append(SlowdownFinding(
                icon: "internaldrive", title: "Your startup disk is nearly full",
                detail: "Only \(Int((free * 100).rounded()))% free. Use the Clean or Map tab to make room."))
        }
        return found
    }
}

/// The popover behind "What's slowing me down?" on the Status page.
struct SlowdownView: View {
    @ObservedObject var model: StatusModel
    @Local private var findings: [SlowdownFinding] = []
    @Local private var done: Set<UUID> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("What's slowing me down?").font(.headline)
                Spacer()
                Button("Check Again") { findings = SlowdownCheck.run(model); done = [] }
            }
            if findings.isEmpty {
                Label("Nothing's slowing your Mac down right now.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
            ForEach(findings) { f in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: f.icon).foregroundStyle(Color.crimson).frame(width: 20)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.title).font(.callout.weight(.semibold))
                        Text(f.detail).font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    if done.contains(f.id) {
                        Image(systemName: "checkmark").foregroundStyle(.green)
                    } else if let action = f.action {
                        switch action {
                        case .quit(let pid, let name):
                            Button("Quit \(name)") {
                                NSRunningApplication(processIdentifier: pid)?.terminate()
                                done.insert(f.id)
                            }
                            .buttonStyle(MoxaButtonStyle())
                        case .boostFans:
                            Button("Boost Fans") {
                                FanModel.current?.apply(.boost)
                                done.insert(f.id)
                            }
                            .buttonStyle(MoxaButtonStyle())
                        }
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.moxaCard))
            }
        }
        .padding(16)
        .frame(width: 380)
        .onAppear { findings = SlowdownCheck.run(model) }
    }
}
