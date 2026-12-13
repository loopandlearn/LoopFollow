// LoopFollow
// AlarmManager.swift

import Foundation
import UIKit
import UserNotifications

class AlarmManager {
    static let shared = AlarmManager()

    private let evaluators: [AlarmType: AlarmCondition]
    private var lastBGAlarmTime: Date?

    private init(
        conditionTypes: [AlarmCondition.Type] = [
            BuildExpireCondition.self,
            LowBGCondition.self,
            HighBGCondition.self,
            FastDropCondition.self,
            NotLoopingCondition.self,
            OverrideStartCondition.self,
            OverrideEndCondition.self,
            TempTargetStartCondition.self,
            TempTargetEndCondition.self,
            RecBolusCondition.self,
            COBCondition.self,
            MissedReadingCondition.self,
            FastRiseCondition.self,
            TemporaryCondition.self,
            SensorAgeCondition.self,
            PumpChangeCondition.self,
            PumpVolumeCondition.self,
            PumpBatteryCondition.self,
            IOBCondition.self,
            BatteryCondition.self,
            BatteryDropCondition.self,
            FutureCarbsCondition.self,
            MissedBolusCondition.self,
            DBSizeCondition.self,
        ]
    ) {
        var dict = [AlarmType: AlarmCondition]()
        conditionTypes.forEach { dict[$0.type] = $0.init() }
        evaluators = dict
    }

    @MainActor func checkAlarms(data: AlarmData) {
        let now = Date()
        #if !targetEnvironment(macCatalyst)
            if #available(iOS 26, *), UIApplication.shared.applicationState == .active {
                HubAlarmKit.setOnScreen(true)
            }
        #endif
        var alarmTriggered = false

        // No alarm activity while onboarding is on screen — existing or
        // QR-imported alarms shouldn't sound mid-setup.
        if Observable.shared.isOnboardingActive.value {
            if Observable.shared.currentAlarm.value != nil {
                stopAlarm()
            }
            return
        }

        let config = Storage.shared.alarmConfiguration.value

        // Honor the "Snooze All" setting. If active, stop any current alarm and exit.
        if let snoozeUntil = config.snoozeUntil, snoozeUntil > now {
            if Observable.shared.currentAlarm.value != nil {
                stopAlarm(reportToHub: true)
            }
            return
        }

        // LF Hub evaluates and delivers the alarms of the types it checks while it drives
        // them; this app checks the rest. A sound this app started for an alarm the hub
        // checks stops; the hub's alarm rings instead. Such an alarm stays the current
        // alarm only while the hub sounds it.
        var alarms = Storage.shared.alarms.value
        let hubDrives = HubClient.shared.drivesAlarms
        if hubDrives {
            alarms = HubClient.shared.alarmsCheckedHere(alarms)
            if let current = Observable.shared.currentAlarm.value, !alarms.contains(where: { $0.id == current }) {
                if Observable.shared.alarmSoundPlaying.value {
                    AlarmSound.stop()
                }
                if !HubClient.shared.isAdopted(current) {
                    Observable.shared.currentAlarm.value = nil
                    Observable.shared.currentAlarmTitleOverride.value = nil
                }
            }
            if alarms.isEmpty { return }
        }

        let sorted = alarms.sorted(by: Alarm.byPriorityThenSpec)
        var skipType: AlarmType?

        let isLatestReadingRecent: Bool = {
            guard let last = data.bgReadings.last else { return false }
            return now.timeIntervalSince(last.date) <= 5 * 60
        }()

        for alarm in sorted {
            // If there is already an active (snoozed) alarm of this type, skip to next [type]
            if alarm.type == skipType {
                continue
            }

            // If an alarm is BG-based, it usually requires recent data.
            // We make a specific exception for .missedReading, whose entire
            // purpose is to fire when recent BG data is NOT recent.
            if alarm.type.isBGBased, alarm.type != .missedReading, !isLatestReadingRecent {
                continue
            }

            // If this is a bg-based alarm and we've already handled that same BG reading,
            // skip until we see a newer one.
            if alarm.type.isBGBased,
               let lastHandled = lastBGAlarmTime,
               let latestDate = data.bgReadings.last?.date,
               !(latestDate > lastHandled)
            {
                continue
            }

            // If the alarm itself is snoozed skip it, and skip lower‑priority alarms of the same type.
            // We still want other types af alarm to go off, so we continue here without breaking.
            // A joint alarm snoozed for everyone from another phone counts as snoozed.
            if HubClient.shared.snoozedUntil(alarm, now: now) != nil {
                skipType = alarm.type
                continue
            }

            // Evaluate the alarm condition.
            guard let checker = evaluators[alarm.type],
                  checker
                  .shouldFire(
                      alarm: alarm,
                      data: data,
                      now: now,
                      config: Storage.shared.alarmConfiguration.value
                  )
            else {
                // If this alarm is active, but no longer fulfill the requirements, stop it.
                // Continue evaluating other alarams. The hub stops its own alarm when
                // its check clears it.
                if Observable.shared.currentAlarm.value == alarm.id {
                    LogManager.shared.log(category: .alarm, message: "Stopping alarm \(alarm) because it no longer meets its requirements", isDebug: true)

                    stopAlarm()
                }

                continue
            }

            let titleOverride = checker.firedTitle

            // An active alarm that still fulfills the requirements stays active.
            // A different phase of it (an end alarm's early warning followed
            // by the end itself) is announced with its own title.
            if Observable.shared.currentAlarm.value == alarm.id {
                if titleOverride != Observable.shared.currentAlarmTitleOverride.value {
                    Observable.shared.currentAlarmTitleOverride.value = titleOverride
                    alarm.trigger(config: Storage.shared.alarmConfiguration.value, now: now, titleOverride: titleOverride)
                }
                break
            }

            // Fire the alarm and break the loop; we only allow one alarm per evaluation tick.
            Observable.shared.currentAlarmTitleOverride.value = titleOverride
            Observable.shared.currentAlarm.value = alarm.id

            alarm.trigger(config: Storage.shared.alarmConfiguration.value, now: now, titleOverride: titleOverride)

            // Store the latest bg time so we don't use it again
            if alarm.type.isBGBased,
               let latestDate = data.bgReadings.last?.date
            {
                lastBGAlarmTime = latestDate
            }

            if alarm.type == .temporary {
                // turn it off and persist
                var list = Storage.shared.alarms.value
                if let idx = list.firstIndex(where: { $0.id == alarm.id }) {
                    list[idx].isEnabled = false
                    list[idx].snoozedUntil = nil
                    Storage.shared.alarms.value = list
                }
            }

            alarmTriggered = true
            break
        }

        if !hubDrives, isLatestReadingRecent, Storage.shared.persistentNotification.value, !alarmTriggered, let latestDate = data.bgReadings.last?.date, latestDate > Storage.shared.persistentNotificationLastBGTime.value {
            sendNotification(title: "Latest BG")
            Storage.shared.persistentNotificationLastBGTime.value = now
        }
    }

    /// Snoozes the sounding alarm for `snoozeUnits` (its own snooze when nil), or acknowledges it
    /// when that is 0, on this phone. With `forEveryone`, a joint alarm is snoozed or acknowledged
    /// on every phone too: LF Hub does it for the joint alarms of its type.
    func performSnooze(_ snoozeUnits: Int? = nil, forEveryone: Bool = false) {
        guard let alarmID = Observable.shared.currentAlarm.value else { return }
        var alarms = Storage.shared.alarms.value
        if let idx = alarms.firstIndex(where: { $0.id == alarmID }) {
            let alarm = alarms[idx]
            let units = snoozeUnits ?? alarm.snoozeDuration
            var snoozedUntil: Date?
            if units > 0 {
                let snoozeSeconds = Double(units) * alarm.type.snoozeTimeUnit.seconds
                snoozedUntil = Date().addingTimeInterval(snoozeSeconds)
                alarms[idx].snoozedUntil = snoozedUntil
                Storage.shared.alarms.value = alarms
            }
            if forEveryone, alarm.joint {
                HubClient.shared.snoozeForEveryone(alarmID, until: snoozedUntil)
            }
            Observable.shared.alarmSoundPlaying.value = false
            stopAlarm(reportToHub: true)
        }
    }

    /// Stops the current alarm. With `reportToHub`, in Hub mode its system alarm stops
    /// too and the hub takes it as handled here.
    func stopAlarm(reportToHub: Bool = false) {
        // A hub-delivered alarm also rings as a system alarm and repeats at the hub.
        if reportToHub, let alarmID = Observable.shared.currentAlarm.value, HubClient.shared.isHubMode {
            #if !targetEnvironment(macCatalyst)
                if #available(iOS 26, *) { HubAlarmKit.stop(alarmID: alarmID) }
            #endif
            HubClient.shared.alarmHandled(alarmID)
        }
        AlarmSound.stop()
        Observable.shared.currentAlarm.value = nil
        Observable.shared.currentAlarmTitleOverride.value = nil
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
    }

    func sendNotification(title: String, body: String? = nil, actionTitle: String? = nil) {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()

        let content = UNMutableNotificationContent()
        content.title = title
        content.subtitle += Observable.shared.bgText.value + " "
        content.subtitle += Observable.shared.directionText.value + " "
        content.subtitle += Observable.shared.deltaText.value
        if let body {
            content.body = body
        }
        content.categoryIdentifier = "category"
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)

        if let actionTitle = actionTitle {
            Self.registerNotificationCategories(snoozeTitle: actionTitle)
        }
    }

    /// Registers every notification category the app's notifications use; each call
    /// replaces the whole set. "category" carries the snooze action of the app's and
    /// LF Hub's alarms, titled for the latest alarm; "lfhub-ack" carries the Acknowledge
    /// action of LF Hub's alarms whose snooze duration is 0.
    static func registerNotificationCategories(snoozeTitle: String = "Snooze") {
        let openApp = UNNotificationAction(identifier: "OPEN_APP_ACTION", title: "Open App", options: .foreground)
        let snooze = UNNotificationAction(identifier: "snooze", title: snoozeTitle, options: [])
        let acknowledge = UNNotificationAction(identifier: "snooze", title: "Acknowledge", options: [])
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: BackgroundAlertIdentifier.categoryIdentifier, actions: [openApp], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: "category", actions: [snooze], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: HubAppGroup.acknowledgeCategory, actions: [acknowledge], intentIdentifiers: [], options: []),
        ])
    }
}
