import Foundation
import Observation

@MainActor
@Observable
public final class RenderPolicy {
    public var isPopoverVisible: Bool = false
    public var isScreenLocked: Bool = false

    public var shouldAnimate: Bool {
        isPopoverVisible && !isScreenLocked
    }

    public init() {}

    public func setPopoverVisible(_ visible: Bool) {
        if isPopoverVisible != visible {
            isPopoverVisible = visible
        }
    }

    public func setScreenLocked(_ locked: Bool) {
        if isScreenLocked != locked {
            isScreenLocked = locked
        }
    }
}
