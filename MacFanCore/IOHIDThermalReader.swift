import Foundation
import IOKit

// MARK: - IOHID Private API Declarations
// Standard IOKit.hid symbols used by macOS thermal monitors on Apple Silicon.

private typealias IOHIDEventSystemClientRef = OpaquePointer
private typealias IOHIDServiceClientRef = OpaquePointer
private typealias IOHIDEventRef = OpaquePointer

@_silgen_name("IOHIDEventSystemClientCreate")
private func IOHIDEventSystemClientCreate(_ allocator: CFAllocator?) -> IOHIDEventSystemClientRef?

@_silgen_name("IOHIDEventSystemClientSetMatching")
private func IOHIDEventSystemClientSetMatching(_ client: IOHIDEventSystemClientRef, _ match: CFDictionary)

@_silgen_name("IOHIDEventSystemClientCopyServices")
private func IOHIDEventSystemClientCopyServices(_ client: IOHIDEventSystemClientRef) -> CFArray?

@_silgen_name("IOHIDServiceClientCopyProperty")
private func IOHIDServiceClientCopyProperty(_ service: IOHIDServiceClientRef, _ key: CFString) -> CFTypeRef?

@_silgen_name("IOHIDServiceClientCopyEvent")
private func IOHIDServiceClientCopyEvent(
    _ service: IOHIDServiceClientRef,
    _ type: Int64,
    _ options: Int32,
    _ timeout: Int64
) -> IOHIDEventRef?

@_silgen_name("IOHIDEventGetFloatValue")
private func IOHIDEventGetFloatValue(_ event: IOHIDEventRef, _ field: UInt32) -> Double

private let kIOHIDEventTypeTemperature: Int64 = 15
private let kIOHIDEventFieldTemperatureLevel: UInt32 = 15 << 16

public final class IOHIDThermalReader: @unchecked Sendable {
    private let lock = NSLock()
    private var client: IOHIDEventSystemClientRef?
    private var cachedNames: [String: String] = [:]

    public init() {}

    public func readTemperatures() -> [ThermalSensor] {
        lock.lock()
        defer { lock.unlock() }

        if client == nil {
            guard let created = IOHIDEventSystemClientCreate(kCFAllocatorDefault) else {
                return []
            }
            let matching: [String: Any] = [
                "PrimaryUsagePage": 0xFF00,
                "PrimaryUsage": 5
            ]
            IOHIDEventSystemClientSetMatching(created, matching as CFDictionary)
            client = created
        }

        guard let client,
              let servicesCF = IOHIDEventSystemClientCopyServices(client) else {
            return []
        }

        let count = CFArrayGetCount(servicesCF)
        var results: [ThermalSensor] = []
        results.reserveCapacity(count)

        for i in 0..<count {
            let rawPtr = CFArrayGetValueAtIndex(servicesCF, i)
            let service = unsafeBitCast(rawPtr, to: IOHIDServiceClientRef.self)

            guard let event = IOHIDServiceClientCopyEvent(service, kIOHIDEventTypeTemperature, 0, 0) else {
                continue
            }

            let temp = IOHIDEventGetFloatValue(event, kIOHIDEventFieldTemperatureLevel)
            guard temp.isFinite, temp > 5.0, temp < 125.0 else {
                continue
            }

            let rawName: String
            if let prop = IOHIDServiceClientCopyProperty(service, "Product" as CFString) as? String,
               !prop.isEmpty {
                rawName = prop
            } else {
                rawName = "Thermal Sensor \(i)"
            }

            // Skip static calibration constants exposed on Apple Silicon PMUs
            if rawName.lowercased().contains("tcal") {
                continue
            }

            let cleanName = internCleanName(rawName)
            let category = categorize(rawName)
            let id = "hid:\(rawName)"

            results.append(
                ThermalSensor(
                    id: id,
                    name: cleanName,
                    category: category,
                    temperatureCelsius: temp
                )
            )
        }

        return results.sorted { $0.temperatureCelsius > $1.temperatureCelsius }
    }

    private func internCleanName(_ raw: String) -> String {
        if let existing = cachedNames[raw] {
            return existing
        }
        var cleaned = raw
            .replacingOccurrences(of: "PMU tdie", with: "SoC Die ")
            .replacingOccurrences(of: "PMU2 tdie", with: "SoC Die 2 ")
            .replacingOccurrences(of: "PMU tdev", with: "PMU Dev ")
            .replacingOccurrences(of: "PMU TP", with: "Chip Power ")
            .replacingOccurrences(of: "SOC MTR Temp Sensor", with: "SoC MTR ")
            .replacingOccurrences(of: "eACC MTR Temp Sensor", with: "E-Core ")
            .replacingOccurrences(of: "pACC MTR Temp Sensor", with: "P-Core ")
            .replacingOccurrences(of: "ANE MTR Temp Sensor", with: "Neural Engine ")
            .replacingOccurrences(of: "GPU MTR Temp Sensor", with: "GPU ")
            .replacingOccurrences(of: "NAND CH0 temp", with: "SSD NAND")
            .replacingOccurrences(of: "gas gauge battery", with: "Battery")
            .trimmingCharacters(in: .whitespaces)
        if cleaned.isEmpty { cleaned = raw }
        cachedNames[raw] = cleaned
        return cleaned
    }

    private func categorize(_ raw: String) -> SensorCategory {
        let lower = raw.lowercased()
        if lower.contains("gpu") || (lower.contains("pmu tp") && lower.hasSuffix("g")) {
            return .gpu
        }
        if lower.contains("eacc") || lower.contains("pacc") || lower.contains("cpu") {
            return .cpu
        }
        if lower.contains("soc") || lower.contains("tdie") || lower.contains("pmu") || lower.contains("ane") {
            return .soc
        }
        if lower.contains("nand") || lower.contains("ssd") || lower.contains("drive") {
            return .storage
        }
        if lower.contains("battery") || lower.contains("gas gauge") {
            return .battery
        }
        return .other
    }
}
