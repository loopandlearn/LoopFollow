// LoopFollow
// FastDropCondition.swift

import Foundation

struct FastDropCondition: AlarmCondition {
    static let type: AlarmType = .fastDrop
    init() {}

    func evaluate(alarm: Alarm, data: AlarmData, now _: Date) -> Bool {
        // ────────────────────────────────
        // 0. sanity checks
        // ────────────────────────────────
        guard
            let dropPerReading = alarm.delta, dropPerReading > 0,
            let dropsNeeded = alarm.monitoringWindow, dropsNeeded > 0,
            data.bgReadings.count >= dropsNeeded + 1
        else { return false }

        // ────────────────────────────────
        // 1. compute recent deltas
        //    (BG-limit check is now handled by passesBGLimits)
        //    Each drop and the threshold are compared at display precision, so a
        //    drop that displays as the picked rate counts (0.6 mmol/L is stored as
        //    10.81 mg/dL, but a 10 mg/dL drop displays as 0.6).
        // ────────────────────────────────
        let normalize = UnitSettingsStore.shared.normalizeToDisplayPrecision
        let dropLimit = normalize(dropPerReading)
        let recent = data.bgReadings.suffix(dropsNeeded + 1)
        let readings = Array(recent)

        for i in 1 ... dropsNeeded {
            let delta = normalize(Double(readings[i - 1].sgv - readings[i].sgv))
            if delta < dropLimit { return false }
        }
        return true
    }
}
