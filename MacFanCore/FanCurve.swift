import Foundation

public enum FanPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto = "Auto"
    case proactiveCool = "Proactive"
    case extraUmph = "Umph+"
    case maxBlast = "Max"
    case custom = "Custom"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .auto: return "Auto"
        case .proactiveCool: return "Cool"
        case .extraUmph: return "Breeze"
        case .maxBlast: return "Max"
        case .custom: return "Custom"
        }
    }

    public var subtitle: String {
        switch self {
        case .auto: return "Quiet and managed by your Mac"
        case .proactiveCool: return "Cools sooner as it warms up"
        case .extraUmph: return "Stronger airflow that ramps up fast"
        case .maxBlast: return "Full cooling power"
        case .custom: return "Tuned the way you like"
        }
    }
}

public struct FanCurveConfig: Equatable, Codable, Sendable {
    public var sensorID: String
    public var startTemp: Double
    public var maxTemp: Double
    public var minRPMFloor: Double
    public var maxRPMCap: Double
    public var hysteresis: Double

    public static let aggregateMaxSensorID = "__aggregate_primary__"
    public static let aggregateCPUAvgSensorID = "__aggregate_cpu_avg__"
    public static let aggregateGPUMaxSensorID = "__aggregate_gpu_max__"

    public init(
        sensorID: String = FanCurveConfig.aggregateMaxSensorID,
        startTemp: Double = 45.0,
        maxTemp: Double = 75.0,
        minRPMFloor: Double,
        maxRPMCap: Double,
        hysteresis: Double = 1.5
    ) {
        self.sensorID = sensorID
        self.startTemp = startTemp
        self.maxTemp = maxTemp
        self.minRPMFloor = minRPMFloor
        self.maxRPMCap = maxRPMCap
        self.hysteresis = hysteresis
    }

    /// Evaluates target RPM for a given temperature without hysteresis.
    public func targetRPM(forTemperature temp: Double, hardwareMin: Double, hardwareMax: Double) -> Double {
        let lowRPM = clamp(minRPMFloor, min: hardwareMin, max: hardwareMax)
        let highRPM = clamp(maxRPMCap, min: lowRPM, max: hardwareMax)

        if temp <= startTemp {
            return lowRPM
        }
        if temp >= maxTemp || maxTemp <= startTemp {
            return highRPM
        }

        let t = (temp - startTemp) / (maxTemp - startTemp)
        // Smoothstep-like gentle S-curve blended with linear for responsive early cooling
        let smooth = t * t * (3.0 - 2.0 * t)
        let blended = 0.65 * t + 0.35 * smooth
        return lowRPM + blended * (highRPM - lowRPM)
    }

    private func clamp(_ value: Double, min minVal: Double, max maxVal: Double) -> Double {
        Swift.min(maxVal, Swift.max(minVal, value))
    }
}

public enum FanControlMode: Equatable, Codable, Sendable {
    case auto
    case constant(rpm: Double)
    case sensorCurve(FanCurveConfig)

    public var label: String {
        switch self {
        case .auto: return "Auto"
        case .constant: return "Fixed"
        case .sensorCurve: return "Smart"
        }
    }
}

public struct FanCurveEvaluator: Sendable {
    private var lastEvaluatedTemp: Double?
    private var lastTargetRPM: Double?

    public init() {}

    public mutating func reset() {
        lastEvaluatedTemp = nil
        lastTargetRPM = nil
    }

    /// Evaluates target RPM with hysteresis so fans don't oscillate on ±0.5°C jitter.
    public mutating func evaluate(
        config: FanCurveConfig,
        currentTemp: Double,
        hardwareMin: Double,
        hardwareMax: Double
    ) -> Double {
        if let prevTemp = lastEvaluatedTemp, let prevRPM = lastTargetRPM {
            let delta = currentTemp - prevTemp
            // If temperature is dropping, require full hysteresis drop before stepping down
            if delta < 0 && abs(delta) < config.hysteresis {
                return prevRPM
            }
            // Tiny upward jitter (< 0.4°C) also ignored to keep RPM steady
            if delta >= 0 && delta < 0.4 {
                return prevRPM
            }
        }

        let rawTarget = config.targetRPM(
            forTemperature: currentTemp,
            hardwareMin: hardwareMin,
            hardwareMax: hardwareMax
        )

        // Rate-limit sharp drops while allowing fast ramp-ups
        let smoothed: Double
        if let prevRPM = lastTargetRPM, rawTarget < prevRPM {
            let maxStepDown = max(120.0, (hardwareMax - hardwareMin) * 0.08)
            smoothed = max(rawTarget, prevRPM - maxStepDown)
        } else {
            smoothed = rawTarget
        }

        lastEvaluatedTemp = currentTemp
        lastTargetRPM = smoothed
        return smoothed
    }
}

public enum FanPresetFactory {
    public static func mode(for preset: FanPreset, minRPM: Double, maxRPM: Double) -> FanControlMode {
        let span = max(0.0, maxRPM - minRPM)
        switch preset {
        case .auto:
            return .auto
        case .proactiveCool:
            // Starts ramping early at 45°C -> 75°C with a ~25% RPM baseline floor
            return .sensorCurve(
                FanCurveConfig(
                    sensorID: FanCurveConfig.aggregateMaxSensorID,
                    startTemp: 45.0,
                    maxTemp: 75.0,
                    minRPMFloor: minRPM + span * 0.25,
                    maxRPMCap: maxRPM,
                    hysteresis: 1.5
                )
            )
        case .extraUmph:
            // Higher baseline floor (~40% RPM) + early ramp (40°C -> 70°C)
            return .sensorCurve(
                FanCurveConfig(
                    sensorID: FanCurveConfig.aggregateMaxSensorID,
                    startTemp: 40.0,
                    maxTemp: 70.0,
                    minRPMFloor: minRPM + span * 0.40,
                    maxRPMCap: maxRPM,
                    hysteresis: 1.5
                )
            )
        case .maxBlast:
            return .constant(rpm: maxRPM)
        case .custom:
            return .sensorCurve(
                FanCurveConfig(
                    sensorID: FanCurveConfig.aggregateMaxSensorID,
                    startTemp: 48.0,
                    maxTemp: 80.0,
                    minRPMFloor: minRPM + span * 0.20,
                    maxRPMCap: maxRPM,
                    hysteresis: 1.5
                )
            )
        }
    }

    public static func resolveTemperature(for sensorID: String, in snapshot: ThermalSnapshot) -> Double {
        switch sensorID {
        case FanCurveConfig.aggregateMaxSensorID:
            return snapshot.primaryTemp
        case FanCurveConfig.aggregateCPUAvgSensorID:
            return snapshot.cpuAvgTemp ?? snapshot.primaryTemp
        case FanCurveConfig.aggregateGPUMaxSensorID:
            return snapshot.gpuTemp ?? snapshot.primaryTemp
        default:
            return snapshot.sensors.first(where: { $0.id == sensorID })?.temperatureCelsius ?? snapshot.primaryTemp
        }
    }
}
