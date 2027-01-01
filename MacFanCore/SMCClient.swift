import Foundation
import IOKit

// MARK: - AppleSMC C-Compatible Structs (80 bytes, exact C ABI offsets)

public struct SMCKeyData_keyInfo_t {
    public var dataSize: UInt32 = 0
    public var dataType: UInt32 = 0
    public var dataAttributes: UInt8 = 0
}

/// Guaranteed 80-byte C-ABI compatible buffer matching AppleSMC's `SMCKeyData_t`.
public struct SMCKeyData_t {
    private var storage: (
        UInt64, UInt64, UInt64, UInt64, UInt64,
        UInt64, UInt64, UInt64, UInt64, UInt64
    ) = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0)

    public init() {}

    public var key: UInt32 {
        get { read(offset: 0) }
        set { write(newValue, offset: 0) }
    }

    public var keyInfo: SMCKeyData_keyInfo_t {
        get {
            SMCKeyData_keyInfo_t(
                dataSize: read(offset: 28),
                dataType: read(offset: 32),
                dataAttributes: read(offset: 36)
            )
        }
        set {
            write(newValue.dataSize, offset: 28)
            write(newValue.dataType, offset: 32)
            write(newValue.dataAttributes, offset: 36)
        }
    }

    public var result: UInt8 {
        get { read(offset: 40) }
        set { write(newValue, offset: 40) }
    }

    public var status: UInt8 {
        get { read(offset: 41) }
        set { write(newValue, offset: 41) }
    }

    public var data8: UInt8 {
        get { read(offset: 42) }
        set { write(newValue, offset: 42) }
    }

    public var data32: UInt32 {
        get { read(offset: 44) }
        set { write(newValue, offset: 44) }
    }

    public var bytesArray: [UInt8] {
        withUnsafeBytes(of: storage) { raw in
            Array(raw[48..<80])
        }
    }

    public mutating func setBytes(_ source: [UInt8]) {
        withUnsafeMutableBytes(of: &storage) { raw in
            for i in 0..<32 {
                raw[48 + i] = i < source.count ? source[i] : 0
            }
        }
    }

    private func read<T>(offset: Int) -> T {
        withUnsafeBytes(of: storage) { raw in
            raw.loadUnaligned(fromByteOffset: offset, as: T.self)
        }
    }

    private mutating func write<T>(_ value: T, offset: Int) {
        withUnsafeMutableBytes(of: &storage) { raw in
            raw.storeBytes(of: value, toByteOffset: offset, as: T.self)
        }
    }
}

// MARK: - SMC Data Type Codecs

public enum SMCCodec {
    public static func fourCC(_ string: String) -> UInt32 {
        var result: UInt32 = 0
        for byte in string.utf8.prefix(4) {
            result = (result << 8) | UInt32(byte)
        }
        return result
    }

    public static func string(fromFourCC code: UInt32) -> String {
        let bytes: [UInt8] = [
            UInt8((code >> 24) & 0xFF),
            UInt8((code >> 16) & 0xFF),
            UInt8((code >> 8) & 0xFF),
            UInt8(code & 0xFF)
        ]
        return String(bytes: bytes, encoding: .ascii) ?? "????"
    }

    public static func decodeFloat32(_ bytes: [UInt8]) -> Double? {
        guard bytes.count >= 4 else { return nil }
        let bits = UInt32(bytes[0])
            | (UInt32(bytes[1]) << 8)
            | (UInt32(bytes[2]) << 16)
            | (UInt32(bytes[3]) << 24)
        let val = Double(Float(bitPattern: bits))
        return val.isFinite ? val : nil
    }

    public static func encodeFloat32(_ value: Double) -> [UInt8] {
        let bits = Float(value).bitPattern
        return [
            UInt8(bits & 0xFF),
            UInt8((bits >> 8) & 0xFF),
            UInt8((bits >> 16) & 0xFF),
            UInt8((bits >> 24) & 0xFF)
        ]
    }

    public static func decodeFPE2(_ bytes: [UInt8]) -> Double? {
        guard bytes.count >= 2 else { return nil }
        let raw = (UInt16(bytes[0]) << 8) | UInt16(bytes[1])
        return Double(raw) / 4.0
    }

    public static func encodeFPE2(_ value: Double) -> [UInt8] {
        let clamped = max(0.0, min(16383.75, value))
        let raw = UInt16((clamped * 4.0).rounded())
        return [UInt8((raw >> 8) & 0xFF), UInt8(raw & 0xFF)]
    }

    public static func decodeSP78(_ bytes: [UInt8]) -> Double? {
        guard bytes.count >= 2 else { return nil }
        let raw = Int16(bitPattern: (UInt16(bytes[0]) << 8) | UInt16(bytes[1]))
        return Double(raw) / 256.0
    }
}

public enum SMCError: LocalizedError {
    case serviceNotFound
    case openFailed(kern_return_t)
    case callFailed(kern_return_t, UInt8)
    case invalidKey(String)
    case unsupportedType(String)

    public var errorDescription: String? {
        switch self {
        case .serviceNotFound: return "AppleSMC service not found"
        case .openFailed(let kr): return "Failed to open AppleSMC (kr=\(kr))"
        case .callFailed(let kr, let res): return "SMC call failed (kr=\(kr), result=\(res))"
        case .invalidKey(let key): return "Invalid SMC key: \(key)"
        case .unsupportedType(let t): return "Unsupported SMC data type: \(t)"
        }
    }
}

// MARK: - SMCClient

public final class SMCClient: @unchecked Sendable {
    private static let kSMCHandleYPCEvent: UInt32 = 2
    private static let kSMCReadKey: UInt8 = 5
    private static let kSMCWriteKey: UInt8 = 6
    private static let kSMCGetKeyInfo: UInt8 = 9

    private let lock = NSLock()
    private var connection: io_connect_t = 0
    private var keyInfoCache: [String: SMCKeyData_keyInfo_t] = [:]
    private var missingKeys = Set<String>()
    private var cachedFanCount: Int?
    private var cachedFanMeta: [Int: (name: String, minRPM: Double, maxRPM: Double)] = [:]

    public init() {}

    deinit {
        if connection != 0 {
            IOServiceClose(connection)
            connection = 0
        }
    }

    private func ensureOpen() throws -> io_connect_t {
        if connection != 0 { return connection }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else {
            throw SMCError.serviceNotFound
        }
        defer { IOObjectRelease(service) }

        var conn: io_connect_t = 0
        let kr = IOServiceOpen(service, mach_task_self_, 0, &conn)
        guard kr == KERN_SUCCESS else {
            throw SMCError.openFailed(kr)
        }
        connection = conn
        return conn
    }

    private func callSMC(_ input: inout SMCKeyData_t) throws -> SMCKeyData_t {
        let conn = try ensureOpen()
        var output = SMCKeyData_t()
        var outputSize = MemoryLayout<SMCKeyData_t>.stride
        let inputSize = MemoryLayout<SMCKeyData_t>.stride

        let kr = IOConnectCallStructMethod(
            conn,
            Self.kSMCHandleYPCEvent,
            &input,
            inputSize,
            &output,
            &outputSize
        )
        guard kr == KERN_SUCCESS else {
            throw SMCError.callFailed(kr, output.result)
        }
        guard output.result == 0 else {
            throw SMCError.callFailed(kr, output.result)
        }
        return output
    }

    private func getKeyInfo(_ key: String) throws -> SMCKeyData_keyInfo_t {
        if let cached = keyInfoCache[key] {
            return cached
        }
        if missingKeys.contains(key) {
            throw SMCError.invalidKey(key)
        }
        guard key.count == 4 else { throw SMCError.invalidKey(key) }
        var input = SMCKeyData_t()
        input.key = SMCCodec.fourCC(key)
        input.data8 = Self.kSMCGetKeyInfo
        do {
            let output = try callSMC(&input)
            keyInfoCache[key] = output.keyInfo
            return output.keyInfo
        } catch {
            missingKeys.insert(key)
            throw error
        }
    }

    public func readKey(_ key: String) throws -> (type: String, bytes: [UInt8]) {
        lock.lock()
        defer { lock.unlock() }
        return try readKeyLocked(key)
    }

    private func readKeyLocked(_ key: String) throws -> (type: String, bytes: [UInt8]) {
        let info = try getKeyInfo(key)
        var input = SMCKeyData_t()
        input.key = SMCCodec.fourCC(key)
        input.keyInfo.dataSize = info.dataSize
        input.data8 = Self.kSMCReadKey
        let output = try callSMC(&input)

        let count = Int(min(info.dataSize, 32))
        return (SMCCodec.string(fromFourCC: info.dataType), Array(output.bytesArray.prefix(count)))
    }

    public func writeKey(_ key: String, bytes: [UInt8]) throws {
        lock.lock()
        defer { lock.unlock() }
        try writeKeyLocked(key, bytes: bytes)
    }

    private func writeKeyLocked(_ key: String, bytes: [UInt8]) throws {
        let info = try getKeyInfo(key)
        var input = SMCKeyData_t()
        input.key = SMCCodec.fourCC(key)
        input.keyInfo.dataSize = info.dataSize
        input.data8 = Self.kSMCWriteKey
        input.setBytes(bytes)
        _ = try callSMC(&input)
    }

    // MARK: - Fan High-Level API

    public func readFans() -> [FanInfo] {
        lock.lock()
        defer { lock.unlock() }

        let count: Int
        if let cachedFanCount {
            count = cachedFanCount
        } else {
            guard let numData = try? readKeyLocked("FNum"),
                  let first = numData.bytes.first, first > 0 else {
                return []
            }
            count = Int(first)
            cachedFanCount = count
        }

        let forcedMask: UInt16? = {
            guard let fsData = try? readKeyLocked("FS! "), fsData.bytes.count >= 2 else { return nil }
            return (UInt16(fsData.bytes[0]) << 8) | UInt16(fsData.bytes[1])
        }()

        var fans: [FanInfo] = []
        fans.reserveCapacity(count)

        for i in 0..<count {
            let meta: (name: String, minRPM: Double, maxRPM: Double)
            if let cached = cachedFanMeta[i] {
                meta = cached
            } else {
                let minRPM = readNumericLocked("F\(i)Mn") ?? 1200
                let maxRPM = readNumericLocked("F\(i)Mx") ?? 6000
                let name: String = {
                    if let idData = try? readKeyLocked("F\(i)ID"), idData.bytes.count > 4 {
                        let textBytes = idData.bytes.dropFirst(4).prefix { $0 != 0 }
                        if let parsed = String(bytes: textBytes, encoding: .utf8)?
                            .trimmingCharacters(in: .whitespacesAndNewlines),
                           !parsed.isEmpty {
                            return parsed
                        }
                    }
                    return count == 1 ? "Main Fan" : (i == 0 ? "Left Fan" : (i == 1 ? "Right Fan" : "Fan \(i + 1)"))
                }()
                meta = (name, minRPM, maxRPM)
                cachedFanMeta[i] = meta
            }

            let actual = readNumericLocked("F\(i)Ac") ?? 0
            let target = readNumericLocked("F\(i)Tg") ?? actual

            let isManual: Bool
            if let mdData = try? readKeyLocked("F\(i)Md"), let modeByte = mdData.bytes.first {
                isManual = (modeByte != 0)
            } else if let mask = forcedMask {
                isManual = (mask & (1 << i)) != 0
            } else {
                isManual = false
            }

            fans.append(
                FanInfo(
                    index: i,
                    name: meta.name,
                    actualRPM: actual,
                    minRPM: meta.minRPM,
                    maxRPM: meta.maxRPM,
                    targetRPM: target,
                    isManual: isManual
                )
            )
        }
        return fans
    }

    public func setFanManual(index: Int, targetRPM: Double) throws {
        lock.lock()
        defer { lock.unlock() }

        let minRPM = readNumericLocked("F\(index)Mn") ?? 1000
        let maxRPM = readNumericLocked("F\(index)Mx") ?? 6500
        let clamped = min(maxRPM, max(minRPM, targetRPM))

        // Prefer per-fan F<n>Md key (Apple Silicon), fall back to FS! bitmask (Intel)
        if let mdInfo = try? getKeyInfo("F\(index)Md") {
            let byteCount = max(1, Int(mdInfo.dataSize))
            var mdBytes = [UInt8](repeating: 0, count: byteCount)
            mdBytes[byteCount - 1] = 1
            try writeKeyLocked("F\(index)Md", bytes: mdBytes)
        } else if let fsData = try? readKeyLocked("FS! "), fsData.bytes.count >= 2 {
            var mask = (UInt16(fsData.bytes[0]) << 8) | UInt16(fsData.bytes[1])
            mask |= UInt16(1 << index)
            try writeKeyLocked("FS! ", bytes: [UInt8((mask >> 8) & 0xFF), UInt8(mask & 0xFF)])
        }

        let targetInfo = try getKeyInfo("F\(index)Tg")
        let typeStr = SMCCodec.string(fromFourCC: targetInfo.dataType)
        switch typeStr {
        case "flt ":
            try writeKeyLocked("F\(index)Tg", bytes: SMCCodec.encodeFloat32(clamped))
        case "fpe2":
            try writeKeyLocked("F\(index)Tg", bytes: SMCCodec.encodeFPE2(clamped))
        default:
            throw SMCError.unsupportedType(typeStr)
        }
    }

    public func setFanAuto(index: Int) throws {
        lock.lock()
        defer { lock.unlock() }
        try setFanAutoLocked(index: index)
    }

    public func restoreAllAuto() throws {
        lock.lock()
        defer { lock.unlock() }

        guard let numData = try? readKeyLocked("FNum"),
              let count = numData.bytes.first else {
            return
        }
        for i in 0..<Int(count) {
            try? setFanAutoLocked(index: i)
        }
    }

    private func setFanAutoLocked(index: Int) throws {
        if let mdInfo = try? getKeyInfo("F\(index)Md") {
            let mdBytes = [UInt8](repeating: 0, count: max(1, Int(mdInfo.dataSize)))
            try writeKeyLocked("F\(index)Md", bytes: mdBytes)
        } else if let fsData = try? readKeyLocked("FS! "), fsData.bytes.count >= 2 {
            var mask = (UInt16(fsData.bytes[0]) << 8) | UInt16(fsData.bytes[1])
            mask &= ~UInt16(1 << index)
            try writeKeyLocked("FS! ", bytes: [UInt8((mask >> 8) & 0xFF), UInt8(mask & 0xFF)])
        }
    }

    private func readNumericLocked(_ key: String) -> Double? {
        guard let (type, bytes) = try? readKeyLocked(key) else { return nil }
        switch type {
        case "flt ": return SMCCodec.decodeFloat32(bytes)
        case "fpe2": return SMCCodec.decodeFPE2(bytes)
        case "sp78": return SMCCodec.decodeSP78(bytes)
        case "ui8 ": return bytes.first.map(Double.init)
        case "ui16":
            guard bytes.count >= 2 else { return nil }
            return Double((UInt16(bytes[0]) << 8) | UInt16(bytes[1]))
        default: return nil
        }
    }

    /// SMC temperature keys for both Apple Silicon (CPU cores, GPU clusters, storage) and Intel Macs.
    public func readSMCTemperatures(
        categories: Set<SensorCategory>? = nil,
        sensorIDs: Set<String>? = nil
    ) -> [ThermalSensor] {
        lock.lock()
        defer { lock.unlock() }

        let knownKeys: [(String, String, SensorCategory)] = [
            // Apple Silicon Efficiency Cores (avg/core slot)
            ("Te01", "Efficiency Core 1", .cpu),
            ("Te05", "Efficiency Core 2", .cpu),
            ("Te09", "Efficiency Core 3", .cpu),
            ("Te0D", "Efficiency Core 4", .cpu),
            ("Te0S", "Efficiency Core 5", .cpu),
            // Apple Silicon Performance Cores (avg/core slot)
            ("Tp01", "Performance Core 1", .cpu),
            ("Tp05", "Performance Core 2", .cpu),
            ("Tp09", "Performance Core 3", .cpu),
            ("Tp0D", "Performance Core 4", .cpu),
            ("Tp0H", "Performance Core 5", .cpu),
            ("Tp0L", "Performance Core 6", .cpu),
            ("Tp0P", "Performance Core 7", .cpu),
            ("Tp0T", "Performance Core 8", .cpu),
            ("Tp0X", "Performance Core 9", .cpu),
            ("Tp0b", "Performance Core 10", .cpu),
            // Apple Silicon GPU Clusters
            ("Tg05", "GPU Cluster 1", .gpu),
            ("Tg0D", "GPU Cluster 2", .gpu),
            ("Tg0f", "GPU Cluster 3", .gpu),
            ("Tg0j", "GPU Cluster 4", .gpu),
            // Apple Silicon Memory Banks
            ("Tm00", "Memory Bank 1", .other),
            ("Tm04", "Memory Bank 2", .other),
            // Intel fallbacks
            ("TC0P", "CPU Proximity", .cpu),
            ("TC0D", "CPU Die", .cpu),
            ("TG0P", "GPU Proximity", .gpu),
            // Shared storage, battery & ambient
            ("TH0x", "SSD", .storage),
            ("TB0T", "Battery", .battery),
            ("Ts0P", "Trackpad", .other),
            ("TW0P", "Wi-Fi", .other)
        ]

        var results: [ThermalSensor] = []
        for (key, name, cat) in knownKeys {
            let id = "smc:\(key)"
            if let categories, let sensorIDs {
                if !categories.contains(cat) && !sensorIDs.contains(id) { continue }
            } else if let categories, !categories.contains(cat) {
                continue
            } else if let sensorIDs, !sensorIDs.contains(id) {
                continue
            }
            if let val = readNumericLocked(key), val > 5.0, val < 125.0 {
                results.append(
                    ThermalSensor(
                        id: id,
                        name: name,
                        category: cat,
                        temperatureCelsius: val
                    )
                )
            }
        }
        return results
    }
}
