// LoopFollow
// BolusInProgressTests.swift

import Foundation
@testable import LoopFollow
import Testing

struct BolusInProgressTests {
    private let t0 = Date(timeIntervalSince1970: 1_790_000_000)

    private func at(_ seconds: Double) -> Date {
        t0.addingTimeInterval(seconds)
    }

    @Test func runningBolusEndsAt40SecondsPerUnit() {
        let estimate = BolusInProgress.estimate(boluses: [(at(0), 3)], now: at(30))
        #expect(estimate == BolusInProgress.Estimate(start: at(0), units: 3, estimatedEnd: at(120)))
        #expect(estimate?.remaining(now: at(30)) == 90)
    }

    @Test func finishedBolusIsNotReturned() {
        #expect(BolusInProgress.estimate(boluses: [(at(0), 3)], now: at(120)) == nil)
        #expect(BolusInProgress.estimate(boluses: [(at(0), 3)], now: at(500)) == nil)
    }

    @Test func smallSMBRunsBriefly() {
        #expect(BolusInProgress.estimate(boluses: [(at(0), 0.3)], now: at(10)) != nil)
        #expect(BolusInProgress.estimate(boluses: [(at(0), 0.3)], now: at(13)) == nil)
    }

    @Test func latestStartWins() {
        let estimate = BolusInProgress.estimate(boluses: [(at(0), 10), (at(60), 0.5)], now: at(70))
        #expect(estimate?.start == at(60))
    }

    @Test func bolusesDatedAheadOfNowAreLeftOut() {
        #expect(BolusInProgress.estimate(boluses: [(at(300), 2)], now: at(0)) == nil)
        #expect(BolusInProgress.estimate(boluses: [(at(30), 2)], now: at(0))?.start == at(30))
    }

    @Test func emptyAndZeroAreNil() {
        #expect(BolusInProgress.estimate(boluses: [], now: at(0)) == nil)
        #expect(BolusInProgress.estimate(boluses: [(at(0), 0)], now: at(0)) == nil)
    }

    @Test func remainingFormatsAsMinutesAndSeconds() {
        #expect(BolusInProgress.formatRemaining(65) == "1:05")
        #expect(BolusInProgress.formatRemaining(9.2) == "0:10")
        #expect(BolusInProgress.formatRemaining(0) == "0:00")
    }
}
