import XCTest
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
}
