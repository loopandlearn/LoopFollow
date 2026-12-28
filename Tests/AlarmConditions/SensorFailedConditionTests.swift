// LoopFollow
// SensorFailedConditionTests.swift

import Foundation
@testable import LoopFollow
import Testing

@Suite(.serialized)
struct SensorFailedConditionTests {
    private let cond = SensorFailedCondition()
    private let alarm = Alarm(type: .sensorFailed)
    private let t0 = Date(timeIntervalSince1970: 1_790_000_000)

    init() {
        Storage.shared.lastSensorFailedNotified.value = nil
    }

    private func data(_ name: String?, minutes: Double = 0) -> AlarmData {
        var data = AlarmData.withBattery(nil)
        data.sensorFailure = name.map { CGMSensorState(name: $0, date: t0.addingTimeInterval(minutes * 60)) }
        return data
    }

    @Test("fires once for a failure")
    func firesOncePerFailure() {
        #expect(cond.evaluate(alarm: alarm, data: data("sensorFailed"), now: t0))
        #expect(!cond.evaluate(alarm: alarm, data: data("sensorFailed"), now: t0))
    }

    @Test("fires again for a later failure")
    func firesAgainForLaterFailure() {
        #expect(cond.evaluate(alarm: alarm, data: data("sensorFailed"), now: t0))
        #expect(cond.evaluate(alarm: alarm, data: data("sensorFailure11", minutes: 30), now: t0))
    }

    @Test("does not fire without a failure")
    func ignoresOtherStates() {
        #expect(!cond.evaluate(alarm: alarm, data: data(nil), now: t0))
        #expect(!cond.evaluate(alarm: alarm, data: data("warmup"), now: t0))
    }
}
