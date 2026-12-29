// LoopFollow
// DeviceStatus.swift

import Foundation
import HealthKit
import SwiftUI

extension MainViewController {
    /// Loads the newest record with loop data, and the newest record of any kind when
    /// the last day has none.
    func webLoadNSDeviceStatus() {
        loadNSDeviceStatus(parameters: DeviceStatusSummary.loopRecordQuery(now: Date()), fallBackToLatest: true)
    }

    private func loadNSDeviceStatus(parameters: [String: String], fallBackToLatest: Bool) {
        NightscoutUtils.executeDynamicRequest(eventType: .deviceStatus, parameters: parameters, hubPart: .devicestatus) { result in
            switch result {
            case let .success(json):
                if let jsonDeviceStatus = json as? [[String: AnyObject]], jsonDeviceStatus.isEmpty, fallBackToLatest {
                    self.loadNSDeviceStatus(parameters: DeviceStatusSummary.latestRecordQuery, fallBackToLatest: false)
                } else if let jsonDeviceStatus = json as? [[String: AnyObject]] {
                    DispatchQueue.main.async {
                        self.updateDeviceStatusDisplay(jsonDeviceStatus: jsonDeviceStatus)
                        Storage.shared.lastLoopingChecked.value = Date()
                    }
                } else {
                    self.handleDeviceStatusError()
                }
            case .failure:
                self.handleDeviceStatusError()
            }
        }
    }

    private func handleDeviceStatusError() {
        LogManager.shared.log(category: .deviceStatus, message: "Device status fetch failed!", limitIdentifier: "Device status fetch failed!")
        DispatchQueue.main.async {
            Storage.shared.lastLoopingChecked.value = Date()
            TaskScheduler.shared.rescheduleTask(id: .deviceStatus, to: Date().addingTimeInterval(10))
            self.evaluateNotLooping()
        }
    }

    func evaluateNotLooping() {
        guard let lastLoopTime = Observable.shared.alertLastLoopTime.value, lastLoopTime > 0 else {
            return
        }

        let now = TimeInterval(Date().timeIntervalSince1970)
        let nonLoopingTimeThreshold: TimeInterval = 15 * 60

        if IsNightscoutEnabled(), (now - lastLoopTime) >= nonLoopingTimeThreshold, lastLoopTime > 0 {
            IsNotLooping = true
            Observable.shared.isNotLooping.value = true

            Observable.shared.loopStatusText.value = "⚠️ Not Looping!"
            Observable.shared.loopStatusColor.value = .yellow
            #if !targetEnvironment(macCatalyst)
                LiveActivityManager.shared.refreshFromCurrentState(reason: "notLooping")
            #endif

        } else {
            IsNotLooping = false
            Observable.shared.isNotLooping.value = false

            Observable.shared.loopStatusColor.value = .primary
            #if !targetEnvironment(macCatalyst)
                LiveActivityManager.shared.refreshFromCurrentState(reason: "loopingResumed")
            #endif
        }
    }

    // NS Device Status Response Processor
    /// How long a watch battery report counts, as on Trio's side.
    static let watchBatteryValidFor: TimeInterval = 3600

    /// Clears the Watch Battery row once its report is over an hour old, also when no new device
    /// status arrives (the phone stopped uploading). Called with each "min ago" update.
    func expireWatchBattery(now: Date = Date()) {
        guard let reportedAt = watchBatteryReportedAt,
              now.timeIntervalSince(reportedAt) >= Self.watchBatteryValidFor
        else { return }
        watchBatteryReportedAt = nil
        infoManager.clearInfoData(type: .watchBattery)
    }

    func updateDeviceStatusDisplay(jsonDeviceStatus: [[String: AnyObject]]) {
        let previousIOBText = Observable.shared.iobText.value
        let previousDeviceWasLoop = Storage.shared.device.value == "Loop"
        infoManager.clearInfoData(types: [.iob, .cob, .battery, .pump, .pumpBattery, .target, .isf, .carbRatio, .updated, .recBolus, .tdd, .smoothedBG, .watchBattery])

        // For Loop, clear the current override here - For Trio, it is handled using treatments
        if Storage.shared.device.value == "Loop" {
            infoManager.clearInfoData(types: [.override])
        }

        if jsonDeviceStatus.count == 0 {
            LogManager.shared.log(category: .deviceStatus, message: "Device status is empty")
            TaskScheduler.shared.rescheduleTask(id: .deviceStatus, to: Date().addingTimeInterval(5 * 60))
            return
        }

        // Process the current data first
        let lastDeviceStatus = jsonDeviceStatus[0] as [String: AnyObject]?

        // pump and uploader
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate,
                                   .withTime,
                                   .withDashSeparatorInDate,
                                   .withColonSeparatorInTime]

        Observable.shared.previousAlertLastLoopTime.value = Observable.shared.alertLastLoopTime.value

        Observable.shared.trioIdleCycle.value = lastDeviceStatus.flatMap {
            LastLoopTime.trioIdleCycle(deviceStatus: $0, formatter: formatter)
        }
        Observable.shared.trioEnactedTime.value = lastDeviceStatus.flatMap {
            LastLoopTime.trioEnactedTime(deviceStatus: $0, formatter: formatter)
        }
        if let request = lastDeviceStatus.flatMap({ LastLoopTime.trioTempRequest(deviceStatus: $0, formatter: formatter) }),
           request > (Observable.shared.trioTempRequest.value ?? 0)
        {
            Observable.shared.trioTempRequest.value = request
        }
        if let lastDeviceStatus,
           let loopTime = [
               LastLoopTime.resolve(deviceStatus: lastDeviceStatus, formatter: formatter),
               LastLoopTime.trioCycleDuringTemp(
                   Observable.shared.trioIdleCycle.value,
                   runningTemp: Observable.shared.trioRunningTemp.value,
                   enacted: Observable.shared.trioEnactedTime.value,
                   request: Observable.shared.trioTempRequest.value
               ),
           ].compactMap({ $0 }).max(),
           loopTime > (Observable.shared.alertLastLoopTime.value ?? 0)
        {
            Observable.shared.alertLastLoopTime.value = loopTime
            Storage.shared.lastLoopTime.value = loopTime
        }

        if let lastPumpRecord = lastDeviceStatus?["pump"] as? [String: AnyObject] {
            if let bolusIncrement = lastPumpRecord["bolusIncrement"] as? Double, bolusIncrement > 0 {
                Storage.shared.bolusIncrement.value = HKQuantity(unit: .internationalUnit(), doubleValue: bolusIncrement)
                Storage.shared.bolusIncrementDetected.value = true
            } else if let model = lastPumpRecord["model"] as? String, model == "Dash" {
                Storage.shared.bolusIncrement.value = HKQuantity(unit: .internationalUnit(), doubleValue: 0.05)
                Storage.shared.bolusIncrementDetected.value = true
            } else {
                Storage.shared.bolusIncrementDetected.value = false
            }

            if let clockString = lastPumpRecord["clock"] as? String,
               let lastPumpTime = formatter.date(from: clockString)?.timeIntervalSince1970
            {
                let reservoir = PumpReservoirResolver.resolve(
                    reservoir: lastPumpRecord["reservoir"] as? Double,
                    pumpID: lastPumpRecord["pumpID"] as? String,
                    manufacturer: lastPumpRecord["manufacturer"] as? String,
                    model: lastPumpRecord["model"] as? String,
                    displayOverride: lastPumpRecord["reservoir_display_override"] as? String,
                    cache: Storage.shared.pumpReservoirCache.value,
                    date: Date(timeIntervalSince1970: lastPumpTime)
                )
                Storage.shared.pumpReservoirCache.value = reservoir.cache

                switch reservoir.state {
                case let .units(units):
                    latestPumpVolume = units
                    infoManager.updateInfoData(type: .pump, value: String(format: "%.0f", units) + "U", numericValue: units)
                    Storage.shared.lastPumpReservoirU.value = units
                case .aboveReportingLimit:
                    // Pumps that only report "50+" get treated as exactly 50, both
                    // for the volume alarm and for the info row's coloring.
                    latestPumpVolume = 50.0
                    infoManager.updateInfoData(type: .pump, value: "50+U", numericValue: 50.0)
                    Storage.shared.lastPumpReservoirU.value = nil
                case let .status(status):
                    latestPumpVolume = nil
                    infoManager.updateInfoData(type: .pump, value: status)
                    Storage.shared.lastPumpReservoirU.value = nil
                case .unknown:
                    // The row stays cleared, which the info table renders as an em dash.
                    latestPumpVolume = nil
                    Storage.shared.lastPumpReservoirU.value = nil
                }
            }

            // Parse pump battery percentage
            if let pumpBatteryRecord = lastPumpRecord["battery"] as? [String: AnyObject],
               let pumpBatteryPercent = pumpBatteryRecord["percent"] as? Double
            {
                infoManager.updateInfoData(type: .pumpBattery, value: String(format: "%.0f", pumpBatteryPercent) + "%", numericValue: pumpBatteryPercent)
                Observable.shared.pumpBatteryLevel.value = pumpBatteryPercent
                latestPumpBatteryDate = Date()
            } else if let lastPercent = Observable.shared.pumpBatteryLevel.value,
                      let lastDate = latestPumpBatteryDate,
                      Date().timeIntervalSince(lastDate) <= 60 * 60
            {
                // Some records leave out the pump battery, and the level changes
                // slowly, so the last reading is shown for up to an hour.
                infoManager.updateInfoData(type: .pumpBattery, value: String(format: "%.0f", lastPercent) + "%", numericValue: lastPercent)
            }

            if let uploader = lastDeviceStatus?["uploader"] as? [String: AnyObject],
               let upbat = uploader["battery"] as? Double
            {
                let isCharging = uploader["isCharging"] as? Bool
                let batteryText: String
                if isCharging == true {
                    batteryText = "⚡️ " + String(format: "%.0f", upbat) + "%"
                } else {
                    batteryText = String(format: "%.0f", upbat) + "%"
                }
                infoManager.updateInfoData(type: .battery, value: batteryText, numericValue: upbat)
                Observable.shared.deviceBatteryLevel.value = upbat
                Observable.shared.deviceBatteryIsCharging.value = isCharging

                let timestamp = uploader["timestamp"] as? Date ?? Date()
                let currentBattery = DataStructs.batteryStruct(batteryLevel: upbat, timestamp: timestamp)
                deviceBatteryData.append(currentBattery)

                // store only the last 30 battery readings
                if deviceBatteryData.count > 30 {
                    deviceBatteryData.removeFirst()
                }
            }

            // Trio adds the Apple Watch's battery while the watch reported it within the last hour.
            // LoopFollow checks the report's age too: when the phone stops uploading, the row
            // clears an hour after the report (expireWatchBattery) instead of keeping the last level
            // while the watch drains.
            watchBatteryReportedAt = nil
            if let watch = lastDeviceStatus?["watchBattery"] as? [String: AnyObject],
               let level = (watch["battery"] as? NSNumber)?.doubleValue
            {
                let reportedAt = watch["timestamp"].flatMap { NightscoutUtils.parseDateValue($0) } ?? Date()
                if Date().timeIntervalSince(reportedAt) < Self.watchBatteryValidFor {
                    let charging = watch["isCharging"] as? Bool == true
                    let text = (charging ? "⚡️ " : "") + String(format: "%.0f", level) + "%"
                    infoManager.updateInfoData(type: .watchBattery, value: text, numericValue: level)
                    watchBatteryReportedAt = reportedAt
                }
            }
        }

        // Loop - handle new data
        if let lastLoopRecord = lastDeviceStatus?["loop"] as? [String: AnyObject] {
            DeviceStatusLoop(formatter: formatter, lastLoopRecord: lastLoopRecord)

            var oText = ""
            currentOverride = 1.0
            if let lastOverride = lastDeviceStatus?["override"] as? [String: AnyObject],
               let isActive = lastOverride["active"] as? Bool, isActive
            {
                if let lastCorrection = lastOverride["currentCorrectionRange"] as? [String: AnyObject],
                   let minValue = lastCorrection["minValue"] as? Double,
                   let maxValue = lastCorrection["maxValue"] as? Double
                {
                    if let multiplier = lastOverride["multiplier"] as? Double {
                        currentOverride = multiplier
                        oText += String(format: "%.0f%%", multiplier * 100)
                    } else {
                        oText += "100%"
                    }

                    oText += " ("
                    oText += Localizer.toDisplayUnits(String(minValue)) + "-" + Localizer.toDisplayUnits(String(maxValue)) + ")"
                }

                infoManager.updateInfoData(type: .override, value: oText)
            } else {
                infoManager.clearInfoData(type: .override)
            }
        }

        // OpenAPS - handle new data
        if let lastLoopRecord = lastDeviceStatus?["openaps"] as? [String: AnyObject] {
            DeviceStatusOpenAPS(formatter: formatter, lastDeviceStatus: lastDeviceStatus, lastLoopRecord: lastLoopRecord)
        }

        // If the active looping system flipped (Loop ⇄ Trio/OpenAPS), drop the previous
        // system's forecast so it doesn't linger next to the one just drawn above.
        let currentDeviceIsLoop = Storage.shared.device.value == "Loop"
        if currentDeviceIsLoop != previousDeviceWasLoop {
            if currentDeviceIsLoop {
                clearOpenAPSPredictionGraph()
            } else {
                clearLoopPredictionGraph()
            }
        }

        // Start the timer based on the timestamp
        let now = dateTimeUtils.getNowTimeIntervalUTC()
        let secondsAgo = max(0, now - (Observable.shared.alertLastLoopTime.value ?? 0))

        DispatchQueue.main.async {
            var interval: Double
            if secondsAgo >= (20 * 60) {
                interval = 5 * 60
            } else if secondsAgo >= (10 * 60) {
                interval = 60
            } else if secondsAgo >= (7 * 60) {
                interval = 30
            } else if secondsAgo >= (5 * 60) {
                interval = 10
            } else {
                interval = 310 - secondsAgo
                TaskScheduler.shared.rescheduleTask(id: .alarmCheck, to: Date().addingTimeInterval(3))
            }

            if NightscoutSocketManager.shared.connectionState == .authenticated {
                interval = max(interval * 3, 60)
            }

            TaskScheduler.shared.rescheduleTask(
                id: .deviceStatus,
                to: Date().addingTimeInterval(interval)
            )
        }

        evaluateNotLooping()

        DeviceStatusHistory.shared.ingestLatest(lastDeviceStatus)

        // Mark device status as loaded for initial loading state
        markDataLoaded("deviceStatus")

        if Storage.shared.contactEnabled.value, !HubClient.shared.isHubMode, Storage.shared.contactIOB.value != .off,
           Observable.shared.iobText.value != previousIOBText
        {
            contactImageUpdater.updateContactImage(
                bgValue: Observable.shared.bgText.value,
                trend: Observable.shared.directionText.value,
                delta: Observable.shared.deltaText.value,
                iob: Observable.shared.iobText.value,
                stale: Observable.shared.bgStale.value
            )
        }

        LogManager.shared.log(category: .deviceStatus, message: "Update Device Status done", isDebug: true)
    }
}
