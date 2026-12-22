// LoopFollow
// ComplicationPacing.swift

import Foundation

/// Decides when the phone spends one of watchOS's complication pushes (about 50 a day).
/// Routine pushes come more often during the day than at night, using the day and
/// night times from the alarm settings. A few are kept back for what should reach
/// the watch face at once: the BG moving into or out of the low or high range.
/// (The complication doesn't show alarms, so they don't trigger a push.)
enum ComplicationPacing {
    static let dailyBudget = 50
    /// Pushes kept back for urgent changes; routine pushes stop above this.
    static let reserve = 7
    static let nightGap: TimeInterval = 90 * 60
    static let shortestDayGap: TimeInterval = 15 * 60
    /// Urgent pushes are still this far apart, so a BG going back and forth across a limit uses few.
    static let shortestUrgentGap: TimeInterval = 5 * 60
    /// Once only the reserve is left, urgent pushes are this far apart, so it lasts.
    static let reserveUrgentGap: TimeInterval = 15 * 60
    /// Readings come every 5 minutes, a little later or earlier: a gap counts as passed this much early,
    /// so a 5 minute gap isn't missed by seconds and the day gap doesn't round up to the next reading.
    static let tolerance: TimeInterval = 30
    /// Leaving the low or high range takes this much past the limit, so a BG hovering on a limit
    /// doesn't spend a push on each crossing.
    static let hysteresisMgdl: Double = 5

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
        let elapsed = now.timeIntervalSince(lastPushAt) + tolerance
        if isUrgent(state, last: last) {
            return elapsed >= (remaining > reserve ? shortestUrgentGap : reserveUrgentGap)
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

    /// The BG in another range (low, in range, high) than at the last push. Ranges as in the rest of
    /// the app (`GlucoseBand`: a reading on a limit is in range), and leaving low or high takes
    /// `hysteresisMgdl` past the limit.
    static func isUrgent(_ state: WatchState, last: WatchState?) -> Bool {
        guard state.snapshot?.glucose != nil else { return false }
        guard let last, let lastBand = band(last) else { return true }
        return band(state, after: lastBand) != lastBand
    }

    static func band(_ state: WatchState, after previous: GlucoseBand? = nil) -> GlucoseBand? {
        guard let glucose = state.snapshot?.glucose else { return nil }
        let mmol = state.snapshot?.unit == .mmol
        func of(_ mgdl: Double) -> GlucoseBand {
            GlucoseBand.of(mgdl, low: state.lowMgdl, high: state.highMgdl, mmol: mmol)
        }
        let plain = of(glucose)
        switch previous {
        case .low where plain != .low && of(glucose - hysteresisMgdl) == .low:
            return .low
        case .high where plain != .high && of(glucose + hysteresisMgdl) == .high:
            return .high
        default:
            return plain
        }
    }
}
