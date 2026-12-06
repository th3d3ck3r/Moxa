import SwiftUI
import IOKit
import GameController
import IOKit.hid

// MARK: - Thermal pressure

extension ProcessInfo.ThermalState {
    var level: Int {
        switch self {
        case .nominal: return 0
        case .fair: return 1
        case .serious: return 2
        case .critical: return 3
        @unknown default: return 0
        }
    }
    var title: String { ["Normal", "Fair", "Serious", "Critical"][level] }
    var explanation: String {
        [
            "Running cool at full speed.",
            "Warming up. Fans may speed up.",
            "Hot. macOS is slowing the chip to cool down.",
            "Very hot. Performance is heavily reduced.",
        ][level]
    }
}

/// Four-step gauge: Normal, Fair, Serious, Critical.
struct ThermalGauge: View {
    let state: ProcessInfo.ThermalState
    private let colors: [Color] = [.green, .yellow, .orange, .crimson]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                ForEach(0..<4, id: \.self) { i in
                    Capsule()
                        .fill(i <= state.level ? colors[i] : Color.secondary.opacity(0.2))
                        .frame(height: 6)
                }
            }
            Text(state.explanation).font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Bluetooth device batteries

struct BTLevel: Hashable {
    let label: String   // "L", "R", "Case", or "" for a single battery
    let value: Double   // 0...1
}

struct BTDevice: Identifiable, Equatable {
    let name: String
    let symbol: String
    let levels: [BTLevel]
    var id: String { name }
}

enum BluetoothReader {
    /// Magic Mouse, Keyboard and Trackpad report their battery straight to IOKit.
    static func hidDevices() -> [BTDevice] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault,
                                           IOServiceMatching("AppleDeviceManagementHIDEventService"),
                                           &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var out: [BTDevice] = []
        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            func prop(_ key: String) -> Any? {
                IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
            }
            if let pct = prop("BatteryPercent") as? NSNumber {
                let name = (prop("Product") as? String) ?? "Bluetooth device"
                if !out.contains(where: { $0.name == name }) {
                    out.append(BTDevice(name: name, symbol: symbol(for: name),
                                        levels: [BTLevel(label: "", value: min(1, pct.doubleValue / 100))]))
                }
            }
            IOObjectRelease(entry)
            entry = IOIteratorNext(iterator)
        }
        return out
    }

    /// AirPods, Beats and some other headphones only report through System Information.
    /// This is slower, so it runs once a minute.
    static func profilerDevices() -> [BTDevice] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        p.arguments = ["SPBluetoothDataType", "-json"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()

        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let sections = root["SPBluetoothDataType"] as? [[String: Any]] else { return [] }
        let keys: [(String, String)] = [("device_batteryLevelLeft", "L"), ("device_batteryLevelRight", "R"),
                                        ("device_batteryLevelCase", "Case"), ("device_batteryLevelMain", "")]
        var out: [BTDevice] = []
        for section in sections {
            for entry in (section["device_connected"] as? [[String: Any]]) ?? [] {
                for (name, value) in entry {
                    guard let info = value as? [String: Any] else { continue }
                    let levels = keys.compactMap { key, label -> BTLevel? in
                        guard let s = info[key] as? String,
                              let v = Double(s.replacingOccurrences(of: "%", with: "")
                                .trimmingCharacters(in: .whitespaces)) else { return nil }
                        return BTLevel(label: label, value: min(1, v / 100))
                    }
                    if !levels.isEmpty {
                        let kind = (info["device_minorType"] as? String) ?? ""
                        out.append(BTDevice(name: name, symbol: symbol(for: name + " " + kind), levels: levels))
                    }
                }
            }
        }
        return out
    }

    static func symbol(for text: String) -> String {
        let t = text.lowercased()
        if t.contains("airpods max") { return "airpodsmax" }
        if t.contains("airpods pro") { return "airpodspro" }
        if t.contains("airpods") { return "airpods" }
        if t.contains("mouse") { return "magicmouse" }
        if t.contains("keyboard") { return "keyboard" }
        if t.contains("trackpad") { return "hand.point.up.left" }
        if t.contains("headphone") || t.contains("beats") || t.contains("buds") { return "headphones" }
        if t.contains("controller") || t.contains("gamepad") { return "gamecontroller" }
        return "dot.radiowaves.left.and.right"
    }

    /// Combines both sources without listing the same device twice.
    static func merge(hid: [BTDevice], profiler: [BTDevice]) -> [BTDevice] {
        var result = hid
        for d in profiler {
            let isEarbuds = d.levels.contains { !$0.label.isEmpty }
            let alreadyListed = result.contains { $0.name == d.name || $0.symbol == d.symbol }
            if isEarbuds || !alreadyListed { result.append(d) }
        }
        // Game controllers report their battery through macOS's game controller support.
        for c in ControllerReader.devices() where !result.contains(where: { $0.name == c.name }) {
            result.append(c)
        }
        return result
    }
}

struct BluetoothList: View {
    let devices: [BTDevice]

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if devices.isEmpty {
                Text("Connected mice, keyboards, trackpads and AirPods show up here.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(devices.prefix(3)) { d in
                HStack(spacing: 8) {
                    Image(systemName: d.symbol).foregroundStyle(Color.crimson).frame(width: 18)
                    Text(d.name).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    HStack(spacing: 8) {
                        ForEach(d.levels, id: \.self) { l in
                            Text((l.label.isEmpty ? "" : l.label + " ") + "\(Int((l.value * 100).rounded()))%")
                                .foregroundStyle(l.value < 0.2 ? Color.crimson : Color.secondary)
                        }
                    }
                    .monospacedDigit()
                }
                .font(.callout)
            }
        }
    }
}

/// One battery as a ring with its percentage inside, like a watch complication.
struct BatteryRing: View {
    let value: Double
    let label: String
    var size: CGFloat = 36

    private var color: Color { BatteryColors.color(level: value, charging: false) }

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.1), lineWidth: 4)
                Circle()
                    .trim(from: 0, to: max(0.02, value))
                    .stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(Motion.smooth, value: value)
                Text("\(Int((value * 100).rounded()))")
                    .font(.system(size: size * 0.3, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .numericTransition()
            }
            .frame(width: size, height: size)
            if !label.isEmpty {
                Text(label).font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary)
            }
        }
    }
}

/// Each connected device on its own row: icon, name, what it is, and a ring per battery
/// (left, right and case for AirPods).
struct BluetoothDevices: View {
    let devices: [BTDevice]
    var compact = false

    private func kind(_ d: BTDevice) -> String {
        switch d.symbol {
        case "airpods", "airpodspro", "airpodsmax", "headphones": return "Headphones"
        case "magicmouse": return "Mouse"
        case "keyboard": return "Keyboard"
        case "hand.point.up.left": return "Trackpad"
        case "gamecontroller": return "Controller"
        default: return "Bluetooth device"
        }
    }

    private func note(_ d: BTDevice) -> String {
        guard let low = d.levels.min(by: { $0.value < $1.value }) else { return kind(d) }
        if low.value < 0.2 {
            return (low.label.isEmpty ? "Battery" : low.label == "Case" ? "Case" : "\(low.label) bud") + " is low"
        }
        return kind(d)
    }

    var body: some View {
        VStack(spacing: 8) {
            if devices.isEmpty {
                Text("Connected mice, keyboards, trackpads and AirPods show up here.")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(devices.prefix(compact ? 2 : 3)) { d in
                HStack(spacing: 10) {
                    Image(systemName: d.symbol)
                        .font(.system(size: compact ? 16 : 20))
                        .foregroundStyle(Color.crimson)
                        .frame(width: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(d.name).font(.callout.weight(.semibold)).lineLimit(1).truncationMode(.middle)
                        Text(note(d)).font(.caption)
                            .foregroundStyle(d.levels.contains { $0.value < 0.2 } ? Color.crimson : .secondary)
                    }
                    Spacer(minLength: 6)
                    HStack(spacing: 8) {
                        ForEach(d.levels, id: \.self) { l in
                            BatteryRing(value: l.value, label: l.label, size: compact ? 30 : 36)
                        }
                    }
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.04)))
                .transition(.opacity.combined(with: .offset(y: 6)))
            }
        }
    }
}

// MARK: - Game controllers

/// Reads a PS4 DualShock 4's own status byte, which is more accurate than macOS's game
/// controller battery. Every input report carries one byte: the low 4 bits are the battery
/// level (0–10, or 11 when full on a cable) and bit 4 says whether a charging cable is
/// powering it, whether that cable goes to this Mac, a wall charger or anything else.
/// Game controllers don't need Input Monitoring permission for this.
final class DS4Reader {
    static let shared = DS4Reader()

    private(set) var level: Double?
    private(set) var charging = false
    private(set) var devicesSeen = 0
    /// Connected PlayStation controllers, for setting the light bar.
    private(set) var connectedDevices: [IOHIDDevice] = []
    private var lastUpdate = Date.distantPast
    private var manager: IOHIDManager?
    // Diagnostics, shown on the Status page so problems can be pinned down.
    private var reports = 0
    private var lastID: UInt32 = 0
    private var lastLength = 0
    private var lastStatus: UInt8 = 0
    private var lastParsed: CFAbsoluteTime = 0

    /// Controllers send hundreds of reports a second; the battery only needs a look four
    /// times a second, so the rest are skipped before any work is done.
    private func shouldRead() -> Bool {
        reports += 1
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastParsed >= 0.25 else { return false }
        lastParsed = now
        return true
    }

    /// A reading from the last few seconds means the controller is connected.
    var isFresh: Bool { level != nil && Date().timeIntervalSince(lastUpdate) < 5 }

    var debugText: String {
        if manager == nil { return "PlayStation direct reading: not started" }
        if devicesSeen == 0 { return "PlayStation direct reading: no PS4 controller found" }
        if reports == 0 { return "PlayStation direct reading: controller found, no reports yet" }
        let base = String(format: "PlayStation direct reading: %d reports · ID 0x%02X · %d bytes · status 0x%02X",
                          reports, lastID, lastLength, lastStatus)
        if level == nil { return base + " · no battery data in these reports" }
        return base + (isFresh ? " · in use" : " · stale")
    }

    func start() {
        guard manager == nil else { return }
        let m = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        // Sony vendor ID: DualShock 4 (both generations), DualSense and DualSense Edge.
        let matches: [[String: Any]] = [0x05C4, 0x09CC, 0x0CE6, 0x0DF2].map {
            [kIOHIDVendorIDKey as String: 0x054C, kIOHIDProductIDKey as String: $0]
        }
        IOHIDManagerSetDeviceMatchingMultiple(m, matches as CFArray)
        let context = Unmanaged.passUnretained(self).toOpaque()
        let matched: IOHIDDeviceCallback = { context, _, _, device in
            guard let context else { return }
            Unmanaged<DS4Reader>.fromOpaque(context).takeUnretainedValue().requestFullReports(device)
        }
        let report: IOHIDReportCallback = { context, _, sender, _, reportID, bytes, length in
            guard let context else { return }
            let reader = Unmanaged<DS4Reader>.fromOpaque(context).takeUnretainedValue()
            guard reader.shouldRead() else { return }
            var product = 0
            if let sender {
                let device = Unmanaged<IOHIDDevice>.fromOpaque(sender).takeUnretainedValue()
                product = (IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? Int) ?? 0
            }
            reader.parse(UnsafeBufferPointer(start: bytes, count: length), reportID: reportID,
                       dualSense: DS4Reader.isDualSense(product))
        }
        IOHIDManagerRegisterDeviceMatchingCallback(m, matched, context)
        IOHIDManagerRegisterInputReportCallback(m, report, context)
        IOHIDManagerScheduleWithRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerOpen(m, IOOptionBits(kIOHIDOptionsTypeNone))
        manager = m
    }

    static func isDualSense(_ product: Int) -> Bool { product == 0x0CE6 || product == 0x0DF2 }

    /// Which controller was last read, for its name: "DUALSHOCK 4" or "DualSense".
    private(set) var kind = "DUALSHOCK 4"

    /// Asking for a feature report switches the controller to full reports over Bluetooth:
    /// report 0x02 for a DualShock 4, 0x05 for a DualSense.
    private func requestFullReports(_ device: IOHIDDevice) {
        devicesSeen += 1
        if !connectedDevices.contains(where: { CFEqual($0, device) }) { connectedDevices.append(device) }
        let product = (IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? Int) ?? 0
        // The controller can take seconds to answer (asleep, or slow over Bluetooth). Asking
        // on the main thread froze Moxa for that long at launch and whenever one connected.
        let report: CFIndex = DS4Reader.isDualSense(product) ? 0x05 : 0x02
        DispatchQueue.global(qos: .utility).async {
            var buffer = [UInt8](repeating: 0, count: 64)
            var length = CFIndex(buffer.count)
            _ = IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, report, &buffer, &length)
        }
    }

    private func parse(_ bytes: UnsafeBufferPointer<UInt8>, reportID: UInt32, dualSense: Bool) {
        lastID = reportID
        lastLength = bytes.count
        // Some paths include the report ID as the first byte, some don't.
        let shift = (bytes.first.map { UInt32($0) == reportID } ?? false) ? 0 : -1
        if dualSense {
            // DualSense: low 4 bits are the level (0–10), high 4 bits the state:
            // 0 on battery, 1 charging, 2 full.
            let index: Int
            switch reportID {
            case 0x31: index = 54 + shift    // Bluetooth full report
            case 0x01: index = 53 + shift    // USB report
            default: return
            }
            guard index >= 0, bytes.count > index, bytes.count >= 40 else { return }
            let status = bytes[index]
            lastStatus = status
            let state = Int(status >> 4)
            charging = state == 1
            level = state == 2 ? 1 : min(Double(Int(status & 0x0F) * 10 + 5), 100) / 100
            kind = "DualSense"
            lastUpdate = Date()
            return
        }
        kind = "DUALSHOCK 4"
        let index: Int
        switch reportID {
        case 0x11: index = 32 + shift    // Bluetooth full report
        case 0x01: index = 30 + shift    // USB report (Bluetooth short reports are too small)
        default: return
        }
        guard index >= 0, bytes.count > index, bytes.count >= 20 else { return }
        let status = bytes[index]
        lastStatus = status
        let cable = (status >> 4) & 1 == 1
        var capacity = Int(status & 0x0F)
        // On a cable, 0–10 means charging and 11 means full. On battery it reports 0–9.
        charging = cable && capacity <= 10
        if !cable { capacity += 1 }
        level = Double(min(capacity, 10)) / 10
        lastUpdate = Date()
    }
}

/// Battery for connected game controllers (PS4 and PS5 DualShock / DualSense, Xbox and
/// others), read through macOS's game controller support.
enum ControllerReader {
    nonisolated(unsafe) private static var known: [GCController]?
    nonisolated(unsafe) private static var watching = false

    /// macOS's controller list. Asking for it goes out to a system service and waits, so it's
    /// asked once and then only again after a controller connects or disconnects (it used
    /// to be asked every 10 seconds on the main thread).
    private static func controllers() -> [GCController] {
        if !watching {
            watching = true
            for name in [Notification.Name.GCControllerDidConnect, Notification.Name.GCControllerDidDisconnect] {
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                    ControllerReader.known = nil
                }
            }
        }
        if let known { return known }
        let list = GCController.controllers()
        known = list
        return list
    }

    struct Info {
        let name: String
        let level: Double     // 0...1
        let charging: Bool
    }

    static func all() -> [Info] {
        let ds4 = DS4Reader.shared
        var usedDS4 = false
        var list: [Info] = controllers().compactMap { c in
            let name = c.vendorName ?? "Game controller"
            let isSony = ["DualShock", "DualSense"].contains {
                c.productCategory.localizedCaseInsensitiveContains($0) || name.localizedCaseInsensitiveContains($0)
            }
            // PlayStation controllers: use the controller's own report, which gets charging right.
            if isSony, ds4.isFresh, let level = ds4.level {
                usedDS4 = true
                return Info(name: name, level: level, charging: ds4.charging)
            }
            guard let b = c.battery else { return nil }
            return Info(name: name, level: Double(min(max(b.batteryLevel, 0), 1)),
                        charging: b.batteryState == .charging)
        }
        // A PS4 controller that macOS hasn't listed as a game controller yet.
        if !usedDS4, ds4.isFresh, let level = ds4.level {
            list.append(Info(name: ds4.kind, level: level, charging: ds4.charging))
        }
        return list
    }

    /// The first connected controller, for the Touch Bar and Control Strip.
    static var primary: Info? { all().first }

    static func devices() -> [BTDevice] {
        all().map {
            BTDevice(name: $0.name, symbol: "gamecontroller",
                     levels: [BTLevel(label: $0.charging ? "⚡︎" : "", value: $0.level)])
        }
    }
}
