// LoopFollow
// SensorFailedCondition.swift

import Foundation

/// Fires once for each sensor failure the CGM reports in a "CGM: <state>"
/// note, for as long as no reading has arrived since.
struct SensorFailedCondition: AlarmCondition {
    static let type: AlarmType = .sensorFailed
    init() {}

    func evaluate(alarm _: Alarm, data: AlarmData, now _: Date) -> Bool {
        guard let failure = data.sensorFailure, failure.isSensorFailure else { return false }

        let failedAt = failure.date.timeIntervalSince1970
        let lastNotified = Storage.shared.lastSensorFailedNotified.value ?? 0
        guard failedAt > lastNotified else { return false }

        Storage.shared.lastSensorFailedNotified.value = failedAt
        return true
    }
}
