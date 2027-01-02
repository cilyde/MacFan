import Foundation
import MacFanCore
import Observation

@MainActor
@Observable
public final class FanControlEngine {
    public private(set) var snapshot: ThermalSnapshot
    public private(set) var sensorHistory: [String: [Double]] = [:]
    public private(set) var hardwareFanCount: Int = 0
    public private(set) var isUsingSimulatedFans: Bool = false

    public var mainDisplayTemperature: Double? {
        settings.mainTempSource.resolveTemperature(in: snapshot)
    }

    public let settings: AppSettings
    public let helper: HelperManager
    public let renderPolicy: RenderPolicy

    private let hidReader = IOHIDThermalReader()
    private let smcReader = SMCClient()
    private let pollQueue = DispatchQueue(label: "com.mohamed.MacFan.poll", qos: .utility)
    private var pollTimer: DispatchSourceTimer?
    @ObservationIgnored private var historyBuffer: [String: [Double]] = [:]
    @ObservationIgnored private var evaluators: [Int: FanCurveEvaluator] = [:]
    @ObservationIgnored private var simulatedRPMs: [Int: Double] = [0: 1650, 1: 1650]
    @ObservationIgnored private var lastAppliedTargets: [Int: Double] = [:]
    @ObservationIgnored private var isPausedForSleep = false

    @ObservationIgnored public var onMenuBarNeedsUpdate: (() -> Void)?

    private static let maxHistorySamples = 60

    public init(settings: AppSettings, helper: HelperManager, renderPolicy: RenderPolicy) {
        self.settings = settings
        self.helper = helper
        self.renderPolicy = renderPolicy
        self.snapshot = ThermalSnapshot(sensors: [], fans: [])
    }

    public func start() {
        helper.checkConnection()
        rescheduleTimer()
        pollNow()
    }

    public func stop() {
        pollTimer?.cancel()
        pollTimer = nil
        helper.restoreAllAuto()
    }

    public func handleWillSleep() {
        isPausedForSleep = true
        helper.restoreAllAuto()
    }

    public func handleDidWake() {
        isPausedForSleep = false
        lastAppliedTargets.removeAll()
        hidReader.invalidateCache()
        pollNow()
    }

    public func syncHistoryForVisiblePopover() {
        sensorHistory = historyBuffer
    }

    public func rescheduleTimer() {
        pollTimer?.cancel()
        let interval: TimeInterval
        if renderPolicy.needsFullSensorPoll {
            interval = settings.pollIntervalSeconds
        } else if hasAnyManualFanMode() {
            interval = min(5.0, max(settings.pollIntervalSeconds, 2.0))
        } else {
            interval = max(settings.pollIntervalSeconds, 4.0)
        }

        let timer = Self.makePollTimer(queue: pollQueue, interval: interval) { [weak self] in
            Task { @MainActor in
                self?.pollNow()
            }
        }
        pollTimer = timer
    }

    private func hasAnyManualFanMode() -> Bool {
        if !settings.fanModes.isEmpty {
            return settings.fanModes.values.contains { $0 != .auto }
        }
        return settings.activePreset != .auto
    }

    nonisolated private static func makePollTimer(
        queue: DispatchQueue,
        interval: TimeInterval,
        onTick: @escaping @Sendable () -> Void
    ) -> DispatchSourceTimer {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        let leewayMs = Int(interval * 250.0) // 25% leeway for energy-efficient timer coalescing
        timer.schedule(
            deadline: .now() + interval,
            repeating: interval,
            leeway: .milliseconds(max(150, leewayMs))
        )
        timer.setEventHandler {
            onTick()
        }
        timer.resume()
        return timer
    }

    public func applyPreset(_ preset: FanPreset) {
        settings.activePreset = preset
        guard preset != .custom else { return }

        var updatedModes: [Int: FanControlMode] = [:]
        for fan in snapshot.fans {
            updatedModes[fan.index] = FanPresetFactory.mode(
                for: preset,
                minRPM: fan.minRPM,
                maxRPM: fan.maxRPM
            )
            evaluators[fan.index]?.reset()
        }
        settings.fanModes = updatedModes
        lastAppliedTargets.removeAll()
        applyControl(using: snapshot)
        rescheduleTimer()
    }

    public func setMode(_ mode: FanControlMode, forFan index: Int) {
        settings.activePreset = .custom
        settings.fanModes[index] = mode
        evaluators[index]?.reset()
        lastAppliedTargets.removeValue(forKey: index)
        applyControl(using: snapshot)
        rescheduleTimer()
    }

    public func mode(forFan index: Int, minRPM: Double, maxRPM: Double) -> FanControlMode {
        if let existing = settings.fanModes[index] {
            return existing
        }
        return FanPresetFactory.mode(for: settings.activePreset, minRPM: minRPM, maxRPM: maxRPM)
    }

    private enum SensorPollScope: Sendable {
        case full
        case none
        case filtered(categories: Set<SensorCategory>, sensorIDs: Set<String>)
    }

    private func currentPollScope() -> SensorPollScope {
        if renderPolicy.needsFullSensorPoll || snapshot.sensors.isEmpty {
            return .full
        }

        var categories = Set<SensorCategory>()
        var sensorIDs = Set<String>()
        var needsAll = false

        // 1. Menu bar temperature source (skip if menu bar hides temp)
        if settings.menuBarDisplay == .tempAndRPM || settings.menuBarDisplay == .tempOnly {
            switch settings.mainTempSource {
            case .chip: categories.insert(.soc)
            case .cpu: categories.insert(.cpu)
            case .gpu: categories.insert(.gpu)
            case .storage: categories.insert(.storage)
            case .battery: categories.insert(.battery)
            case .hottest: needsAll = true
            case .sensor(let id, _): sensorIDs.insert(id)
            }
        }

        // 2. Active fan curve sources
        let activeModes: [FanControlMode]
        if !settings.fanModes.isEmpty {
            activeModes = Array(settings.fanModes.values)
        } else {
            activeModes = [FanPresetFactory.mode(for: settings.activePreset, minRPM: 1200, maxRPM: 5800)]
        }

        for mode in activeModes {
            if case .sensorCurve(let config) = mode {
                switch config.sensorID {
                case FanCurveConfig.aggregateMaxSensorID: categories.insert(.soc)
                case FanCurveConfig.aggregateCPUAvgSensorID: categories.insert(.cpu)
                case FanCurveConfig.aggregateGPUMaxSensorID: categories.insert(.gpu)
                default: sensorIDs.insert(config.sensorID)
                }
            }
        }

        if needsAll {
            return .full
        }
        if categories.isEmpty && sensorIDs.isEmpty {
            return .none
        }
        return .filtered(categories: categories, sensorIDs: sensorIDs)
    }

    public func pollNow() {
        guard !isPausedForSleep else { return }

        let hidReader = self.hidReader
        let smcReader = self.smcReader
        let simulateIfNone = settings.simulateFansIfNone
        let simRPMs = self.simulatedRPMs
        let scope = currentPollScope()

        Self.performPoll(
            on: pollQueue,
            hidReader: hidReader,
            smcReader: smcReader,
            simulateIfNone: simulateIfNone,
            simRPMs: simRPMs,
            scope: scope
        ) { [weak self] nextSnapshot, fanCount, usingSim in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.hardwareFanCount = fanCount
                self.isUsingSimulatedFans = usingSim
                self.recordHistory(from: nextSnapshot)
                self.applyControl(using: nextSnapshot)

                let previousDisplayTemp = self.settings.mainTempSource.resolveTemperature(in: self.snapshot)
                let nextDisplayTemp = self.settings.mainTempSource.resolveTemperature(in: nextSnapshot)
                let displayTempChanged: Bool = switch (previousDisplayTemp, nextDisplayTemp) {
                case (nil, nil):
                    false
                case (let prev?, let next?):
                    Int((prev * 2.0).rounded()) != Int((next * 2.0).rounded())
                default:
                    true
                }

                let snapshotChanged = !nextSnapshot.isVisuallyEquivalent(to: self.snapshot)
                    || displayTempChanged
                    || self.snapshot.sensors.isEmpty
                if snapshotChanged {
                    self.snapshot = nextSnapshot
                    if self.renderPolicy.isPopoverVisible {
                        self.sensorHistory = self.historyBuffer
                    }
                    self.onMenuBarNeedsUpdate?()
                } else if self.renderPolicy.isPopoverVisible {
                    self.sensorHistory = self.historyBuffer
                }
            }
        }
    }

    nonisolated private static func performPoll(
        on queue: DispatchQueue,
        hidReader: IOHIDThermalReader,
        smcReader: SMCClient,
        simulateIfNone: Bool,
        simRPMs: [Int: Double],
        scope: SensorPollScope,
        completion: @escaping @Sendable (ThermalSnapshot, Int, Bool) -> Void
    ) {
        queue.async {
            var sensors: [ThermalSensor] = []
            switch scope {
            case .none:
                break
            case .full:
                let smcSensors = smcReader.readSMCTemperatures()
                sensors = hidReader.readTemperatures()
                mergeSMCSensors(smcSensors, into: &sensors)
            case .filtered(let categories, let sensorIDs):
                let catArg = categories.isEmpty ? nil : categories
                let idArg = sensorIDs.isEmpty ? nil : sensorIDs
                sensors = hidReader.readTemperatures(categories: catArg, sensorIDs: idArg)
                let existingCategories = Set(sensors.map(\.category))
                let existingIDs = Set(sensors.map(\.id))
                let needsSMCCategory = categories.contains(.cpu)
                    || categories.contains(.gpu)
                    || categories.contains(.other)
                    || !categories.isSubset(of: existingCategories)
                let needsSMCID = !sensorIDs.isSubset(of: existingIDs)
                if sensors.isEmpty || needsSMCCategory || needsSMCID {
                    let smcSensors = smcReader.readSMCTemperatures(categories: catArg, sensorIDs: idArg)
                    mergeSMCSensors(smcSensors, into: &sensors, requiredSensorIDs: sensorIDs)
                }
            }
            let realFans = smcReader.readFans()
            let fanCount = realFans.count
            let usingSim = realFans.isEmpty && simulateIfNone

            let fans: [FanInfo]
            if !realFans.isEmpty {
                fans = realFans
            } else if usingSim {
                fans = [
                    FanInfo(
                        index: 0,
                        name: "Left Fan (Sim)",
                        actualRPM: simRPMs[0] ?? 1650,
                        minRPM: 1200,
                        maxRPM: 5800,
                        targetRPM: simRPMs[0] ?? 1650,
                        isManual: false,
                        isSimulated: true
                    ),
                    FanInfo(
                        index: 1,
                        name: "Right Fan (Sim)",
                        actualRPM: simRPMs[1] ?? 1650,
                        minRPM: 1200,
                        maxRPM: 5800,
                        targetRPM: simRPMs[1] ?? 1650,
                        isManual: false,
                        isSimulated: true
                    )
                ]
            } else {
                fans = []
            }

            let nextSnapshot = ThermalSnapshot(sensors: sensors, fans: fans)
            completion(nextSnapshot, fanCount, usingSim)
        }
    }

    nonisolated static func mergeSMCSensors(
        _ smcSensors: [ThermalSensor],
        into sensors: inout [ThermalSensor],
        requiredSensorIDs: Set<String> = []
    ) {
        guard !smcSensors.isEmpty else { return }
        if sensors.isEmpty {
            sensors = smcSensors
            return
        }
        var existingCategories = Set(sensors.map(\.category))
        existingCategories.remove(.cpu)
        existingCategories.remove(.gpu)
        existingCategories.remove(.other)
        var seenIDs = Set(sensors.map(\.id))
        for sensor in smcSensors where !seenIDs.contains(sensor.id) {
            if requiredSensorIDs.contains(sensor.id)
                || sensor.category == .cpu
                || sensor.category == .gpu
                || sensor.category == .other
                || !existingCategories.contains(sensor.category) {
                sensors.append(sensor)
                seenIDs.insert(sensor.id)
            }
        }
        sensors.sort { $0.temperatureCelsius > $1.temperatureCelsius }
    }

    private func recordHistory(from snap: ThermalSnapshot) {
        for sensor in snap.sensors {
            var arr = historyBuffer[sensor.id] ?? []
            arr.append(sensor.temperatureCelsius)
            if arr.count > Self.maxHistorySamples {
                arr.removeFirst(arr.count - Self.maxHistorySamples)
            }
            historyBuffer[sensor.id] = arr
        }
    }

    private func applyControl(using snap: ThermalSnapshot) {
        var anyManual = false

        for fan in snap.fans {
            let fanMode = mode(forFan: fan.index, minRPM: fan.minRPM, maxRPM: fan.maxRPM)
            switch fanMode {
            case .auto:
                if lastAppliedTargets[fan.index] != nil || fan.isManual {
                    if !fan.isSimulated {
                        helper.setFanAuto(index: fan.index)
                    } else {
                        simulatedRPMs[fan.index] = fan.minRPM + 300
                    }
                    lastAppliedTargets.removeValue(forKey: fan.index)
                }

            case .constant(let rpm):
                anyManual = true
                let clamped = min(fan.maxRPM, max(fan.minRPM, rpm))
                sendTargetIfNeeded(fan: fan, targetRPM: clamped)

            case .sensorCurve(let config):
                anyManual = true
                let temp = FanPresetFactory.resolveTemperature(for: config.sensorID, in: snap)
                var evaluator = evaluators[fan.index] ?? FanCurveEvaluator()
                let target = evaluator.evaluate(
                    config: config,
                    currentTemp: temp,
                    hardwareMin: fan.minRPM,
                    hardwareMax: fan.maxRPM
                )
                evaluators[fan.index] = evaluator
                sendTargetIfNeeded(fan: fan, targetRPM: target)
            }
        }

        if anyManual && helper.status == .connected {
            helper.sendHeartbeat()
        }
    }

    private func sendTargetIfNeeded(fan: FanInfo, targetRPM: Double) {
        if fan.isSimulated {
            let current = simulatedRPMs[fan.index] ?? fan.minRPM
            simulatedRPMs[fan.index] = current + (targetRPM - current) * 0.45
            return
        }

        let prev = lastAppliedTargets[fan.index] ?? -1
        if abs(prev - targetRPM) >= 25.0 || !fan.isManual {
            lastAppliedTargets[fan.index] = targetRPM
            helper.setFanManual(index: fan.index, targetRPM: targetRPM)
        }
    }
}
