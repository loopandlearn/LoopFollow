// LoopFollow
// AlarmData.swift

import Foundation

struct AlarmData: Codable {
    let bgReadings: [GlucoseValue]
    let predictionData: [GlucoseValue]
    let expireDate: Date?
    let lastLoopTime: TimeInterval?
    let latestOverrideStart: TimeInterval?
    let latestOverrideEnd: TimeInterval?
    let latestTempTargetStart: TimeInterval?
    let latestTempTargetEnd: TimeInterval?
    /// Scheduled end of the currently-active override/temp target, if known
    /// in advance — used by the end alarms' early warning.
    var activeOverrideEnd: TimeInterval?
    var activeTempTargetEnd: TimeInterval?
    let recBolus: Double?
    let COB: Double?
    let sageInsertTime: TimeInterval?
    let pumpInsertTime: TimeInterval?
    let latestPumpVolume: Double?
    let IOB: Double?
    let recentBoluses: [BolusEntry]
    let latestBattery: Double?
    let latestBatteryIsCharging: Bool?
    let latestPumpBattery: Double?
    let batteryHistory: [DataStructs.batteryStruct]
    let recentCarbs: [CarbSample]
    let dbSizePercentage: Double?
    /// The newest sensor failure the CGM reported after the newest reading.
    var sensorFailure: CGMSensorState?
    /// Unit the BG alarms compare in: `true` for mmol/L, `false` for mg/dL.
    /// `nil` (the default) uses the selected unit. Tests set it so they don't
    /// have to change `Storage.shared.units`.
    var mmol: Bool?
}

extension AlarmData {
    /// Rounds a mg/dL value to the precision shown on screen in the alarm's
    /// unit, so a threshold and a reading that display the same compare equal.
    func toDisplayPrecision(_ mgdl: Double) -> Double {
        GlucoseConversion.toDisplayPrecision(mgdl, mmol: mmol ?? (UnitSettingsStore.shared.glucoseUnit == .mmolL))
    }
}

extension AlarmData {
    /// Entries older than this are left out of `logSummary`.
    private static let logHistoryWindow: TimeInterval = 6 * 60 * 60

    private static func logFormatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter
    }

    private static let timeFormatter = logFormatter("HH:mm")
    private static let secondsFormatter = logFormatter("HH:mm:ss")
    private static let dateTimeFormatter = logFormatter("MM-dd HH:mm")
    private static let dateSecondsFormatter = logFormatter("MM-dd HH:mm:ss")

    /// One-line, compact rendering of the alarm input for the debug log.
    /// BG, prediction and battery series are written as `value@HH:mm`, bolus
    /// and carb entries as `value@HH:mm:ss` (with `MM-dd` when not dated
    /// today) and single timestamps as `MM-dd HH:mm`. Bolus and carb history
    /// is limited to the last six hours plus anything dated in the future.
    /// Called on the main thread.
    var logSummary: String {
        let calendar = Calendar.current
        let cutoff = Date().addingTimeInterval(-Self.logHistoryWindow)

        func fmt(_ value: Double) -> String {
            String(format: "%.3f", value).replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression)
        }
        func fmt(_ value: Double?) -> String {
            value.map { fmt($0) } ?? "nil"
        }
        func time(_ interval: TimeInterval?) -> String {
            guard let interval else { return "nil" }
            return interval > 0 ? Self.dateTimeFormatter.string(from: Date(timeIntervalSince1970: interval)) : "0"
        }
        func series(_ items: [(String, Date)]) -> String {
            "[" + items.map { "\($0.0)@\(Self.timeFormatter.string(from: $0.1))" }.joined(separator: " ") + "]"
        }
        func entries(_ items: [(String, Date)]) -> String {
            "[" + items.map { item in
                let formatter = calendar.isDateInToday(item.1) ? Self.secondsFormatter : Self.dateSecondsFormatter
                return "\(item.0)@\(formatter.string(from: item.1))"
            }.joined(separator: " ") + "]"
        }

        var parts = [String]()
        parts.append("bg=" + series(bgReadings.map { (String($0.sgv), $0.date) }))
        parts.append("prediction=" + series(predictionData.map { (String($0.sgv), $0.date) }))
        parts.append("boluses(\(recentBoluses.count))=" + entries(recentBoluses.filter { $0.date >= cutoff }.map { (fmt($0.units), $0.date) }))
        parts.append("carbs(\(recentCarbs.count))=" + entries(recentCarbs.filter { $0.date >= cutoff }.map { (fmt($0.grams), $0.date) }))
        parts.append("battery=" + series(batteryHistory.map { (fmt($0.batteryLevel), $0.timestamp) }))
        parts.append("latestBattery=\(fmt(latestBattery)) charging=\(latestBatteryIsCharging.map { String($0) } ?? "nil") pumpBattery=\(fmt(latestPumpBattery))")
        parts.append("IOB=\(fmt(IOB)) COB=\(fmt(COB)) recBolus=\(fmt(recBolus)) pumpVolume=\(fmt(latestPumpVolume)) dbSize=\(fmt(dbSizePercentage))")
        parts.append("lastLoop=\(time(lastLoopTime)) sage=\(time(sageInsertTime)) cage=\(time(pumpInsertTime))")
        parts.append("override=\(time(latestOverrideStart))-\(time(latestOverrideEnd)) activeOverrideEnd=\(time(activeOverrideEnd))")
        parts.append("tempTarget=\(time(latestTempTargetStart))-\(time(latestTempTargetEnd)) activeTempTargetEnd=\(time(activeTempTargetEnd))")
        parts.append("sensorFailure=\(sensorFailure.map { "\($0.name)@\(Self.dateTimeFormatter.string(from: $0.date))" } ?? "nil")")
        parts.append("expire=\(time(expireDate?.timeIntervalSince1970))")
        return parts.joined(separator: " ")
    }
}
