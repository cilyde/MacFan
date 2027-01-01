import XCTest
@testable import MacFanCore

final class FanCurveTests: XCTestCase {
    func testCurveRespectsMinRPMFloorBeforeStartTemp() {
        let config = FanCurveConfig(
            startTemp: 45.0,
            maxTemp: 75.0,
            minRPMFloor: 2400.0,
            maxRPMCap: 5800.0
        )
        let rpmAt35 = config.targetRPM(forTemperature: 35.0, hardwareMin: 1200.0, hardwareMax: 5800.0)
        let rpmAt45 = config.targetRPM(forTemperature: 45.0, hardwareMin: 1200.0, hardwareMax: 5800.0)
        XCTAssertEqual(rpmAt35, 2400.0, accuracy: 0.1)
        XCTAssertEqual(rpmAt45, 2400.0, accuracy: 0.1)
    }

    func testCurveClampsToHardwareBounds() {
        let config = FanCurveConfig(
            startTemp: 40.0,
            maxTemp: 70.0,
            minRPMFloor: 500.0, // Below hardware min
            maxRPMCap: 9000.0   // Above hardware max
        )
        let low = config.targetRPM(forTemperature: 30.0, hardwareMin: 1200.0, hardwareMax: 5800.0)
        let high = config.targetRPM(forTemperature: 85.0, hardwareMin: 1200.0, hardwareMax: 5800.0)
        XCTAssertEqual(low, 1200.0, accuracy: 0.1)
        XCTAssertEqual(high, 5800.0, accuracy: 0.1)
    }

    func testCurveRampsMonotonically() {
        let config = FanCurveConfig(
            startTemp: 45.0,
            maxTemp: 75.0,
            minRPMFloor: 2000.0,
            maxRPMCap: 5600.0
        )
        let t50 = config.targetRPM(forTemperature: 50.0, hardwareMin: 1200.0, hardwareMax: 5800.0)
        let t60 = config.targetRPM(forTemperature: 60.0, hardwareMin: 1200.0, hardwareMax: 5800.0)
        let t70 = config.targetRPM(forTemperature: 70.0, hardwareMin: 1200.0, hardwareMax: 5800.0)
        XCTAssertGreaterThan(t50, 2000.0)
        XCTAssertGreaterThan(t60, t50)
        XCTAssertGreaterThan(t70, t60)
        XCTAssertLessThan(t70, 5600.0)
    }

    func testHysteresisPreventsJitterDrop() {
        let config = FanCurveConfig(
            startTemp: 45.0,
            maxTemp: 75.0,
            minRPMFloor: 2000.0,
            maxRPMCap: 5600.0,
            hysteresis: 2.0
        )
        var evaluator = FanCurveEvaluator()
        let initial = evaluator.evaluate(config: config, currentTemp: 60.0, hardwareMin: 1200.0, hardwareMax: 5800.0)
        // Small 1.0°C drop (< 2.0°C hysteresis) should hold RPM steady
        let afterTinyDrop = evaluator.evaluate(config: config, currentTemp: 59.0, hardwareMin: 1200.0, hardwareMax: 5800.0)
        XCTAssertEqual(initial, afterTinyDrop, accuracy: 0.1)

        // Larger 3.0°C drop (>= 2.0°C hysteresis) should allow RPM to step down
        let afterRealDrop = evaluator.evaluate(config: config, currentTemp: 57.0, hardwareMin: 1200.0, hardwareMax: 5800.0)
        XCTAssertLessThan(afterRealDrop, initial)
    }

    func testPresetsProduceExpectedOrdering() {
        let proactive = FanPresetFactory.mode(for: .proactiveCool, minRPM: 1200, maxRPM: 6000)
        let umph = FanPresetFactory.mode(for: .extraUmph, minRPM: 1200, maxRPM: 6000)

        guard case .sensorCurve(let pCfg) = proactive,
              case .sensorCurve(let uCfg) = umph else {
            return XCTFail("Expected sensorCurve presets")
        }
        XCTAssertGreaterThan(uCfg.minRPMFloor, pCfg.minRPMFloor)
        XCTAssertLessThan(uCfg.startTemp, pCfg.startTemp)
    }
}
