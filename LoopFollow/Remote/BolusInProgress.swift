// LoopFollow
// BolusInProgress.swift

import Foundation

/// A bolus the pump is probably still delivering. Trio uploads a bolus to
/// Nightscout when it starts, with its programmed amount and no duration, and
/// does not upload the pump type. The end is estimated at 40 s per unit
/// (1.5 U/min), the rate the Omnipod, Medtrum and Minimed drivers use. Dana
/// delivers at a user-set rate of 12, 30 or 60 s per unit.
enum BolusInProgress {
    struct Estimate: Equatable {
        let start: Date
        let units: Double
        let estimatedEnd: Date

        func remaining(now: Date) -> TimeInterval {
            max(0, estimatedEnd.timeIntervalSince(now))
        }
    }

    static let secondsPerUnit: TimeInterval = 40

    /// Boluses dated further ahead than this are not treated as started.
    static let futureTolerance: TimeInterval = 60

    /// The latest pump bolus whose estimated end is still ahead of `now`.
    static func estimate(boluses: [(date: Date, units: Double)], now: Date) -> Estimate? {
        boluses
            .filter { $0.units > 0 && $0.date <= now.addingTimeInterval(futureTolerance) }
            .map { Estimate(start: $0.date, units: $0.units, estimatedEnd: $0.date.addingTimeInterval($0.units * secondsPerUnit)) }
            .filter { $0.estimatedEnd > now }
            .max { $0.start < $1.start }
    }

    /// Pump boluses and SMBs from Nightscout. External insulin is not
    /// delivered by the pump and is left out.
    static func current(now: Date = Date()) -> Estimate? {
        guard let vc = MainViewController.shared else { return nil }
        let boluses = (vc.bolusData + vc.smbData)
            .filter { !$0.isExternal }
            .map { (date: Date(timeIntervalSince1970: $0.date), units: $0.value) }
        return estimate(boluses: boluses, now: now)
    }

    /// "1:05" for 65 seconds.
    static func formatRemaining(_ interval: TimeInterval) -> String {
        let seconds = Int(interval.rounded(.up))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
