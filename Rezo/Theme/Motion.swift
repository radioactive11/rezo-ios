import SwiftUI

extension Animation {
    // The design system's easing, cubic-bezier(.2, .8, .2, 1): quick to start, gentle to settle.
    static func rezo(_ duration: TimeInterval) -> Animation {
        .timingCurve(0.2, 0.8, 0.2, 1, duration: duration)
    }
}
