import Foundation

public enum SensorCategory: String, Codable, Sendable, CaseIterable {
    case soc = "SoC"
    case cpu = "CPU"
    case gpu = "GPU"
    case storage = "Storage"
    case battery = "Battery"
    case other = "Other"

    public var symbolName: String {
        switch self {
        case .soc: return "cpu.fill"
        case .cpu: return "cpu"
        case .gpu: return "display"
        case .storage: return "internaldrive"
        case .battery: return "battery.100"
        case .other: return "thermometer.medium"
        }
    }

    public var plainDisplayName: String {
        switch self {
        case .soc: return "Chip"
        case .cpu: return "Processor"
        case .gpu: return "Graphics"
        case .storage: return "Storage"
        case .battery: return "Battery"
        case .other: return "Other"
        }
    }
}

public struct ThermalSensor: Identifiable, Equatable, Sendable, Codable {
    public let id: String
    public let name: String
    public let category: SensorCategory
    public let temperatureCelsius: Double

    public var friendlyName: String {
        Self.formatFriendlyName(name)
    }

    public static func formatFriendlyName(_ raw: String) -> String {
        let replacements: [(String, String)] = [
            ("SoC Die 2 ", "Power Chip B "),
            ("SoC Die 2", "Power Chip B"),
            ("SoC Die ", "Power Chip "),
            ("PMU Dev ", "Power Area "),
            ("SoC MTR ", "Chip "),
            ("E-Core ", "Efficiency Core "),
            ("P-Core ", "Performance Core "),
            ("GPU ", "Graphics "),
            ("SSD NAND", "SSD"),
            ("CPU Proximity", "Processor Area"),
            ("CPU Die", "Processor Core"),
            ("GPU Proximity", "Graphics Area"),
            ("Airport / Wi-Fi", "Wi-Fi")
        ]

        var text = raw
        for (target, replacement) in replacements {
            text = text.replacingOccurrences(of: target, with: replacement)
        }
        while text.contains("  ") {
            text = text.replacingOccurrences(of: "  ", with: " ")
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? raw : trimmed
    }

    public init(id: String, name: String, category: SensorCategory, temperatureCelsius: Double) {
        self.id = id
        self.name = name
        self.category = category
        self.temperatureCelsius = temperatureCelsius
    }
}

public struct FanInfo: Identifiable, Equatable, Sendable {
    public let index: Int
    public let name: String
    public let actualRPM: Double
    public let minRPM: Double
    public let maxRPM: Double
    public let targetRPM: Double
    public let isManual: Bool
    public let isSimulated: Bool

    public var id: Int { index }

    public var normalizedLoad: Double {
        let span = max(1.0, maxRPM - minRPM)
        return min(1.0, max(0.0, (actualRPM - minRPM) / span))
    }

    public init(
        index: Int,
        name: String,
        actualRPM: Double,
        minRPM: Double,
        maxRPM: Double,
        targetRPM: Double,
        isManual: Bool,
        isSimulated: Bool = false
    ) {
        self.index = index
        self.name = name
        self.actualRPM = actualRPM
        self.minRPM = minRPM
        self.maxRPM = maxRPM
        self.targetRPM = targetRPM
        self.isManual = isManual
        self.isSimulated = isSimulated
    }
}

public struct ThermalSnapshot: Equatable, Sendable {
    public let timestamp: Date
    public let sensors: [ThermalSensor]
    public let fans: [FanInfo]
    public let primaryTemp: Double
    public let socTemp: Double?
    public let cpuAvgTemp: Double?
    public let gpuTemp: Double?
    public let displayHash: Int

    public init(
        timestamp: Date = Date(),
        sensors: [ThermalSensor],
        fans: [FanInfo]
    ) {
        self.timestamp = timestamp
        self.sensors = sensors
        self.fans = fans

        let socSensors = sensors.filter { $0.category == .soc }
        let cpuSensors = sensors.filter { $0.category == .cpu }
        let gpuSensors = sensors.filter { $0.category == .gpu }

        let socMax = socSensors.map(\.temperatureCelsius).max()
        let cpuAvg = cpuSensors.isEmpty ? nil : cpuSensors.map(\.temperatureCelsius).reduce(0, +) / Double(cpuSensors.count)
        let gpuMax = gpuSensors.map(\.temperatureCelsius).max()

        self.socTemp = socMax
        self.cpuAvgTemp = cpuAvg
        self.gpuTemp = gpuMax
        self.primaryTemp = socMax ?? cpuAvg ?? gpuMax ?? sensors.map(\.temperatureCelsius).max() ?? 0.0

        // Quantize display-critical fields so SwiftUI skips redundant re-renders
        var hasher = Hasher()
        hasher.combine(Int((self.primaryTemp * 2.0).rounded())) // 0.5°C bucket
        hasher.combine(socMax.map { Int(($0 * 2.0).rounded()) })
        hasher.combine(cpuAvg.map { Int(($0 * 2.0).rounded()) })
        hasher.combine(gpuMax.map { Int(($0 * 2.0).rounded()) })
        for fan in fans {
            hasher.combine(fan.index)
            hasher.combine(Int((fan.actualRPM / 10.0).rounded())) // 10 RPM bucket
            hasher.combine(Int((fan.targetRPM / 10.0).rounded()))
            hasher.combine(fan.isManual)
        }
        hasher.combine(sensors.count)
        self.displayHash = hasher.finalize()
    }

    public func isVisuallyEquivalent(to other: ThermalSnapshot) -> Bool {
        displayHash == other.displayHash
    }

    public var storageTemp: Double? {
        sensors.filter { $0.category == .storage }.map(\.temperatureCelsius).max()
    }

    public var batteryTemp: Double? {
        sensors.filter { $0.category == .battery }.map(\.temperatureCelsius).max()
    }

    public var hottestTemp: Double? {
        sensors.map(\.temperatureCelsius).max()
    }
}

public struct SensorChoiceGroup: Equatable, Sendable {
    public let category: SensorCategory
    public let choices: [MainTempSource]

    public init(category: SensorCategory, choices: [MainTempSource]) {
        self.category = category
        self.choices = choices
    }
}

public enum MainTempSource: Equatable, Hashable, Codable, Sendable {
    case chip
    case cpu
    case gpu
    case hottest
    case storage
    case battery
    case sensor(id: String, fallbackName: String)

    public static let topChoices: [MainTempSource] = [.chip, .cpu, .gpu, .hottest]

    public func resolveTemperature(in snapshot: ThermalSnapshot) -> Double? {
        switch self {
        case .chip:
            if let soc = snapshot.socTemp { return soc }
            return snapshot.primaryTemp > 0 ? snapshot.primaryTemp : nil
        case .cpu:
            return snapshot.cpuAvgTemp
        case .gpu:
            return snapshot.gpuTemp
        case .hottest:
            return snapshot.hottestTemp
        case .storage:
            return snapshot.storageTemp
        case .battery:
            return snapshot.batteryTemp
        case .sensor(let id, _):
            return snapshot.sensors.first(where: { $0.id == id })?.temperatureCelsius
        }
    }

    public func displayName(in snapshot: ThermalSnapshot) -> String {
        switch self {
        case .chip:
            return "Chip"
        case .cpu:
            return "Processor"
        case .gpu:
            return "Graphics"
        case .hottest:
            return "Hottest"
        case .storage:
            return "Storage"
        case .battery:
            return "Battery"
        case .sensor(let id, let fallbackName):
            if let sensor = snapshot.sensors.first(where: { $0.id == id }) {
                return sensor.friendlyName
            }
            return ThermalSensor.formatFriendlyName(fallbackName)
        }
    }

    public func shortLabel(in snapshot: ThermalSnapshot) -> String {
        switch self {
        case .chip:
            return "Chip"
        case .cpu:
            return "CPU"
        case .gpu:
            return "GPU"
        case .hottest:
            return "Hottest"
        case .storage:
            return "SSD"
        case .battery:
            return "Battery"
        case .sensor:
            return displayName(in: snapshot)
        }
    }

    public static func availableTopChoices(in snapshot: ThermalSnapshot) -> [MainTempSource] {
        guard !snapshot.sensors.isEmpty else { return topChoices }
        let available = topChoices.filter { $0.resolveTemperature(in: snapshot) != nil }
        return available.isEmpty ? topChoices : available
    }

    public static func groupedAllChoices(in snapshot: ThermalSnapshot) -> [SensorChoiceGroup] {
        var seen = Set<String>()
        let unique = snapshot.sensors.filter { seen.insert($0.id).inserted }
        guard !unique.isEmpty else { return [] }

        let orderedCategories: [SensorCategory] = [.soc, .cpu, .gpu, .storage, .battery, .other]
        return orderedCategories.compactMap { category in
            let sensors = unique
                .filter { $0.category == category }
                .sorted { lhs, rhs in
                    if lhs.temperatureCelsius != rhs.temperatureCelsius {
                        return lhs.temperatureCelsius > rhs.temperatureCelsius
                    }
                    return lhs.friendlyName < rhs.friendlyName
                }
            guard !sensors.isEmpty else { return nil }

            let choices: [MainTempSource]
            switch category {
            case .storage:
                if sensors.count == 1 {
                    choices = [.storage]
                } else {
                    choices = [.storage] + sensors.map { .sensor(id: $0.id, fallbackName: $0.friendlyName) }
                }
            case .battery:
                if sensors.count == 1 {
                    choices = [.battery]
                } else {
                    choices = [.battery] + sensors.map { .sensor(id: $0.id, fallbackName: $0.friendlyName) }
                }
            case .soc, .cpu, .gpu, .other:
                choices = sensors.map { .sensor(id: $0.id, fallbackName: $0.friendlyName) }
            }
            return SensorChoiceGroup(category: category, choices: choices)
        }
    }
}
