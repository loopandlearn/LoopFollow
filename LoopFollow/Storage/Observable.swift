// LoopFollow
// Observable.swift

import Foundation
import HealthKit
import SwiftUI

/*
 Observable in memory storage
 */

class Observable {
    static let shared = Observable()

    var tempTarget = ObservableValue<HKQuantity?>(default: nil)
    var override = ObservableValue<String?>(default: nil)

    /// End of the active override as Unix epoch seconds; nil = no override or indefinite.
    var overrideEndAt = ObservableValue<TimeInterval?>(default: nil)
    /// Insulin needs of the active override as a percentage; nil = none or 100 %.
    var overridePercent = ObservableValue<Int?>(default: nil)
    /// Target range of the active override in mg/dL; nil = none or not set.
    var overrideRangeLowMgdl = ObservableValue<Double?>(default: nil)
    var overrideRangeHighMgdl = ObservableValue<Double?>(default: nil)
    /// End of the active temp target as Unix epoch seconds; nil = no active temp target.
    var tempTargetEndAt = ObservableValue<TimeInterval?>(default: nil)

    var minAgoText = ObservableValue<String>(default: "?? min ago")
    var bgText = ObservableValue<String>(default: "BG")
    var bg = ObservableValue<Int?>(default: nil)
    var bgStale = ObservableValue<Bool>(default: true)
    var bgTextColor = ObservableValue<Color>(default: .primary)
    var directionText = ObservableValue<String>(default: "-")
    var deltaText = ObservableValue<String>(default: "+0")
    var iobText = ObservableValue<String>(default: "--")

    var serverText = ObservableValue<String>(default: "Server")
    var loopStatusText = ObservableValue<String>(default: "")
    var loopStatusColor = ObservableValue<Color>(default: .primary)
    var predictionText = ObservableValue<String>(default: "")
    var predictionColor = ObservableValue<Color>(default: .purple)

    var currentAlarm = ObservableValue<UUID?>(default: nil)
    /// Replaces the current alarm's name on screen when the firing needs its
    /// own wording (e.g. an end alarm's early warning); nil shows the name.
    var currentAlarmTitleOverride = ObservableValue<String?>(default: nil)
    var alarmSoundPlaying = ObservableValue<Bool>(default: false)

    var debug = ObservableValue<Bool>(default: false)

    var chartSettingsChanged = ObservableValue<Bool>(default: false)

    var alertLastLoopTime = ObservableValue<TimeInterval?>(default: nil)
    var previousAlertLastLoopTime = ObservableValue<TimeInterval?>(default: nil)
    /// The planned span of Trio's newest uploaded temp basal, see `LastLoopTime.trioRunningTemp`.
    var trioRunningTemp = ObservableValue<ClosedRange<TimeInterval>?>(default: nil)
    /// Trio's newest determination that kept the running temp basal, see `LastLoopTime.trioIdleCycle`.
    var trioIdleCycle = ObservableValue<TimeInterval?>(default: nil)
    /// Trio's newest enacted determination, see `LastLoopTime.trioEnactedTime`.
    var trioEnactedTime = ObservableValue<TimeInterval?>(default: nil)
    /// Trio's newest determination that asked for a temp basal, see `LastLoopTime.trioTempRequest`.
    var trioTempRequest = ObservableValue<TimeInterval?>(default: nil)
    var deviceRecBolus = ObservableValue<Double?>(default: nil)
    /// When the loop cycle behind `deviceRecBolus` ran. Unlike `alertLastLoopTime`,
    /// a failed cycle, which keeps the previous recommendation, does not move it.
    var deviceRecBolusAt = ObservableValue<TimeInterval?>(default: nil)
    var deviceBatteryLevel = ObservableValue<Double?>(default: nil)
    var deviceBatteryIsCharging = ObservableValue<Bool?>(default: nil)
    var pumpBatteryLevel = ObservableValue<Double?>(default: nil)
    var dbSizePercentage = ObservableValue<Double?>(default: nil)
    var enactedOrSuggested = ObservableValue<TimeInterval?>(default: nil)

    var lastSentTOTP = ObservableValue<String?>(default: nil)

    /// Greatest Nightscout `_id` in the latest treatments download; nil until one has loaded.
    var treatmentsKnownThroughID = ObservableValue<String?>(default: nil)

    var loopFollowDeviceToken = ObservableValue<String>(default: "")

    /// Saved profiles from the latest Loop or Trio profile upload; nil until one is loaded.
    var therapyProfiles = ObservableValue<TherapyProfileSet?>(default: nil)

    var isNotLooping = ObservableValue<Bool>(default: false)

    /// CGM state reported after the newest reading; nil while readings flow.
    var cgmSensorState = ObservableValue<CGMSensorState?>(default: nil)

    /// Selected tab index used by SwiftUI TabView — set from MainViewController to switch tabs
    var selectedTabIndex = ObservableValue<Int>(default: 0)

    /// Currently visible app-wide banner (nil = hidden). Managed by BannerManager.
    var activeBanner = ObservableValue<BannerMessage?>(default: nil)

    /// True while the onboarding cover is on screen; AlarmManager doesn't act
    /// on alarms while set. In-memory, so background launches are unaffected.
    var isOnboardingActive = ObservableValue<Bool>(default: false)

    private init() {}
}
