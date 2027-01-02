import XCTest
import MacFanCore
@testable import MacFan

final class FanControlEngineTests: XCTestCase {
    @MainActor
    func testTimerAndPollRunSafelyAcrossMultipleFires() async {
        let pollKey = "macfan.pollInterval"
        let simKey = "macfan.simulateFans"
        let defaults = UserDefaults.standard
        let previousPoll = defaults.object(forKey: pollKey)
        let previousSim = defaults.object(forKey: simKey)
        defer {
            if let previousPoll {
                defaults.set(previousPoll, forKey: pollKey)
            } else {
                defaults.removeObject(forKey: pollKey)
            }
            if let previousSim {
                defaults.set(previousSim, forKey: simKey)
            } else {
                defaults.removeObject(forKey: simKey)
            }
        }

        let settings = AppSettings()
        settings.pollIntervalSeconds = 0.2
        settings.simulateFansIfNone = true
        let helper = HelperManager()
        let renderPolicy = RenderPolicy()
        renderPolicy.setPopoverVisible(true)

        let engine = FanControlEngine(settings: settings, helper: helper, renderPolicy: renderPolicy)
        let initialTimestamp = engine.snapshot.timestamp
        engine.start()

        try? await Task.sleep(for: .milliseconds(850))
        engine.stop()

        XCTAssertGreaterThan(engine.snapshot.timestamp, initialTimestamp)
        XCTAssertFalse(engine.snapshot.fans.isEmpty)
    }

    func testMergeSMCSensorsIncludesCPUWhenHIDSensorsAlreadyExist() {
        var sensors = [
            ThermalSensor(id: "hid:soc1", name: "SoC Die 1", category: .soc, temperatureCelsius: 35.0)
        ]
        let smcSensors = [
            ThermalSensor(id: "smc:Tp01", name: "Performance Core 1", category: .cpu, temperatureCelsius: 42.0),
            ThermalSensor(id: "smc:Te01", name: "Efficiency Core 1", category: .cpu, temperatureCelsius: 38.0),
            ThermalSensor(id: "smc:TH0x", name: "SSD", category: .storage, temperatureCelsius: 31.0)
        ]

        FanControlEngine.mergeSMCSensors(smcSensors, into: &sensors)

        let snapshot = ThermalSnapshot(sensors: sensors, fans: [])
        XCTAssertEqual(snapshot.socTemp, 35.0)
        XCTAssertEqual(snapshot.cpuAvgTemp, 40.0)
        XCTAssertEqual(MainTempSource.cpu.resolveTemperature(in: snapshot), 40.0)
        XCTAssertEqual(snapshot.storageTemp, 31.0)
    }

    func testMergeSMCSensorsIncludesRequestedSMCSensorIDInCoveredCategory() {
        var sensors = [
            ThermalSensor(id: "hid:nand", name: "SSD NAND", category: .storage, temperatureCelsius: 34.0)
        ]
        let smcSensors = [
            ThermalSensor(id: "smc:TH0x", name: "SSD", category: .storage, temperatureCelsius: 33.0)
        ]

        FanControlEngine.mergeSMCSensors(
            smcSensors,
            into: &sensors,
            requiredSensorIDs: ["smc:TH0x"]
        )

        XCTAssertTrue(sensors.contains { $0.id == "smc:TH0x" })
    }
}
