// LoopFollow
// BGDisplayPrecisionTests.swift

import Foundation
@testable import LoopFollow
import Testing

/// In mmol/L, two mg/dL readings that display the same value must get the same
/// alarm result, and a threshold picked as X.X mmol/L must fire for a reading
/// that displays as X.X, regardless of which conversion factor stored it.
///
/// Each test passes its unit in `AlarmData`, so none of them touch
/// `Storage.shared.units` and they can run alongside other suites.
struct BGDisplayPrecisionTests {
    private func highAlarm(aboveBG: Double, persistentMinutes: Int? = nil) -> Alarm {
        var alarm = Alarm(type: .high)
        alarm.aboveBG = aboveBG
        alarm.persistentMinutes = persistentMinutes
        return alarm
    }

    /// Runs the alarm the way `AlarmManager` does, through `shouldFire`, so the
    /// High latest-reading check in `passesBGLimits` is part of the result.
    private func fires(_ alarm: Alarm, readings: [Int], mmol: Bool) -> Bool {
        let data = AlarmData.withReadings(readings, mmol: mmol)
        let now = Date()
        if alarm.type == .high {
            return HighBGCondition().shouldFire(alarm: alarm, data: data, now: now, config: .default)
        }
        return LowBGCondition().shouldFire(alarm: alarm, data: data, now: now, config: .default)
    }

    private func fires(_ alarm: Alarm, sgv: Int, mmol: Bool) -> Bool {
        fires(alarm, readings: [sgv], mmol: mmol)
    }

    @Test("high 10.0 mmol/L fires for both mg/dL readings that display 10.0")
    func highBoundaryDisplaysAsLimit() {
        // 10.0 mmol/L stored with the shared factor and with the old x18 picker factor.
        for stored in [10.0 * GlucoseConversion.mmolToMgDl, 10.0 * 18] {
            let alarm = highAlarm(aboveBG: stored)
            #expect(!fires(alarm, sgv: 179, mmol: true))
            #expect(fires(alarm, sgv: 180, mmol: true))
            #expect(fires(alarm, sgv: 181, mmol: true))
            #expect(fires(alarm, sgv: 182, mmol: true))
        }
    }

    @Test("high 7.8 mmol/L fires at 140, which displays 7.8, even when stored as 140.4")
    func highLegacyPickerValue() {
        let alarm = highAlarm(aboveBG: 7.8 * 18)
        #expect(!fires(alarm, sgv: 139, mmol: true))
        #expect(fires(alarm, sgv: 140, mmol: true))
        #expect(fires(alarm, sgv: 141, mmol: true))
    }

    @Test("persistent high 10.0 mmol/L needs every reading in the window to display 10.0 or more")
    func highPersistentWindow() {
        for stored in [10.0 * GlucoseConversion.mmolToMgDl, 10.0 * 18] {
            // 15 minutes is the last 3 readings.
            let alarm = highAlarm(aboveBG: stored, persistentMinutes: 15)
            #expect(fires(alarm, readings: [180, 181, 182], mmol: true))
            #expect(!fires(alarm, readings: [179, 181, 182], mmol: true)) // 179 displays 9.9
            #expect(!fires(alarm, readings: [185, 185, 179], mmol: true)) // latest below the limit
            #expect(!fires(alarm, readings: [181, 182], mmol: true)) // not enough readings yet
        }
    }

    @Test("low 3.9 mmol/L fires for both mg/dL readings that display 3.9")
    func lowBoundaryDisplaysAsLimit() {
        for stored in [3.9 * GlucoseConversion.mmolToMgDl, 3.9 * 18] {
            let alarm = Alarm.low(belowBG: stored)
            #expect(fires(alarm, sgv: 69, mmol: true))
            #expect(fires(alarm, sgv: 70, mmol: true))
            #expect(fires(alarm, sgv: 71, mmol: true))
            #expect(!fires(alarm, sgv: 72, mmol: true))
        }
    }

    @Test("mg/dL compares whole numbers")
    func mgdlUnchanged() {
        #expect(fires(highAlarm(aboveBG: 180), sgv: 180, mmol: false))
        #expect(!fires(highAlarm(aboveBG: 180), sgv: 179, mmol: false))
        #expect(fires(Alarm.low(belowBG: 70), sgv: 70, mmol: false))
        #expect(!fires(Alarm.low(belowBG: 70), sgv: 71, mmol: false))
    }

    @Test("mg/dL: a threshold picked in mmol/L fires at the whole number it displays")
    func mgdlFractionalThreshold() {
        // 3.9 mmol/L is stored as 70.2 or 70.26 and displays as 70 mg/dL.
        for stored in [3.9 * 18, 3.9 * GlucoseConversion.mmolToMgDl] {
            #expect(fires(Alarm.low(belowBG: stored), sgv: 70, mmol: false))
            #expect(!fires(Alarm.low(belowBG: stored), sgv: 71, mmol: false))
        }
        // 10.0 mmol/L is stored as 180.16 and displays as 180 mg/dL.
        let high = 10.0 * GlucoseConversion.mmolToMgDl
        #expect(fires(highAlarm(aboveBG: high), sgv: 180, mmol: false))
        #expect(!fires(highAlarm(aboveBG: high), sgv: 179, mmol: false))
    }

    private func rateAlarm(_ type: AlarmType, delta: Double) -> Alarm {
        var alarm = Alarm(type: type)
        alarm.delta = delta
        alarm.monitoringWindow = 1
        return alarm
    }

    private func rateFires(_ alarm: Alarm, from: Int, to: Int, mmol: Bool) -> Bool {
        let data = AlarmData.withReadings([from, to], mmol: mmol)
        let now = Date()
        if alarm.type == .fastDrop {
            return FastDropCondition().shouldFire(alarm: alarm, data: data, now: now, config: .default)
        }
        return FastRiseCondition().shouldFire(alarm: alarm, data: data, now: now, config: .default)
    }

    @Test("fast drop and rise of 0.6 mmol/L fire for a change that displays 0.6")
    func rateDisplaysAsLimit() {
        // 0.6 mmol/L is stored as 10.81 (or 10.8); a 10 mg/dL change displays 0.6.
        for stored in [0.6 * GlucoseConversion.mmolToMgDl, 0.6 * 18] {
            let drop = rateAlarm(.fastDrop, delta: stored)
            #expect(!rateFires(drop, from: 120, to: 111, mmol: true)) // 9 -> 0.5
            #expect(rateFires(drop, from: 120, to: 110, mmol: true)) // 10 -> 0.6
            #expect(rateFires(drop, from: 120, to: 109, mmol: true)) // 11 -> 0.6

            let rise = rateAlarm(.fastRise, delta: stored)
            #expect(!rateFires(rise, from: 120, to: 129, mmol: true))
            #expect(rateFires(rise, from: 120, to: 130, mmol: true))
            #expect(rateFires(rise, from: 120, to: 131, mmol: true))
        }
    }

    @Test("mg/dL: a rate picked in mmol/L fires at the whole number it displays")
    func mgdlFractionalRate() {
        // 0.6 mmol/L is stored as 10.81 and displays as 11 mg/dL.
        let stored = 0.6 * GlucoseConversion.mmolToMgDl
        #expect(!rateFires(rateAlarm(.fastDrop, delta: stored), from: 120, to: 110, mmol: false))
        #expect(rateFires(rateAlarm(.fastDrop, delta: stored), from: 120, to: 109, mmol: false))
        #expect(!rateFires(rateAlarm(.fastRise, delta: stored), from: 120, to: 130, mmol: false))
        #expect(rateFires(rateAlarm(.fastRise, delta: stored), from: 120, to: 131, mmol: false))
    }

    @Test("every mmol/L picker value round-trips to the value that was picked")
    func pickerValuesRoundTrip() {
        for tenths in 20 ... 400 {
            let picked = Double(tenths) / 10
            let stored = picked * GlucoseConversion.mmolToMgDl
            let normalized = GlucoseConversion.toDisplayPrecision(stored, mmol: true)
            #expect(Int((normalized * 10).rounded()) == tenths)
        }
    }
}
