import Foundation
import MacFanCore
import Observation
import ServiceManagement

public enum TemperatureUnit: String, CaseIterable, Identifiable, Codable {
    case celsius = "°C"
    case fahrenheit = "°F"

    public var id: String { rawValue }

    public func convert(_ celsius: Double) -> Double {
        switch self {
        case .celsius: return celsius
        case .fahrenheit: return celsius * 9.0 / 5.0 + 32.0
        }
    }

    public func format(_ celsius: Double, decimals: Int = 0) -> String {
        let value = convert(celsius)
        return String(format: "%.\(decimals)f%@", value, rawValue)
    }
}

public enum MenuBarDisplayMode: String, CaseIterable, Identifiable, Codable {
    case tempAndRPM = "Temp & RPM"
    case tempOnly = "Temp Only"
    case rpmOnly = "RPM Only"
    case iconOnly = "Icon Only"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .tempAndRPM: return "Dial & Temp"
        case .tempOnly: return "Temp Only"
        case .rpmOnly: return "Speed Only"
        case .iconOnly: return "Icon Only"
        }
    }
}

@MainActor
@Observable
public final class AppSettings {
    private enum Keys {
        static let tempUnit = "macfan.tempUnit"
        static let mainTempSource = "macfan.mainTempSource"
        static let pollInterval = "macfan.pollInterval"
        static let menuBarDisplay = "macfan.menuBarDisplay"
        static let activePreset = "macfan.activePreset"
        static let fanModes = "macfan.fanModes"
        static let simulateFans = "macfan.simulateFans"
    }

    public var temperatureUnit: TemperatureUnit {
        didSet { UserDefaults.standard.set(temperatureUnit.rawValue, forKey: Keys.tempUnit) }
    }

    public var mainTempSource: MainTempSource {
        didSet {
            if let data = try? JSONEncoder().encode(mainTempSource) {
                UserDefaults.standard.set(data, forKey: Keys.mainTempSource)
            }
        }
    }

    public var pollIntervalSeconds: Double {
        didSet { UserDefaults.standard.set(pollIntervalSeconds, forKey: Keys.pollInterval) }
    }

    public var menuBarDisplay: MenuBarDisplayMode {
        didSet { UserDefaults.standard.set(menuBarDisplay.rawValue, forKey: Keys.menuBarDisplay) }
    }

    public var activePreset: FanPreset {
        didSet { UserDefaults.standard.set(activePreset.rawValue, forKey: Keys.activePreset) }
    }

    public var fanModes: [Int: FanControlMode] {
        didSet {
            if let data = try? JSONEncoder().encode(fanModes) {
                UserDefaults.standard.set(data, forKey: Keys.fanModes)
            }
        }
    }

    public var simulateFansIfNone: Bool {
        didSet { UserDefaults.standard.set(simulateFansIfNone, forKey: Keys.simulateFans) }
    }

    public var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                // Ignore if not signed/bundled for SMAppService in debug runs
            }
        }
    }

    public init() {
        let defaults = UserDefaults.standard
        self.temperatureUnit = TemperatureUnit(rawValue: defaults.string(forKey: Keys.tempUnit) ?? "") ?? .celsius
        if let data = defaults.data(forKey: Keys.mainTempSource),
           let decoded = try? JSONDecoder().decode(MainTempSource.self, from: data) {
            self.mainTempSource = decoded
        } else {
            self.mainTempSource = .chip
        }
        let savedPoll = defaults.double(forKey: Keys.pollInterval)
        self.pollIntervalSeconds = savedPoll > 0 ? savedPoll : 2.0
        self.menuBarDisplay = MenuBarDisplayMode(rawValue: defaults.string(forKey: Keys.menuBarDisplay) ?? "") ?? .tempAndRPM
        self.activePreset = FanPreset(rawValue: defaults.string(forKey: Keys.activePreset) ?? "") ?? .proactiveCool
        if let data = defaults.data(forKey: Keys.fanModes),
           let decoded = try? JSONDecoder().decode([Int: FanControlMode].self, from: data) {
            self.fanModes = decoded
        } else {
            self.fanModes = [:]
        }
        if defaults.object(forKey: Keys.simulateFans) != nil {
            self.simulateFansIfNone = defaults.bool(forKey: Keys.simulateFans)
        } else {
            self.simulateFansIfNone = true
        }
    }
}
