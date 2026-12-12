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

        applyFocusMode(alarms: alarms, now: now)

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
            // We still want other types af alarm to go off, so we continue here without breaking
            if let until = alarm.snoozedUntil, until > now {
                if AlarmModeEditing.snoozedAlarmHoldsBackItsType(alarm, config: config, focusModeID: AlarmModeMonitor.focusModeID) {
                    skipType = alarm.type
                }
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
                    recordFocusLevel(of: alarm)
                } else {
                    applyFocusLevelChange(to: alarm, now: now)
                }
                break
            }

            // Fire the alarm and break the loop; we only allow one alarm per evaluation tick.
            Observable.shared.currentAlarmTitleOverride.value = titleOverride
            Observable.shared.currentAlarm.value = alarm.id

            alarm.trigger(config: Storage.shared.alarmConfiguration.value, now: now, titleOverride: titleOverride)
            recordFocusLevel(of: alarm)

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

    /// Records the level the alarm was triggered with while alarms follow a Focus.
    /// A muted firing records the level too, so the end of a mute starts no sound.
    private func recordFocusLevel(of alarm: Alarm) {
        let config = Storage.shared.alarmConfiguration.value
        Observable.shared.currentAlarmLevel.value = config.usesFocus
            ? alarm.level(inMode: config.resolvedModeID(AlarmModeMonitor.focusModeID)) : nil
    }

    /// While alarms follow a Focus, the current alarm follows its level in the current
    /// mode on every check, also while no new readings arrive.
    private func applyFocusMode(alarms: [Alarm], now: Date) {
        guard Storage.shared.alarmConfiguration.value.usesFocus,
              let currentID = Observable.shared.currentAlarm.value,
              let current = alarms.first(where: { $0.id == currentID })
        else { return }
        applyFocusLevelChange(to: current, now: now)
    }

    /// While alarms follow a Focus, the current alarm follows its level in the current
    /// mode: off stops it (it waits and can fire again), silent to sound triggers it
    /// again, sound to silent quiets it. A change between once and repeat applies from
    /// the next firing.
    private func applyFocusLevelChange(to alarm: Alarm, now: Date) {
        let config = Storage.shared.alarmConfiguration.value
        guard config.usesFocus else { return }
        let level = alarm.level(inMode: config.resolvedModeID(AlarmModeMonitor.focusModeID))
        let previous = Observable.shared.currentAlarmLevel.value
        let action = AlarmModeSoundRule.action(firedWith: previous, now: level)
        if action != .stop {
            guard previous != level else { return }
            Observable.shared.currentAlarmLevel.value = level
        }
        switch action {
        case .stop:
            LogManager.shared.log(category: .alarm, message: "Alarm \(alarm.type.rawValue) is off in the new mode")
            stopAlarm()
        case .sound:
            LogManager.shared.log(category: .alarm, message: "Alarm \(alarm.type.rawValue) sounds in the new mode")
            alarm.trigger(config: config, now: now, titleOverride: Observable.shared.currentAlarmTitleOverride.value)
        case .quiet:
            LogManager.shared.log(category: .alarm, message: "Alarm \(alarm.type.rawValue) is silent in the new mode")
            AlarmSound.stop()
        case .none:
            break
        }
    }

    func performSnooze(_ snoozeUnits: Int? = nil) {
        guard let alarmID = Observable.shared.currentAlarm.value else { return }
        var alarms = Storage.shared.alarms.value
        if let idx = alarms.firstIndex(where: { $0.id == alarmID }) {
            let alarm = alarms[idx]
            let units = snoozeUnits ?? alarm.snoozeDuration
            if units > 0 {
                let snoozeSeconds = Double(units) * alarm.type.snoozeTimeUnit.seconds
                alarms[idx].snoozedUntil = Date().addingTimeInterval(snoozeSeconds)
                Storage.shared.alarms.value = alarms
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
        Observable.shared.currentAlarmLevel.value = nil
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
