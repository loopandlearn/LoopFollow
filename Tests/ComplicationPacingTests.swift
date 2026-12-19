// LoopFollow
// ComplicationPacingTests.swift

import Foundation
@testable import LoopFollow
import Testing

struct ComplicationPacingTests {
    private let config = AlarmConfiguration.default // day 06:00 to 22:00
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: hour, minute: minute))!
    }

    private func state(_ mgdl: Double, alarm: WatchAlarm? = nil) -> WatchState {
        WatchState(
            builtAt: at(12),
            source: .phone,
            phoneBuiltAt: at(12),
            snapshot: GlucoseSnapshot(glucose: mgdl, delta: 0, trend: .flat, updatedAt: at(12), iob: nil, cob: nil, projected: nil, unit: .mgdl, isNotLooping: false),
            readings: [],
            predictions: [],
            cone: [],
            boluses: [],
            carbs: [],
            lowMgdl: 70,
            highMgdl: 180,
            colorBGText: true,
            infoRows: [],
            stats: nil,
            device: "",
            alarm: alarm,
            remote: nil
        )
    }

    private func push(_ new: WatchState, last: WatchState?, minutesSince: Double, now: Date, remaining: Int = 40) -> Bool {
        ComplicationPacing.shouldPush(
            new,
            last: last,
            lastPushAt: now.addingTimeInterval(-minutesSince * 60),
            remaining: remaining,
            config: config,
            now: now,
            calendar: calendar
        )
    }

    @Test func dayGapSpreadsWhatNightAndReserveLeave() {
        // 16 h of day, 8 h of night at 90 min (5.3 pushes), 7 kept back: 37.7 pushes for the day.
        let gap = ComplicationPacing.dayGap(config) / 60
        #expect(gap > 25 && gap < 26)
        // A whole day within the budget.
        let pushes = 16 * 60 / gap + 8 * 60.0 / 90
        #expect(pushes <= Double(ComplicationPacing.dailyBudget - ComplicationPacing.reserve) + 0.01)
    }

    @Test func dayPushesComeMoreOftenThanNightPushes() {
        let last = state(120)
        #expect(push(state(125), last: last, minutesSince: 30, now: at(14)))
        #expect(!push(state(125), last: last, minutesSince: 20, now: at(14)))
        #expect(!push(state(125), last: last, minutesSince: 30, now: at(2)))
        #expect(push(state(125), last: last, minutesSince: 91, now: at(2)))
    }

    @Test func rangeChangeAndNewAlarmGoOutSooner() {
        let last = state(120)
        #expect(push(state(65), last: last, minutesSince: 6, now: at(2)))
        #expect(push(state(190), last: last, minutesSince: 6, now: at(14)))
        #expect(!push(state(65), last: last, minutesSince: 3, now: at(2)))
        let alarm = WatchAlarm(id: UUID(), name: "Low")
        #expect(push(state(120, alarm: alarm), last: last, minutesSince: 6, now: at(2)))
        // The same alarm still sounding is not news.
        #expect(!push(state(120, alarm: alarm), last: state(120, alarm: alarm), minutesSince: 6, now: at(2)))
    }

    @Test func reserveIsKeptForUrgentPushes() {
        let last = state(120)
        #expect(!push(state(125), last: last, minutesSince: 120, now: at(14), remaining: ComplicationPacing.reserve))
        #expect(push(state(60), last: last, minutesSince: 6, now: at(14), remaining: 1))
        #expect(!push(state(60), last: last, minutesSince: 6, now: at(14), remaining: 0))
    }

    @Test func dayAcrossMidnight() {
        var late = config
        late.dayStart = TimeOfDay(hour: 9, minute: 0)
        late.nightStart = TimeOfDay(hour: 1, minute: 0)
        // 16 h of day here too.
        #expect(abs(ComplicationPacing.dayGap(late) - ComplicationPacing.dayGap(config)) < 1)
    }
}
