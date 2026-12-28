// LoopFollow
// AlarmTask.swift

import Foundation

extension MainViewController {
    func scheduleAlarmTask(initialDelay: TimeInterval = 30) {
        let firstRun = Date().addingTimeInterval(initialDelay)
        TaskScheduler.shared.scheduleTask(id: .alarmCheck, nextRun: firstRun) { [weak self] in
            guard let self = self else { return }
            self.alarmTaskAction()
        }
    }

    func alarmTaskAction() {
        DispatchQueue.main.async {
            let now = Date().timeIntervalSince1970
            let latestOverrideStart = self.overrideGraphData.last { $0.date <= now }?.date
            let latestOverrideEnd = self.overrideGraphData.last { $0.endDate <= now }?.endDate
            let latestTempTargetStart = self.tempTargetGraphData.last { $0.date <= now }?.date
            let latestTempTargetEnd = self.tempTargetGraphData.last { $0.endDate <= now }?.endDate
            let activeOverrideEnd = self.overrideGraphData.last { $0.date <= now && ($0.scheduledEndDate ?? 0) > now }?.scheduledEndDate
            let activeTempTargetEnd = self.tempTargetGraphData.last { $0.date <= now && $0.endDate > now }?.scheduledEndDate
            let recBolus = Observable.shared.deviceRecBolus.value
            let COB = self.latestCOB?.value
            let sensorInsertedAt = Storage.shared.sageInsertTime.value
            let pumpInsertTime = Storage.shared.cageInsertTime.value
            let latestPumpVol = self.latestPumpVolume
            let bolusEntries = self.bolusData.map { BolusEntry(units: $0.value, date: Date(timeIntervalSince1970: $0.date)) }
            let latestBattery = Observable.shared.deviceBatteryLevel.value
            let latestPumpBattery = Observable.shared.pumpBatteryLevel.value
            let recentCarbs: [CarbSample] = self.carbData.map { CarbSample(grams: $0.value, date: Date(timeIntervalSince1970: $0.date)) }

            let alarmData = AlarmData(
                bgReadings: self.bgData
                    .suffix(24)
                    .map { GlucoseValue(sgv: $0.sgv, date: Date(timeIntervalSince1970: $0.date)) }, /// These are oldest .. newest
                predictionData: self.alarmPredictionData(), /// These are oldest .. newest
                expireDate: Storage.shared.expirationDate.value,
                lastLoopTime: Observable.shared.alertLastLoopTime.value,
                latestOverrideStart: latestOverrideStart,
                latestOverrideEnd: latestOverrideEnd,
                latestTempTargetStart: latestTempTargetStart,
                latestTempTargetEnd: latestTempTargetEnd,
                activeOverrideEnd: activeOverrideEnd,
                activeTempTargetEnd: activeTempTargetEnd,
                recBolus: recBolus,
                COB: COB,
                sageInsertTime: sensorInsertedAt,
                pumpInsertTime: pumpInsertTime,
                latestPumpVolume: latestPumpVol,
                IOB: self.latestIOB?.value,
                recentBoluses: bolusEntries,
                latestBattery: latestBattery,
                latestBatteryIsCharging: Observable.shared.deviceBatteryIsCharging.value,
                latestPumpBattery: latestPumpBattery,
                batteryHistory: self.deviceBatteryData,
                recentCarbs: recentCarbs,
                dbSizePercentage: Observable.shared.dbSizePercentage.value,
                sensorFailure: CGMSensorState.latestFailure(
                    in: self.cgmSensorStates,
                    latestBGDate: self.bgData.last.map { Date(timeIntervalSince1970: $0.date) }
                )
            )

            let finalAlarmData: AlarmData
            if Observable.shared.debug.value {
                self.saveLatestAlarmDataToFile(alarmData)
                finalAlarmData = self.loadTestAlarmData() ?? alarmData
            } else {
                finalAlarmData = alarmData
            }

            if Storage.shared.debugLogLevel.value {
                LogManager.shared.log(category: .alarm, message: "Checking alarms based on \(finalAlarmData.logSummary)", isDebug: true)
                self.logAlarmConfigurationIfNeeded()
            }

            AlarmManager.shared.checkAlarms(data: finalAlarmData)

            TaskScheduler.shared.rescheduleTask(id: .alarmCheck, to: Date().addingTimeInterval(60))
        }
    }

    /// Writes the full alarm configuration to the log when it changes and
    /// once per calendar day, so every daily log file contains it.
    private func logAlarmConfigurationIfNeeded() {
        let alarms = Storage.shared.alarms.value
        let today = Calendar.current.startOfDay(for: Date())
        guard alarms != Self.lastLoggedAlarms || today != Self.lastLoggedAlarmsDay else { return }
        Self.lastLoggedAlarms = alarms
        Self.lastLoggedAlarmsDay = today
        LogManager.shared.log(category: .alarm, message: "Alarms \(alarms)", isDebug: true)
    }

    private static var lastLoggedAlarms: [Alarm]?
    private static var lastLoggedAlarmsDay: Date?

    /// Builds the forward glucose series the low alarm looks ahead in,
    /// oldest .. newest at 5-minute spacing.
    ///
    /// Both series come from the full forecast as uploaded, independent of the
    /// graph settings. Loop reports a single forecast; Trio reports four,
    /// collapsed into the lowest value per point in time by
    /// `lowestForecast(forecasts:start:cap:)`.
    func alarmPredictionData() -> [GlucoseValue] {
        if Storage.shared.device.value == "Loop" {
            guard let predBGs = loopPredBGs else { return [] }
            return MainViewController.lowestForecast(
                forecasts: [predBGs],
                start: loopPredUpdatedTime ?? Date().timeIntervalSince1970
            )
        }

        guard let predBGs = openAPSPredBGs else { return [] }

        let forecasts = ["ZT", "IOB", "COB", "UAM"].compactMap { predBGs[$0] }
        return MainViewController.lowestForecast(
            forecasts: forecasts,
            start: openAPSPredUpdatedTime ?? Date().timeIntervalSince1970
        )
    }

    /// Maximum number of points (5-minute spacing) the low alarm looks at:
    /// enough to reach the longest predictive look-ahead the editor offers.
    static let alarmForecastPointCap = LowBGCondition.forecastPoints(forMinutes: LowBGCondition.maxPredictiveMinutes)

    /// Collapses several forecasts into a single series by taking the **lowest**
    /// value at each point in time, oldest .. newest at 5-minute spacing.
    ///
    /// Trio/OpenAPS reports four forecasts (ZT, IOB, COB, UAM) rather than the
    /// single one Loop provides, so this lets the predictive-low alarm fire if
    /// *any* forecast dips to or below the threshold. Empty forecasts are ignored,
    /// and each point uses whichever forecasts still extend that far, so one short
    /// forecast does not shorten the look-ahead.
    static func lowestForecast(
        forecasts: [[Double]],
        start: TimeInterval,
        cap: Int = alarmForecastPointCap
    ) -> [GlucoseValue] {
        let nonEmpty = forecasts.filter { !$0.isEmpty }
        guard !nonEmpty.isEmpty else { return [] }

        let count = min(nonEmpty.map { $0.count }.max() ?? 0, cap)

        return (0 ..< count).compactMap { i in
            let valuesAtIndex = nonEmpty.compactMap { i < $0.count ? $0[i] : nil }
            guard let lowest = valuesAtIndex.min() else { return nil }
            return GlucoseValue(
                sgv: Int(lowest.rounded()),
                date: Date(timeIntervalSince1970: start + Double(i) * 300)
            )
        }
    }

    func saveLatestAlarmDataToFile(_ alarmData: AlarmData) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        do {
            let data = try encoder.encode(alarmData)
            let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!.appendingPathComponent("latestAlarmData.json")
            try data.write(to: url)
        } catch {
            LogManager.shared.log(category: .alarm, message: "Failed to save latest AlarmData: \(error)", isDebug: true)
        }
    }

    func loadTestAlarmData() -> AlarmData? {
        let fileManager = FileManager.default
        let url = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!.appendingPathComponent("testAlarmData.json")

        if fileManager.fileExists(atPath: url.path) {
            do {
                let data = try Data(contentsOf: url)
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                let alarmData = try decoder.decode(AlarmData.self, from: data)
                LogManager.shared.log(category: .alarm, message: "Loaded test AlarmData from \(url.path)", isDebug: true)
                return alarmData
            } catch {
                LogManager.shared.log(category: .alarm, message: "Failed to load test AlarmData: \(error)", isDebug: true)
            }
        }
        return nil
    }
}
