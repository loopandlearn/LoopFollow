// LoopFollow
// WatchProtocolTests.swift

import Foundation
@testable import LoopFollow
import Testing

struct WatchProtocolTests {
    private let t0 = Date(timeIntervalSince1970: 1_790_000_000)

    private func state(alarm: WatchAlarm? = nil) -> WatchState {
        WatchState(
            builtAt: t0,
            source: .phone,
            phoneBuiltAt: t0,
            snapshot: GlucoseSnapshot(glucose: 142, delta: -3, trend: .downSlight, updatedAt: t0, iob: 1.2, cob: 15, projected: 120, unit: .mmol, isNotLooping: false),
            readings: [WatchReading(t: t0.timeIntervalSince1970 - 300, v: 145), WatchReading(t: t0.timeIntervalSince1970, v: 142)],
            predictions: [WatchPredictionLine(kind: .iob, points: [WatchReading(t: t0.timeIntervalSince1970 + 300, v: 138)])],
            cone: [WatchConePoint(t: t0.timeIntervalSince1970 + 300, low: 120, high: 150)],
            boluses: [WatchReading(t: t0.timeIntervalSince1970 - 600, v: 2.5)],
            carbs: [WatchReading(t: t0.timeIntervalSince1970 - 600, v: 30)],
            overrides: [
                WatchOverride(start: t0.timeIntervalSince1970 - 7200, end: t0.timeIntervalSince1970 - 3600, name: "Sleep", percent: nil),
                WatchOverride(start: t0.timeIntervalSince1970 - 1800, end: t0.timeIntervalSince1970 + 1800, name: "Exercise", percent: 80),
            ],
            lowMgdl: 70,
            highMgdl: 180,
            colorBGText: true,
            infoRows: [WatchInfoRow(name: "IOB", value: "1,2", level: nil), WatchInfoRow(name: "SAGE", value: "9d 2h", level: .warning)],
            stats: WatchStats(lowPercent: "2%", inRangePercent: "80%", highPercent: "18%", avgBG: "8,1", estA1CTitle: "GMI:", estA1C: "6,6", stdDevTitle: "Std Dev:", stdDev: "2,3", pieLow: 2, pieRange: 80, pieHigh: 18),
            device: "Trio",
            alarm: alarm,
            remote: WatchRemoteConfig(
                kind: .trio,
                maxBolus: 5,
                bolusIncrement: 0.05,
                maxCarbs: 80,
                maxFat: 30,
                maxProtein: 30,
                mealWithBolus: true,
                mealWithFatProtein: false,
                recommendedBolus: 0.4,
                recommendedBolusAt: t0,
                overridePresets: [WatchPreset(id: "Exercise", name: "Exercise", detail: "80 %, 1 h")],
                tempTargetPresets: [],
                quickPickBoluses: [1, 2.5],
                quickPickMeals: [WatchMealPick(carbs: 45, fat: 0, protein: 0, bolus: 0)]
            )
        )
    }

    @Test("State survives the round trip through the application context")
    func stateRoundTrip() throws {
        let original = state(alarm: WatchAlarm(id: UUID(), name: "Low"))
        let data = try #require(original.encoded())
        #expect(WatchState.decode(data) == original)
    }

    @Test("The alarm mode survives the round trip, and a state from an older phone reads without it")
    func alarmModeRoundTrip() throws {
        var original = state()
        original.alarmMode = AlarmModeBadge(name: "Night", symbol: "moon.fill", color: "indigo")
        let data = try #require(original.encoded())
        #expect(WatchState.decode(data)?.alarmMode == original.alarmMode)

        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "alarmMode")
        let older = try JSONSerialization.data(withJSONObject: object)
        let decoded = try #require(WatchState.decode(older))
        #expect(decoded.alarmMode == nil)
        #expect(decoded.device == "Trio")
    }

    @Test("The active override is the one whose period contains the time")
    func activeOverride() {
        let state = state()
        #expect(state.activeOverride(at: t0)?.name == "Exercise")
        #expect(state.activeOverride(at: t0.addingTimeInterval(-5400))?.name == "Sleep")
        #expect(state.activeOverride(at: t0.addingTimeInterval(-3000)) == nil)
        #expect(state.activeOverride(at: t0.addingTimeInterval(1800)) == nil)
    }

    @Test("Commands keep their action, id and creation time")
    func commandRoundTrip() throws {
        let actions: [WatchCommand.Action] = [
            .bolus(units: 1.25),
            .meal(carbs: 30, fat: 10, protein: 5, bolus: 2, consumedAt: t0),
            .startOverride(presetID: "Exercise"),
            .cancelOverride,
            .startTempTarget(presetID: UUID().uuidString),
            .cancelTempTarget,
            .snoozeAlarm,
            .snoozeAll(until: t0),
            .snoozeAll(until: nil),
        ]
        for action in actions {
            let command = WatchCommand(action: action)
            let decoded = try JSONDecoder().decode(WatchCommand.self, from: JSONEncoder().encode(command))
            #expect(decoded == command)
        }
    }

    @Test("Glucose and delta follow the phone's unit formatting")
    func glucoseFormatting() {
        #expect(WatchFormat.glucose(142, unit: .mgdl) == "142")
        #expect(WatchFormat.delta(-3, unit: .mgdl) == "-3")
        #expect(WatchFormat.delta(4, unit: .mgdl) == "+4")
        #expect(WatchFormat.delta(0.4, unit: .mgdl) == "0")
        let oneMmol = WatchFormat.delta(GlucoseConversion.mmolToMgDl, unit: .mmol)
        #expect(oneMmol.hasPrefix("+1") && oneMmol.count == 4)
        #expect(!WatchFormat.delta(0.5, unit: .mmol).hasPrefix("+"))
    }

    @Test("Range colors match the phone: a reading on a line is in range")
    func rangeColors() {
        #expect(WatchFormat.bgColor(69, lowMgdl: 70, highMgdl: 180, unit: .mgdl) == .red)
        #expect(WatchFormat.bgColor(70, lowMgdl: 70, highMgdl: 180, unit: .mgdl) == .green)
        #expect(WatchFormat.bgColor(180, lowMgdl: 70, highMgdl: 180, unit: .mgdl) == .green)
        #expect(WatchFormat.bgColor(181, lowMgdl: 70, highMgdl: 180, unit: .mgdl) == .yellow)
        #expect(WatchFormat.bgColor(250, lowMgdl: 70, highMgdl: 180, unit: .mgdl, colored: false) == .primary)
    }

    @Test("Range colors compare at the displayed mmol/L precision")
    func rangeColorsMmol() {
        // 181 mg/dL displays 10.0, the high line; 182 displays 10.1.
        #expect(WatchFormat.bgColor(181, lowMgdl: 70, highMgdl: 180, unit: .mmol) == .green)
        #expect(WatchFormat.bgColor(182, lowMgdl: 70, highMgdl: 180, unit: .mmol) == .yellow)
        #expect(WatchFormat.bgColor(69, lowMgdl: 70, highMgdl: 180, unit: .mmol) == .red)
    }
}
