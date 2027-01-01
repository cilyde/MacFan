import XCTest
@testable import MacFanCore

final class ThermalSnapshotTests: XCTestCase {
    func testDisplayHashStableAcrossTinyJitter() {
        let s1 = ThermalSnapshot(
            sensors: [ThermalSensor(id: "soc", name: "SoC", category: .soc, temperatureCelsius: 50.04)],
            fans: [FanInfo(index: 0, name: "Fan", actualRPM: 2001, minRPM: 1200, maxRPM: 5800, targetRPM: 2000, isManual: false)]
        )
        let s2 = ThermalSnapshot(
            sensors: [ThermalSensor(id: "soc", name: "SoC", category: .soc, temperatureCelsius: 50.08)],
            fans: [FanInfo(index: 0, name: "Fan", actualRPM: 2003, minRPM: 1200, maxRPM: 5800, targetRPM: 2000, isManual: false)]
        )
        XCTAssertTrue(s1.isVisuallyEquivalent(to: s2))
    }

    func testDisplayHashChangesOnSignificantDelta() {
        let s1 = ThermalSnapshot(
            sensors: [ThermalSensor(id: "soc", name: "SoC", category: .soc, temperatureCelsius: 50.0)],
            fans: [FanInfo(index: 0, name: "Fan", actualRPM: 2000, minRPM: 1200, maxRPM: 5800, targetRPM: 2000, isManual: false)]
        )
        let s2 = ThermalSnapshot(
            sensors: [ThermalSensor(id: "soc", name: "SoC", category: .soc, temperatureCelsius: 52.0)],
            fans: [FanInfo(index: 0, name: "Fan", actualRPM: 2250, minRPM: 1200, maxRPM: 5800, targetRPM: 2250, isManual: false)]
        )
        XCTAssertFalse(s1.isVisuallyEquivalent(to: s2))
    }

    func testMainTempSourceResolvesAllCategoriesAndFallback() {
        let snapshot = ThermalSnapshot(
            sensors: [
                ThermalSensor(id: "soc1", name: "SoC Die 1", category: .soc, temperatureCelsius: 58.0),
                ThermalSensor(id: "cpu1", name: "P-Core 1", category: .cpu, temperatureCelsius: 50.0),
                ThermalSensor(id: "cpu2", name: "E-Core 1", category: .cpu, temperatureCelsius: 46.0),
                ThermalSensor(id: "gpu1", name: "GPU 1", category: .gpu, temperatureCelsius: 52.0),
                ThermalSensor(id: "ssd1", name: "SSD NAND", category: .storage, temperatureCelsius: 41.0),
                ThermalSensor(id: "bat1", name: "Battery", category: .battery, temperatureCelsius: 33.0),
                ThermalSensor(id: "other1", name: "Palm Rest", category: .other, temperatureCelsius: 62.0)
            ],
            fans: []
        )

        XCTAssertEqual(MainTempSource.chip.resolveTemperature(in: snapshot), 58.0)
        XCTAssertEqual(MainTempSource.cpu.resolveTemperature(in: snapshot), 48.0)
        XCTAssertEqual(MainTempSource.gpu.resolveTemperature(in: snapshot), 52.0)
        XCTAssertEqual(MainTempSource.hottest.resolveTemperature(in: snapshot), 62.0)
        XCTAssertEqual(MainTempSource.storage.resolveTemperature(in: snapshot), 41.0)
        XCTAssertEqual(MainTempSource.battery.resolveTemperature(in: snapshot), 33.0)
        XCTAssertEqual(MainTempSource.sensor(id: "cpu1", fallbackName: "Core").resolveTemperature(in: snapshot), 50.0)
        XCTAssertNil(MainTempSource.sensor(id: "missing", fallbackName: "SSD NAND").resolveTemperature(in: snapshot))

        let noSocSnapshot = ThermalSnapshot(
            sensors: [
                ThermalSensor(id: "cpu1", name: "CPU Die", category: .cpu, temperatureCelsius: 60.0)
            ],
            fans: []
        )
        XCTAssertEqual(MainTempSource.chip.resolveTemperature(in: noSocSnapshot), 60.0)
        XCTAssertNil(MainTempSource.gpu.resolveTemperature(in: noSocSnapshot))

        let emptySnapshot = ThermalSnapshot(sensors: [], fans: [])
        XCTAssertNil(MainTempSource.chip.resolveTemperature(in: emptySnapshot))
        XCTAssertNil(MainTempSource.hottest.resolveTemperature(in: emptySnapshot))
    }

    func testFriendlySensorNamesRemoveJargon() {
        XCTAssertEqual(ThermalSensor.formatFriendlyName("SoC Die 1"), "Power Chip 1")
        XCTAssertEqual(ThermalSensor.formatFriendlyName("SoC Die 2 3"), "Power Chip B 3")
        XCTAssertEqual(ThermalSensor.formatFriendlyName("PMU Dev 4"), "Power Area 4")
        XCTAssertEqual(ThermalSensor.formatFriendlyName("SoC MTR 2"), "Chip 2")
        XCTAssertEqual(ThermalSensor.formatFriendlyName("E-Core 1"), "Efficiency Core 1")
        XCTAssertEqual(ThermalSensor.formatFriendlyName("P-Core 2"), "Performance Core 2")
        XCTAssertEqual(ThermalSensor.formatFriendlyName("GPU 3"), "Graphics 3")
        XCTAssertEqual(ThermalSensor.formatFriendlyName("SSD NAND"), "SSD")
        XCTAssertEqual(ThermalSensor.formatFriendlyName("Airport / Wi-Fi"), "Wi-Fi")

        let missingSource = MainTempSource.sensor(id: "gone", fallbackName: "SSD NAND")
        XCTAssertEqual(missingSource.displayName(in: ThermalSnapshot(sensors: [], fans: [])), "SSD")
    }

    func testGroupedAllChoicesDeduplicatesAndAvoidsSingleSummaryDuplicate() {
        let snapshot = ThermalSnapshot(
            sensors: [
                ThermalSensor(id: "cpu1", name: "P-Core 1", category: .cpu, temperatureCelsius: 49.0),
                ThermalSensor(id: "cpu2", name: "E-Core 1", category: .cpu, temperatureCelsius: 55.0),
                ThermalSensor(id: "cpu2", name: "E-Core 1", category: .cpu, temperatureCelsius: 55.0),
                ThermalSensor(id: "bat1", name: "Battery", category: .battery, temperatureCelsius: 32.0),
                ThermalSensor(id: "ssd1", name: "SSD NAND", category: .storage, temperatureCelsius: 39.0),
                ThermalSensor(id: "ssd2", name: "SSD NAND 2", category: .storage, temperatureCelsius: 42.0)
            ],
            fans: []
        )

        let topChoices = MainTempSource.availableTopChoices(in: snapshot)
        XCTAssertEqual(topChoices, [.chip, .cpu, .hottest])

        let groups = MainTempSource.groupedAllChoices(in: snapshot)
        XCTAssertEqual(groups.map(\.category), [.cpu, .storage, .battery])
        XCTAssertEqual(
            groups[0].choices,
            [
                .sensor(id: "cpu2", fallbackName: "Efficiency Core 1"),
                .sensor(id: "cpu1", fallbackName: "Performance Core 1")
            ]
        )
        XCTAssertEqual(
            groups[1].choices,
            [
                .storage,
                .sensor(id: "ssd2", fallbackName: "SSD 2"),
                .sensor(id: "ssd1", fallbackName: "SSD")
            ]
        )
        XCTAssertEqual(groups[2].choices, [.battery])
    }

    func testMainTempSourceCodableRoundTrip() throws {
        let samples: [MainTempSource] = [
            .chip,
            .cpu,
            .gpu,
            .hottest,
            .storage,
            .battery,
            .sensor(id: "hid:PMU tdie1", fallbackName: "Power Chip 1")
        ]
        for sample in samples {
            let encoded = try JSONEncoder().encode(sample)
            let decoded = try JSONDecoder().decode(MainTempSource.self, from: encoded)
            XCTAssertEqual(decoded, sample)
        }
    }
}
