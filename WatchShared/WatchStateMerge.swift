// LoopFollow
// WatchStateMerge.swift

import Foundation

/// How a state the watch or its complication fetched from Nightscout or Dexcom, and a state
/// from the phone, combine with what is stored. A pure function of the states, so it can be tested.
enum WatchStateMerge {
    /// The phone's last state counts as recent this long (as the watch app's `phoneStaleAfter`).
    static let phoneRecentFor: TimeInterval = 10 * 60

    /// The latest reading's time in whole seconds, as the phone keeps Nightscout's dates,
    /// so the same reading from the phone and from the watch's own fetch compares equal.
    static func readingTime(_ state: WatchState?) -> TimeInterval? {
        state?.snapshot.map { $0.updatedAt.timeIntervalSince1970.rounded() }
    }

    static func hasNewerReading(_ candidate: WatchState?, than current: WatchState?) -> Bool {
        guard let new = readingTime(candidate) else { return false }
        guard let old = readingTime(current) else { return true }
        return new > old
    }

    static func isPhoneRecent(_ state: WatchState?, now: Date) -> Bool {
        guard let state else { return false }
        return now.timeIntervalSince(state.phoneBuiltAt) < phoneRecentFor
    }

    /// A state fetched by the watch or the complication, against the state stored now, read
    /// again after the fetch (the phone may have sent one meanwhile). Nil when the fetch has no
    /// newer reading: the stored state stays.
    ///
    /// While the phone's state is recent, it stays and only takes the new reading: its alarm,
    /// override, IOB and COB, and its recommended bolus, which the phone may have withheld for a
    /// bolus the fetch can't see. Otherwise the fetch counts, with what only the phone knows
    /// (limits, snooze, presets, info rows) from the stored state.
    static func adoptFetched(_ fetched: WatchState, into current: WatchState?, now: Date) -> WatchState? {
        guard hasNewerReading(fetched, than: current) else { return nil }
        guard let current else { return fetched }
        if isPhoneRecent(current, now: now) {
            return withReading(from: fetched, in: current)
        }
        var result = fetched
        result.phoneBuiltAt = current.phoneBuiltAt
        result.lowMgdl = current.lowMgdl
        result.highMgdl = current.highMgdl
        result.colorBGText = current.colorBGText
        result.infoRows = current.infoRows
        result.stats = current.stats
        result.device = current.device
        result.snoozeAllUntil = current.snoozeAllUntil
        if var remote = current.remote {
            remote.recommendedBolus = fetched.remote?.recommendedBolus
            remote.recommendedBolusAt = fetched.remote?.recommendedBolusAt
            result.remote = remote
        } else {
            result.remote = nil
        }
        return result
    }

    /// A state from the phone. When the watch already shows a newer reading (fetched by itself
    /// or the complication), the phone's state keeps that reading instead of going back.
    static func adoptPhone(_ incoming: WatchState, current: WatchState?) -> WatchState {
        guard let current, hasNewerReading(current, than: incoming) else { return incoming }
        return withReading(from: current, in: incoming)
    }

    /// `base` with the latest reading of `source` (glucose, delta, trend and time) and its readings.
    static func withReading(from source: WatchState, in base: WatchState) -> WatchState {
        guard let reading = source.snapshot else { return base }
        var result = base
        result.snapshot = base.snapshot.map { $0.replacingReading(with: reading) } ?? reading
        var byTime: [TimeInterval: WatchReading] = [:]
        for item in source.readings {
            byTime[item.t.rounded()] = item
        }
        for item in base.readings {
            byTime[item.t.rounded()] = item
        }
        let newest = reading.updatedAt.timeIntervalSince1970
        let oldest = (base.readings.first?.t ?? source.readings.first?.t) ?? newest
        result.readings = byTime.values.filter { $0.t >= oldest }.sorted { $0.t < $1.t }
        return result
    }
}

extension GlucoseSnapshot {
    /// This snapshot with another reading's glucose, delta, trend and time; everything else stays.
    func replacingReading(with reading: GlucoseSnapshot) -> GlucoseSnapshot {
        GlucoseSnapshot(
            glucose: reading.glucose,
            delta: reading.delta,
            trend: reading.trend,
            updatedAt: reading.updatedAt,
            iob: iob,
            cob: cob,
            projected: projected,
            override: override,
            overrideEndAt: overrideEndAt,
            tempTargetMgdl: tempTargetMgdl,
            tempTargetEndAt: tempTargetEndAt,
            recBolus: recBolus,
            battery: battery,
            pumpBattery: pumpBattery,
            basalRate: basalRate,
            pumpReservoirU: pumpReservoirU,
            autosens: autosens,
            tdd: tdd,
            targetLowMgdl: targetLowMgdl,
            targetHighMgdl: targetHighMgdl,
            isfMgdlPerU: isfMgdlPerU,
            carbRatio: carbRatio,
            carbsToday: carbsToday,
            profileName: profileName,
            sageInsertTime: sageInsertTime,
            cageInsertTime: cageInsertTime,
            iageInsertTime: iageInsertTime,
            minBgMgdl: minBgMgdl,
            maxBgMgdl: maxBgMgdl,
            unit: unit,
            isNotLooping: isNotLooping,
            cgmSensorState: cgmSensorState,
            showRenewalOverlay: showRenewalOverlay
        )
    }
}
