import Foundation
import IOKit

/// Mirrors the C struct the AppleSMC driver expects (80 bytes). Fields are laid out
/// by hand, with explicit padding, so the memory layout matches C exactly.
struct SMCParam {
    var key: UInt32 = 0
    var verMajor: UInt8 = 0, verMinor: UInt8 = 0, verBuild: UInt8 = 0, verReserved: UInt8 = 0
    var verRelease: UInt16 = 0
    var pad0: UInt16 = 0
    var pVersion: UInt16 = 0, pLength: UInt16 = 0
    var cpuPLimit: UInt32 = 0, gpuPLimit: UInt32 = 0, memPLimit: UInt32 = 0
    var dataSize: UInt32 = 0
    var dataType: UInt32 = 0
    var dataAttributes: UInt8 = 0
    var pad1: UInt8 = 0, pad2: UInt8 = 0, pad3: UInt8 = 0
    var result: UInt8 = 0
    var status: UInt8 = 0
    var data8: UInt8 = 0
    var pad4: UInt8 = 0
    var data32: UInt32 = 0
    var bytes: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8)
        = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
           0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
}

public struct FanInfo: Identifiable, Equatable {
    public let index: Int
    public let actual: Double
    public let min: Double
    public let max: Double
    public var id: Int { index }
}

public final class SMC {
    private var conn: io_connect_t = 0
    private static let readKey: UInt8 = 5, writeKey: UInt8 = 6, keyInfo: UInt8 = 9

    public init?() {
        guard MemoryLayout<SMCParam>.size == 80 else { return nil }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &conn) == kIOReturnSuccess else { return nil }
    }

    deinit { IOServiceClose(conn) }

    private func call(_ input: inout SMCParam) -> SMCParam? {
        var output = SMCParam()
        var size = MemoryLayout<SMCParam>.stride
        let r = IOConnectCallStructMethod(conn, 2, &input, MemoryLayout<SMCParam>.stride, &output, &size)
        guard r == kIOReturnSuccess, output.result == 0 else { return nil }
        return output
    }

    private static func code(_ key: String) -> UInt32 {
        key.utf8.prefix(4).reduce(0) { ($0 << 8) | UInt32($1) }
    }

    private static func name(_ code: UInt32) -> String {
        String(bytes: [24, 16, 8, 0].map { UInt8((code >> $0) & 0xFF) }, encoding: .ascii) ?? ""
    }

    public func info(_ key: String) -> (size: Int, type: String)? {
        var input = SMCParam()
        input.key = Self.code(key)
        input.data8 = Self.keyInfo
        guard let out = call(&input) else { return nil }
        return (Int(out.dataSize), Self.name(out.dataType))
    }

    public func read(_ key: String) -> (type: String, bytes: [UInt8])? {
        var input = SMCParam()
        input.key = Self.code(key)
        input.data8 = Self.keyInfo
        guard let meta = call(&input) else { return nil }
        input.dataSize = meta.dataSize
        input.data8 = Self.readKey
        guard let out = call(&input) else { return nil }
        let bytes = withUnsafeBytes(of: out.bytes) { Array($0.prefix(Int(meta.dataSize))) }
        return (Self.name(meta.dataType), bytes)
    }

    @discardableResult
    public func write(_ key: String, _ bytes: [UInt8]) -> Bool {
        var input = SMCParam()
        input.key = Self.code(key)
        input.data8 = Self.keyInfo
        guard let meta = call(&input) else { return false }
        input.dataSize = meta.dataSize
        input.data8 = Self.writeKey
        withUnsafeMutableBytes(of: &input.bytes) { buf in
            for (i, b) in bytes.prefix(Int(meta.dataSize)).enumerated() { buf[i] = b }
        }
        return call(&input) != nil
    }

    public func number(_ key: String) -> Double? {
        guard let (type, b) = read(key), !b.isEmpty else { return nil }
        switch type {
        case "flt " where b.count >= 4:
            return Double(Float(bitPattern: UInt32(b[0]) | UInt32(b[1]) << 8 | UInt32(b[2]) << 16 | UInt32(b[3]) << 24))
        case "fpe2" where b.count >= 2:
            return Double(UInt16(b[0]) << 8 | UInt16(b[1])) / 4
        case "sp78" where b.count >= 2:
            return Double(Int16(bitPattern: UInt16(b[0]) << 8 | UInt16(b[1]))) / 256
        case "ui8 ", "flag":
            return Double(b[0])
        case "ui16" where b.count >= 2:
            return Double(UInt16(b[0]) << 8 | UInt16(b[1]))
        case "ui32" where b.count >= 4:
            return Double(UInt32(b[0]) << 24 | UInt32(b[1]) << 16 | UInt32(b[2]) << 8 | UInt32(b[3]))
        default:
            return nil
        }
    }

    @discardableResult
    public func setNumber(_ key: String, _ value: Double) -> Bool {
        guard let (_, type) = info(key) else { return false }
        switch type {
        case "flt ":
            let v = Float(value).bitPattern
            return write(key, [UInt8(v & 0xFF), UInt8(v >> 8 & 0xFF), UInt8(v >> 16 & 0xFF), UInt8(v >> 24)])
        case "fpe2":
            let v = UInt16(Swift.max(0, Swift.min(16383, value * 4)))
            return write(key, [UInt8(v >> 8), UInt8(v & 0xFF)])
        case "ui8 ", "flag":
            return write(key, [UInt8(Swift.max(0, Swift.min(255, value)))])
        case "ui16":
            let v = UInt16(Swift.max(0, Swift.min(65535, value)))
            return write(key, [UInt8(v >> 8), UInt8(v & 0xFF)])
        default:
            return false
        }
    }

    // MARK: Fans

    public func fans() -> [FanInfo] {
        let count = Int(number("FNum") ?? 0)
        return (0..<count).compactMap { i in
            guard let actual = number("F\(i)Ac") else { return nil }
            let lo = number("F\(i)Mn") ?? 0
            let hi = number("F\(i)Mx") ?? Swift.max(actual, 1)
            return FanInfo(index: i, actual: actual, min: lo, max: Swift.max(hi, lo + 1))
        }
    }

    /// Sets every fan to a point between its own minimum (0) and maximum (1).
    /// Never goes below the minimum Apple set for that fan.
    public func setLevel(_ level: Double) -> Bool {
        let level = Swift.min(1, Swift.max(0, level))
        var ok = !fans().isEmpty
        for f in fans() {
            let target = f.min + (f.max - f.min) * level
            if info("F\(f.index)Md") != nil {
                // Apple silicon and recent Intel Macs: switch the fan to manual, then set a target.
                if info("Ftst") != nil { setNumber("Ftst", 1) }
                ok = setNumber("F\(f.index)Md", 1) && setNumber("F\(f.index)Tg", target) && ok
            } else if let forced = number("FS! ") {
                // Older Intel Macs: set the fan's "forced" bit, then its target.
                let bits = UInt16(forced) | UInt16(1 << f.index)
                ok = write("FS! ", [UInt8(bits >> 8), UInt8(bits & 0xFF)]) && setNumber("F\(f.index)Tg", target) && ok
            } else {
                ok = false
            }
        }
        return ok
    }

    /// Hands every fan back to macOS.
    public func setAuto() -> Bool {
        var ok = true
        for f in fans() where info("F\(f.index)Md") != nil {
            ok = setNumber("F\(f.index)Md", 0) && ok
        }
        if info("FS! ") != nil { ok = write("FS! ", [0, 0]) && ok }
        if info("Ftst") != nil { setNumber("Ftst", 0) }
        return ok
    }
}
