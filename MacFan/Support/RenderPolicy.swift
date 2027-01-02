import Foundation
import Observation

@MainActor
@Observable
public final class RenderPolicy {
    public var isPopoverVisible: Bool = false
    public var isSettingsVisible: Bool = false
    public var isScreenLocked: Bool = false

    public var shouldAnimate: Bool {
        isPopoverVisible && !isScreenLocked
    }

    public var needsFullSensorPoll: Bool {
        isPopoverVisible || isSettingsVisible
    }

    public init() {}

    public func setPopoverVisible(_ visible: Bool) {
        if isPopoverVisible != visible {
            isPopoverVisible = visible
        }
    }

    public func setSettingsVisible(_ visible: Bool) {
        if isSettingsVisible != visible {
            isSettingsVisible = visible
        }
    }

    public func setScreenLocked(_ locked: Bool) {
        if isScreenLocked != locked {
            isScreenLocked = locked
        }
    }
}
