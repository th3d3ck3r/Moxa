import SwiftUI
import AppKit

// MARK: - Battery level history (last 24 hours)

/// One color scheme for every battery bar in Moxa: green when healthy, yellow when
/// getting low, orange when low, light green while charging.
enum BatteryColors {
    static func ns(level: Double, charging: Bool) -> NSColor {
        if charging { return NSColor(srgbRed: 0.45, green: 0.95, blue: 0.6, alpha: 1) }
        if level < 0.2 { return NSColor(srgbRed: 1.0, green: 0.62, blue: 0.04, alpha: 1) }
        if level < 0.5 { return NSColor(srgbRed: 1.0, green: 0.84, blue: 0.04, alpha: 1) }
        return NSColor(srgbRed: 0.19, green: 0.82, blue: 0.35, alpha: 1)
    }

    static func color(level: Double, charging: Bool) -> Color {
        Color(nsColor: ns(level: level, charging: charging))
    }
}

struct BatterySample: Codable {
    let time: Date
    let level: Double    // 0...1
    let charging: Bool
}

struct BatteryBucket {
    let level: Double?   // nil = no reading in that 15-minute slot
    let charging: Bool
}

/// Records the battery level once a minute and keeps the last 24 hours on disk, so the
/// chart survives quitting Moxa. History starts the first time Moxa runs.
@MainActor
final class BatteryHistory {
    static let span: TimeInterval = 24 * 60 * 60
    private(set) var samples: [BatterySample] = []
    private var unsaved = 0

    private var fileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Moxa", isDirectory: true)
            .appendingPathComponent("battery-history.json")
    }

    init() {
        if let url = fileURL, let saved = SafeFile.load([BatterySample].self, from: url) {
            samples = saved.filter { $0.time > Date().addingTimeInterval(-Self.span) }
        }
    }

    func record(_ info: BatteryInfo) {
        let now = Date()
        if let last = samples.last, now.timeIntervalSince(last.time) < 55 { return }
        samples.append(BatterySample(time: now, level: info.percent, charging: info.charging))
        samples.removeAll { $0.time < now.addingTimeInterval(-Self.span) }
        unsaved += 1
        if unsaved >= 5 { save() }
    }

    func save() {
        guard let url = fileURL else { return }
        SafeFile.save(samples, to: url)
        unsaved = 0
    }

    /// 96 slots of 15 minutes, oldest first, each holding the last reading in that slot.
    func buckets(count: Int = 96) -> [BatteryBucket] {
        let end = Date(), start = end.addingTimeInterval(-Self.span)
        let width = Self.span / Double(count)
        var out = Array(repeating: BatteryBucket(level: nil, charging: false), count: count)
        for s in samples where s.time >= start {
            let i = min(count - 1, Int(s.time.timeIntervalSince(start) / width))
            out[i] = BatteryBucket(level: s.level, charging: s.charging || (out[i].charging && out[i].level != nil))
        }
        return out
    }
}

extension BatteryInfo {
    /// Same wording as macOS: Normal, or Service Recommended below 80%.
    var healthText: String? {
        guard let health else { return nil }
        return health >= 0.8 ? "Normal" : "Service Recommended"
    }
}

/// Settings-style battery level chart: one slim bar per 5 minutes over the last 6 hours.
struct BatteryLevelChart: View {
    let buckets: [BatteryBucket]
    var hours = 6

    private func color(_ b: BatteryBucket, _ level: Double) -> Color {
        BatteryColors.color(level: level, charging: b.charging)
    }

    private var timeLabels: [String] {
        let f = DateFormatter()
        f.dateFormat = "ha"
        f.amSymbol = "a"; f.pmSymbol = "p"
        let now = Date()
        let step = max(1, hours / 3)
        return stride(from: -hours, to: 0, by: step).map {
            f.string(from: now.addingTimeInterval(Double($0) * 3600))
        } + ["Now"]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .top, spacing: 6) {
                GeometryReader { g in
                    let slot = g.size.width / CGFloat(max(buckets.count, 1))
                    ZStack(alignment: .bottomLeading) {
                        ForEach([0.0, 0.5, 1.0], id: \.self) { f in
                            Rectangle()
                                .fill(Color.white.opacity(f == 0 ? 0.25 : 0.1))
                                .frame(height: 1)
                                .offset(y: -(g.size.height - 1) * f)
                        }
                        ForEach(Array(buckets.enumerated()), id: \.offset) { i, b in
                            if let level = b.level {
                                RoundedRectangle(cornerRadius: 2.5)
                                    .fill(color(b, level))
                                    .frame(width: max(1, slot - 1.5), height: max(2, g.size.height * level))
                                    .offset(x: CGFloat(i) * slot)
                            }
                        }
                    }
                    .overlay {
                        if buckets.allSatisfy({ $0.level == nil }) {
                            Text("History builds up while Moxa runs.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                VStack(alignment: .leading) {
                    Text("100%"); Spacer(); Text("50%"); Spacer(); Text("0%")
                }
                .font(.system(size: 9)).foregroundStyle(.secondary)
                .frame(width: 30)
            }
            .frame(height: 64)

            HStack {
                ForEach(Array(timeLabels.enumerated()), id: \.offset) { i, t in
                    Text(t)
                    if i < timeLabels.count - 1 { Spacer() }
                }
            }
            .font(.system(size: 9)).foregroundStyle(.secondary)
            .padding(.trailing, 36)
        }
    }
}

extension Array where Element == BatteryBucket {
}
