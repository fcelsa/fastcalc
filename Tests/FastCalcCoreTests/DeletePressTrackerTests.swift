//
// Tests delete-press timing and double-press recognition.
//

import Foundation
import Testing
@testable import FastCalcCore

@Suite("DeletePressTracker")
struct DeletePressTrackerTests {
    // Two presses within the threshold are treated as a double press.
    @Test func doublePressWithinThreshold() {
        var tracker = DeletePressTracker(threshold: 0.7)
        let first = tracker.registerPress(at: Date(timeIntervalSince1970: 100))
        let second = tracker.registerPress(at: Date(timeIntervalSince1970: 100.4))

        #expect(first == false)
        #expect(second == true)
    }

    // Presses outside the threshold are not treated as a double press.
    @Test func pressOutsideThresholdIsNotDouble() {
        var tracker = DeletePressTracker(threshold: 0.7)
        _ = tracker.registerPress(at: Date(timeIntervalSince1970: 100))
        let second = tracker.registerPress(at: Date(timeIntervalSince1970: 101.0))

        #expect(second == false)
    }
}
