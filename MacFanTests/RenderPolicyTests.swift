import XCTest
@testable import MacFan

final class RenderPolicyTests: XCTestCase {
    @MainActor
    func testShouldAnimateRequiresVisibleAndUnlocked() {
        let policy = RenderPolicy()
        XCTAssertFalse(policy.shouldAnimate)

        policy.setPopoverVisible(true)
        XCTAssertTrue(policy.shouldAnimate)

        policy.setScreenLocked(true)
        XCTAssertFalse(policy.shouldAnimate)

        policy.setScreenLocked(false)
        XCTAssertTrue(policy.shouldAnimate)

        policy.setPopoverVisible(false)
        XCTAssertFalse(policy.shouldAnimate)
    }
}
