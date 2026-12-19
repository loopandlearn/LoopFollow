// LoopFollow
// HubModeLimits.swift

import Contacts
import Foundation

/// In LoopFollow Hub mode the app sleeps, so a calendar event or a contact image
/// written by the app would go on showing an old reading. Neither is written by the
/// app in Hub mode; the settings are kept for when the app leaves it. A hub that
/// writes the contact images or the calendar event to iCloud (`HubClient.hubHandlesContact`,
/// `HubClient.hubHandlesCalendar`) keeps that part current. Once the app leaves Hub mode,
/// its first calendar write removes every event within 2 hours in the calendar, the
/// hub's included.
enum HubModeLimits {
    static let calendarNote = "Not available in LoopFollow Hub mode, where the app sleeps and would show old readings."
    static let contactNote = "Not available in LoopFollow Hub mode, where the app sleeps and would show old readings."

    /// The limits for one part (the calendar or the contact images), applied once each
    /// time the part becomes limited.
    struct Part {
        /// The part's limits have been applied since it last became limited.
        let applied: StorageValue<Bool>

        /// Records the step and answers whether the caller applies the limits now.
        func applyIfDue(limited: Bool, canApply: Bool) -> Bool {
            let next = HubModeLimits.step(limited: limited, applied: applied.value, canApply: canApply)
            if applied.value != next.applied { applied.value = next.applied }
            return next.apply
        }
    }

    static let calendar = Part(applied: StorageValue<Bool>(key: "hubModeLimitsApplied", defaultValue: false))
    static let contact = Part(applied: StorageValue<Bool>(key: "hubModeLimitsContactApplied", defaultValue: false))

    /// Whether to apply a part's limits now and whether they count as applied after. A part
    /// that cannot be applied yet is tried again; one that is no longer limited is applied
    /// again the next time it is.
    static func step(limited: Bool, applied: Bool, canApply: Bool) -> (apply: Bool, applied: Bool) {
        guard limited else { return (false, false) }
        guard !applied else { return (false, true) }
        return canApply ? (true, true) : (false, false)
    }

    /// The contact images are limited in Hub mode unless the hub writes them.
    static func contactLimited(hubMode: Bool, hubHandlesContact: Bool) -> Bool {
        hubMode && !hubHandlesContact
    }

    /// The calendar is limited in Hub mode unless the hub writes the event.
    static func calendarLimited(hubMode: Bool, hubHandlesCalendar: Bool) -> Bool {
        hubMode && !hubHandlesCalendar
    }

    /// LoopFollow may write the contact images.
    static var contactsAuthorized: Bool {
        CNContactStore.authorizationStatus(for: .contacts) == .authorized
    }

    /// Asks for Contacts access when the app is about to write the contact images and
    /// has never asked.
    static func requestContactAccessIfNeeded(completion: @escaping () -> Void = {}) {
        guard Storage.shared.contactEnabled.value,
              CNContactStore.authorizationStatus(for: .contacts) == .notDetermined
        else {
            completion()
            return
        }
        CNContactStore().requestAccess(for: .contacts) { granted, _ in
            LogManager.shared.log(category: .contact, message: "Contacts access \(granted ? "allowed" : "not allowed")")
            DispatchQueue.main.async(execute: completion)
        }
    }
}

extension MainViewController {
    /// Once each time a part becomes limited: removes the calendar's events, or sets the
    /// contact images to show no value.
    func applyHubModeLimits() {
        let hub = HubClient.shared

        let calendarLimited = HubModeLimits.calendarLimited(hubMode: hub.isHubMode, hubHandlesCalendar: hub.hubHandlesCalendar)
        if HubModeLimits.calendar.applyIfDue(limited: calendarLimited, canApply: true),
           Storage.shared.writeCalendarEvent.value, !Storage.shared.calendarIdentifier.value.isEmpty
        {
            store.requestCalendarAccess { granted, _ in
                guard granted else { return }
                self.removeCalendarEvents()
                LogManager.shared.log(category: .calendar, message: "Hub mode: calendar events removed")
            }
        }

        let contactLimited = HubModeLimits.contactLimited(hubMode: hub.isHubMode, hubHandlesContact: hub.hubHandlesContact)
        let canWrite = Storage.shared.contactEnabled.value && HubModeLimits.contactsAuthorized
        if HubModeLimits.contact.applyIfDue(limited: contactLimited, canApply: canWrite) {
            contactImageUpdater.updateContactImage(bgValue: "--", trend: "--", delta: "--", iob: "--", stale: true)
            LogManager.shared.log(category: .contact, message: "Hub mode: contact images show no value")
        }
    }
}
