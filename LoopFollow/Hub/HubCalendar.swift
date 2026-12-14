// LoopFollow
// HubCalendar.swift

import EventKit
import Foundation

/// A calendar as the calendar picker and LF Hub see it.
struct CalendarChoice: Equatable {
    let id: String
    let title: String
    /// The account the calendar is in, as Calendar shows it.
    let sourceTitle: String
    /// "icloud" or "other"; see `HubCalendar.source`.
    let source: String
    let writable: Bool

    var isICloud: Bool { source == HubCalendar.icloudSource }

    init(id: String, title: String, sourceTitle: String, source: String, writable: Bool) {
        self.id = id
        self.title = title
        self.sourceTitle = sourceTitle
        self.source = source
        self.writable = writable
    }

    init(_ calendar: EKCalendar) {
        let source: EKSource? = calendar.source
        self.init(id: calendar.calendarIdentifier, title: calendar.title, sourceTitle: source?.title ?? "",
                  source: HubCalendar.source(type: source?.sourceType, title: source?.title),
                  writable: calendar.allowsContentModifications)
    }
}

/// The calendar LF Hub writes to: the one picked in LoopFollow, found by its title in the
/// iCloud account the hub holds.
enum HubCalendar {
    static let icloudSource = "icloud"

    /// "icloud" for a calendar in iCloud, "other" for any other account.
    static func source(type: EKSourceType?, title: String?) -> String {
        type == .calDAV && title == "iCloud" ? icloudSource : "other"
    }

    /// The calendars the picker offers: those LoopFollow can write to, and the saved
    /// choice as it is, sorted by title and then by account.
    static func pickerChoices(_ calendars: [CalendarChoice], selected: String) -> [CalendarChoice] {
        calendars
            .filter { $0.writable || $0.id == selected }
            .sorted {
                let byTitle = $0.title.localizedCaseInsensitiveCompare($1.title)
                if byTitle != .orderedSame { return byTitle == .orderedAscending }
                return $0.sourceTitle.localizedCaseInsensitiveCompare($1.sourceTitle) == .orderedAscending
            }
    }

    /// What the picker says about a calendar besides its title and account; nil for none.
    static func pickerNote(_ choice: CalendarChoice) -> String? {
        if !choice.writable { return "Read-only: LoopFollow can't write to it" }
        if !choice.isICloud { return notWithHub }
        return nil
    }

    static let notWithHub = "Doesn't work with LF Hub"

    /// LoopFollow may read the calendars.
    static var authorized: Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    private static let store = EKEventStore()

    /// The picked calendar; nil when none is picked, it does not exist, or LoopFollow
    /// may not read the calendars.
    static func selected(identifier: String = Storage.shared.calendarIdentifier.value) -> CalendarChoice? {
        guard !identifier.isEmpty, authorized, let calendar = store.calendar(withIdentifier: identifier) else { return nil }
        return CalendarChoice(calendar)
    }

    /// The picked calendar for the hub's client settings. Its title goes only to a hub that
    /// writes the calendar event, and only for an iCloud calendar; any other pick is "other"
    /// without a title. Empty when none is picked.
    static func clientSettings(_ selected: CalendarChoice?, offersCalendar: Bool) -> [String: Any] {
        guard let selected else { return [:] }
        guard offersCalendar, selected.isICloud else { return ["calendarSource": "other"] }
        return ["calendarTitle": selected.title, "calendarSource": icloudSource]
    }

    /// The hub writes the calendar event: in Hub mode, with Save BG to Calendar on and an
    /// iCloud calendar picked.
    static func hubWrites(hubMode: Bool, writeCalendarEvent: Bool, selected: CalendarChoice?) -> Bool {
        hubMode && writeCalendarEvent && selected?.isICloud == true
    }

    /// Variables LF Hub leaves empty: it writes once per reading and does not know the
    /// loop status or the override percentage.
    static let emptyInHubMode: Set<String> = ["%MINAGO%", "%LOOP%", "%OVERRIDE%"]

    static let notICloudNotice = "This calendar is not in iCloud, so LF Hub cannot write to it. Pick an iCloud calendar to see readings while LoopFollow sleeps."

    static let noCalendarNotice = "No calendar is picked. Pick an iCloud calendar under Settings → Calendar."

    static let offNotice = "LF Hub is not writing the calendar event. It starts once it has this phone's settings. If this stays, open LoopFollow while the phone is online."

    /// What the hub's calendar state means and what to do; nil while all is well or the
    /// hub is not set to write the calendar.
    static func stateDetail(_ state: String?, title: String?) -> String? {
        let name = title.map { "\"\($0)\"" } ?? "with the name you picked"
        switch state {
        case "notFound":
            return "LF Hub could not find an iCloud calendar named \(name) for the Apple ID you entered. Check that the calendar is in the same iCloud account."
        case "ambiguous":
            return "LF Hub found more than one iCloud calendar named \(name), so it does not know which one to write to. Rename one of them in Calendar."
        case "notICloud":
            return notICloudNotice
        case "error":
            return "LF Hub could not update the calendar event. It tries again later."
        default:
            return nil
        }
    }

    /// Hub states that keep the event from being written until the user or the app acts.
    /// A failed write (`error`) is tried again by the hub and does not count.
    static let problemStates: Set<String> = ["notFound", "ambiguous", "notICloud"]

    /// The calendar state in a few words.
    static func stateTitle(_ state: String?) -> String {
        switch state {
        case "ok": return "Working"
        case "off": return "Not updating"
        case "notFound": return "Calendar not found"
        case "ambiguous": return "Several calendars with this name"
        case "notICloud": return "Not an iCloud calendar"
        case "error": return "Update failed, trying again"
        default: return "Waiting for the first update"
        }
    }

    /// What keeps the hub from writing the calendar that the user should see, with Save BG
    /// to Calendar on: no calendar or one outside iCloud picked, the hub not finding it, or,
    /// in Hub mode, the hub not writing it. Nil while all is well.
    static func problem(writing: Bool, hubMode: Bool, selected: CalendarChoice?, state: String?) -> String? {
        guard writing else { return nil }
        guard let selected else { return noCalendarNotice }
        if !selected.isICloud { return notICloudNotice }
        if hubMode, state == "off" { return offNotice }
        guard let state, problemStates.contains(state) else { return nil }
        return stateDetail(state, title: selected.title)
    }
}
