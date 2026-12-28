// LoopFollow
// WatchStateMergeTests.swift

import Foundation
@testable import LoopFollow
import Testing

struct WatchStateMergeTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func state(
        bg: Double,
        readingAt: TimeInterval,
        source: WatchDataSource = .phone,
        phoneMinutesAgo: Double = 2,
        iob: Double? = 1.5,
        recBolus: Double? = nil,
        alarm: WatchAlarm? = nil,
        low: Double = 70
    ) -> WatchState {
        let phoneAt = now.addingTimeInterval(-phoneMinutesAgo * 60)
        return WatchState(
            builtAt: phoneAt,
            source: source,
            phoneBuiltAt: phoneAt,
            snapshot: GlucoseSnapshot(
                glucose: bg, delta: 0, trend: .flat, updatedAt: Date(timeIntervalSince1970: readingAt),
                iob: iob, cob: nil, projected: nil, override: "Exercise", recBolus: recBolus, unit: .mgdl, isNotLooping: false
            ),
            readings: [WatchReading(t: readingAt, v: bg)],
            predictions: [],
            cone: [],
            boluses: [],
            carbs: [],
            lowMgdl: low,
            highMgdl: 180,
            colorBGText: true,
            infoRows: [],
            stats: nil,
            device: "Trio",
            alarm: alarm,
            snoozeAllUntil: nil,
            remote: nil
        )
    }

    private var t0: TimeInterval { now.timeIntervalSince1970 - 11 * 60 }
    private var t1: TimeInterval { now.timeIntervalSince1970 - 6 * 60 }

    @Test func fetchWithoutNewerReadingIsDiscarded() {
        let current = state(bg: 120, readingAt: t1)
        let fetched = state(bg: 120, readingAt: t1 + 0.4, source: .watch) // milliseconds the phone rounded away
        #expect(WatchStateMerge.adoptFetched(fetched, into: current, now: now) == nil)
    }

    @Test func recentPhoneStateKeepsItsDataAndTakesOnlyTheReading() {
        let alarm = WatchAlarm(id: UUID(), name: "High")
        let current = state(bg: 120, readingAt: t0, iob: 2, recBolus: nil, alarm: alarm, low: 80)
        let fetched = state(bg: 130, readingAt: t1, source: .watch, iob: nil, recBolus: 1.2, low: 70)
        let merged = WatchStateMerge.adoptFetched(fetched, into: current, now: now)
        #expect(merged?.snapshot?.glucose == 130)
        #expect(merged?.snapshot?.iob == 2)
        #expect(merged?.snapshot?.override == "Exercise")
        // The phone withheld the recommendation; the fetch doesn't bring it back.
        #expect(merged?.snapshot?.recBolus == nil)
        #expect(merged?.alarm == alarm)
        #expect(merged?.lowMgdl == 80)
        #expect(merged?.readings.map(\.t) == [t0, t1])
    }

    @Test func stalePhoneStateTakesTheFetchWithThePhoneOnlySettings() {
        let current = state(bg: 120, readingAt: t0, phoneMinutesAgo: 30, low: 80)
        let fetched = state(bg: 130, readingAt: t1, source: .watch, phoneMinutesAgo: 30, iob: 0.5, low: 70)
        let merged = WatchStateMerge.adoptFetched(fetched, into: current, now: now)
        #expect(merged?.snapshot?.glucose == 130)
        #expect(merged?.snapshot?.iob == 0.5)
        #expect(merged?.source == .watch)
        #expect(merged?.lowMgdl == 80)
    }

    @Test func phoneStateDoesNotTakeTheReadingBack() {
        let current = state(bg: 130, readingAt: t1, source: .watch)
        let incoming = state(bg: 120, readingAt: t0, iob: 3)
        let merged = WatchStateMerge.adoptPhone(incoming, current: current)
        #expect(merged.snapshot?.glucose == 130)
        #expect(merged.snapshot?.iob == 3)
        #expect(merged.source == .phone)
    }

    @Test func newerPhoneStateIsTakenAsIs() {
        let current = state(bg: 120, readingAt: t0, source: .watch)
        let incoming = state(bg: 130, readingAt: t1)
        #expect(WatchStateMerge.adoptPhone(incoming, current: current) == incoming)
    }
}
