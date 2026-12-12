// LoopFollow
// RetroBasalRateTests.swift

import Foundation
@testable import LoopFollow
import Testing

struct RetroBasalRateTests {
    private let t0 = Date(timeIntervalSince1970: 1_790_000_000)

    private func at(_ minutes: Double) -> TimeInterval {
        t0.addingTimeInterval(minutes * 60).timeIntervalSince1970
    }

    private func dot(_ rate: Double, _ minutes: Double) -> MainViewController.basalGraphStruct {
        .init(basalRate: rate, date: at(minutes))
    }

    /// Temps of 1.05 at 0, replaced by 0.20 at 5, replaced by 0.00 at 20, as processNSBasals builds them.
    private var replacedTemps: [MainViewController.basalGraphStruct] {
        [dot(1.05, 0), dot(1.05, 5), dot(0.20, 5), dot(0.20, 20), dot(0.00, 20), dot(0.00, 50)]
    }

    @Test("A replaced temp basal gives way to the new one at the switch")
    func replacedTemp() {
        let basal = replacedTemps
        #expect(MainViewController.basalRate(at: at(2), in: basal) == 1.05)
        #expect(MainViewController.basalRate(at: at(5), in: basal) == 0.20)
        #expect(MainViewController.basalRate(at: at(9), in: basal) == 0.20)
        #expect(MainViewController.basalRate(at: at(20), in: basal) == 0.00)
        #expect(MainViewController.basalRate(at: at(30), in: basal) == 0.00)
    }

    @Test("No rate before the first point")
    func beforeFirstPoint() {
        #expect(MainViewController.basalRate(at: at(-1), in: replacedTemps) == nil)
    }

    @Test("A temp basal ending into scheduled basal or cancelled at once gives way to what follows")
    func endsIntoScheduled() {
        let basal = [dot(1.05, 0), dot(1.05, 5), dot(0.75, 5), dot(0.75, 10), dot(0.40, 10), dot(0.40, 10), dot(0.75, 10), dot(0.75, 20)]
        #expect(MainViewController.basalRate(at: at(7), in: basal) == 0.75)
        #expect(MainViewController.basalRate(at: at(10), in: basal) == 0.75)
        #expect(MainViewController.basalRate(at: at(15), in: basal) == 0.75)
        #expect(MainViewController.basalRate(at: at(30), in: basal) == 0.75)
    }

    @Test("Points out of time order give the rate of the segment holding the time")
    func unsorted() {
        let basal = [dot(0.20, 5), dot(0.20, 20), dot(1.05, 0), dot(1.05, 4)]
        #expect(MainViewController.basalRate(at: at(2), in: basal) == 1.05)
        #expect(MainViewController.basalRate(at: at(9), in: basal) == 0.20)
        #expect(MainViewController.basalRate(at: at(9), in: []) == nil)
    }

    @Test("A suspension during a replaced temp drops to 0 and returns to the new rate")
    func suspensionInNewTemp() {
        let basal = PumpSuspension.applying([DateInterval(start: t0.addingTimeInterval(8 * 60), end: t0.addingTimeInterval(12 * 60))], to: replacedTemps)
        #expect(MainViewController.basalRate(at: at(6), in: basal) == 0.20)
        #expect(MainViewController.basalRate(at: at(8), in: basal) == 0)
        #expect(MainViewController.basalRate(at: at(10), in: basal) == 0)
        #expect(MainViewController.basalRate(at: at(12), in: basal) == 0.20)
        #expect(MainViewController.basalRate(at: at(15), in: basal) == 0.20)
        #expect(MainViewController.basalRate(at: at(25), in: basal) == 0.00)
    }
}
