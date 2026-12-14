// LoopFollow
// ComplicationPacing.swift

import Foundation

/// Decides when the phone spends one of watchOS's complication pushes (about 50 a day).
/// Routine pushes come more often during the day than at night, using the day and
/// night times from the alarm settings. A few are kept back for what should reach
/// the watch face at once: a new alarm, or the BG moving into or out of the low
/// or high range.
enum ComplicationPacing {
    static let dailyBudget = 50
    /// Pushes kept back for urgent changes; routine pushes stop above this.
    static let reserve = 7
    static let nightGap: TimeInterval = 90 * 60
    static let shortestDayGap: TimeInterval = 15 * 60
    /// Urgent pushes are still this far apart, so a BG going back and forth across a limit uses few.
    static let shortestUrgentGap: TimeInterval = 5 * 60

    static func shouldPush(
        _ state: WatchState,
        last: WatchState?,
        lastPushAt: Date,
        remaining: Int,
        config: AlarmConfiguration,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        guard remaining > 0 else { return false }
        let elapsed = now.timeIntervalSince(lastPushAt)
        if isUrgent(state, last: last) {
            return elapsed >= shortestUrgentGap
        }
        guard remaining > reserve else { return false }
        let gap = config.isNight(at: now, calendar: calendar) ? nightGap : dayGap(config)
        return elapsed >= gap
    }

    /// Spreads what the night and the reserve leave over the day's hours.
    /// With the default day from 06:00 to 22:00, about every 26 minutes.
    static func dayGap(_ config: AlarmConfiguration) -> TimeInterval {
        let minutesPerDay = 24 * 60
        let dayMinutes = (config.nightStart.minutesSinceMidnight - config.dayStart.minutesSinceMidnight + minutesPerDay) % minutesPerDay
        let nightPushes = Double(minutesPerDay - dayMinutes) * 60 / nightGap
        let forDay = max(1, Double(dailyBudget - reserve) - nightPushes)
        return max(shortestDayGap, Double(dayMinutes) * 60 / forDay)
    }

    /// A new alarm on the phone, or the BG in another range (low, in range, high) than at the last push.
    static func isUrgent(_ state: WatchState, last: WatchState?) -> Bool {
        if let alarm = state.alarm, alarm.id != last?.alarm?.id {
            return true
        }
        guard let glucose = state.snapshot?.glucose else { return false }
        guard let last, let lastGlucose = last.snapshot?.glucose else { return true }
        return range(glucose, low: state.lowMgdl, high: state.highMgdl)
            != range(lastGlucose, low: last.lowMgdl, high: last.highMgdl)
    }

    private static func range(_ mgdl: Double, low: Double, high: Double) -> Int {
        if mgdl <= low { return -1 }
        if mgdl >= high { return 1 }
        return 0
    }
}
