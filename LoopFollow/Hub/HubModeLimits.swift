// LoopFollow
// HubModeLimits.swift

import Foundation

/// In LoopFollow Hub mode the app sleeps, so a calendar event or a contact image
/// written by the app would go on showing an old reading. Neither is written in
/// Hub mode; the settings are kept for when the app leaves it.
enum HubModeLimits {
    static let calendarNote = "Not available in LoopFollow Hub mode, where the app sleeps and would show old readings."
    static let contactNote = "Not available in LoopFollow Hub mode, where the app sleeps and would show old readings."
    static let contactByHubNote = "In LoopFollow Hub mode the contact is redrawn with the hub's \"Latest BG\" notification at each new reading, so Persistent Notification (General settings) has to be on."

    /// In Hub mode the notification service extension redraws the contact images with the
    /// hub's "Latest BG" push, when the hub sends the values for it and the notification is on.
    static var contactDrawnByHub: Bool {
        HubClient.shared.isHubMode && HubClient.shared.offers("contactImage")
            && Storage.shared.contactEnabled.value && Storage.shared.persistentNotification.value
    }

    /// Shares the contact settings with the notification service extension while the hub draws
    /// the contact images, and withdraws them otherwise.
    static func shareContactConfig() {
        guard contactDrawnByHub else {
            HubContactImage.share(nil)
            return
        }
        let thresholds = UnitSettingsStore.shared.effectiveThresholds()
        HubContactImage.share(HubContactImage.Config(
            displayName: Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "LoopFollow",
            backgroundColor: Storage.shared.contactBackgroundColor.value,
            textColor: Storage.shared.contactTextColor.value,
            dynamicColor: Storage.shared.contactColorMode.value == .dynamic,
            lowMgdl: thresholds.low,
            highMgdl: thresholds.high,
            mmol: UnitSettingsStore.shared.glucoseUnit == .mmolL,
            trend: Storage.shared.contactTrend.value,
            trendTarget: Storage.shared.contactTrendTarget.value,
            delta: Storage.shared.contactDelta.value,
            deltaTarget: Storage.shared.contactDeltaTarget.value,
            iob: Storage.shared.contactIOB.value,
            iobTarget: Storage.shared.contactIOBTarget.value,
            showTime: Storage.shared.contactShowTime.value
        ))
    }

    /// Hub mode was entered and its limits have been applied.
    static let applied = StorageValue<Bool>(key: "hubModeLimitsApplied", defaultValue: false)
}

extension MainViewController {
    /// Once per stay in Hub mode: removes the calendar's events and sets the contact
    /// images to show no value.
    func applyHubModeLimits() {
        HubModeLimits.shareContactConfig()
        guard HubClient.shared.isHubMode else {
            HubModeLimits.applied.value = false
            return
        }
        guard !HubModeLimits.applied.value else { return }
        HubModeLimits.applied.value = true

        if Storage.shared.writeCalendarEvent.value, !Storage.shared.calendarIdentifier.value.isEmpty {
            store.requestCalendarAccess { granted, _ in
                guard granted else { return }
                self.removeCalendarEvents()
                LogManager.shared.log(category: .calendar, message: "Hub mode: calendar events removed")
            }
        }
        if Storage.shared.contactEnabled.value, !HubModeLimits.contactDrawnByHub {
            contactImageUpdater.updateContactImage(bgValue: "--", trend: "--", delta: "--", iob: "--", stale: true)
            LogManager.shared.log(category: .contact, message: "Hub mode: contact images show no value")
        }
    }
}
