// LoopFollow
// HubICloud.swift

import SwiftUI
import TipKit

/// What LoopFollow tells the user about LF Hub writing the contact images and the calendar
/// event to their iCloud, in plain words.
enum HubICloud {
    /// What the hub writes for this device, for the texts that name it.
    struct Parts: Equatable {
        var contact = true
        var calendar = false

        static let contactOnly = Parts()

        /// The parts the hub offers; the contact photo when it offers neither.
        static func offered(contact: Bool, calendar: Bool) -> Parts {
            Parts(contact: contact || !calendar, calendar: calendar)
        }

        var noun: String {
            switch (contact, calendar) {
            case (true, true): return "contact photo and calendar"
            case (false, true): return "calendar event"
            default: return "contact photo"
            }
        }

        var pronoun: String { contact && calendar ? "them" : "it" }
    }

    static func explanation(_ parts: Parts) -> String {
        let what = parts.contact && parts.calendar ? "a contact photo and a calendar event"
            : parts.calendar ? "a calendar event" : "a contact photo"
        return "LF Hub can put the latest glucose reading into \(what) in your iCloud, so your Apple Watch can show it while LoopFollow sleeps."
    }

    static let passwordExplanation = "To do this, the hub needs your Apple ID and an app-specific password. An app-specific password is a separate password you create at account.apple.com. It is not your normal Apple password. Use the Apple ID of this iPhone and its Apple Watch."

    static func access(_ parts: Parts) -> [String] {
        let use = parts.calendar
            ? "What LF Hub does with it: when you set this up, it reads your contact list once to find the LoopFollow contacts, and your list of calendars to find the one you picked. After that it only updates the photos of those contacts and one event in that calendar."
            : "What LF Hub does with it: when you set this up, it reads your contact list once to find the LoopFollow contacts. After that it only updates the photos of those contacts."
        return [
            "With this password, the hub can read and change your iCloud contacts and calendars, and can access your iCloud Mail (read, send and delete).",
            use + " If it finds several contacts with the same LoopFollow name, it keeps the newest and deletes the extra copies. It does not use your mail.",
            "The password is stored encrypted on the hub. The person who runs the hub could still get at it. Only continue if you trust them.",
            "You can stop this at any time: remove it here, and delete the app-specific password at account.apple.com.",
        ]
    }

    private static let alarmsCaveat = "This is not a replacement for alarms. Do not make treatment decisions based on the watch face alone. Check the time shown and confirm with your CGM app or meter. This is not medical advice; talk to your care team about how you use follower tools."

    /// Shown with the contact setting while the hub writes the contact images.
    static let caveat = """
    The photo shows the last reading the hub received and the time of that reading. It can be out of date, for example if the hub, your phone or the internet connection stops working. Your watch gets it through your iPhone, so it needs to be on and nearby.

    \(alarmsCaveat)
    """

    /// Shown with the calendar setting while the hub writes the calendar event.
    static let calendarCaveat = """
    The calendar event shows the last reading the hub received, at the time of that reading. It can be out of date, for example if the hub, your phone or the internet connection stops working. Your watch gets it through your iPhone, so it needs to be on and nearby.

    \(alarmsCaveat)
    """

    /// The caveat for what the hub writes.
    static func caveat(for parts: Parts) -> String {
        switch (parts.contact, parts.calendar) {
        case (true, true):
            return """
            The photo and the calendar event show the last reading the hub received and the time of that reading. They can be out of date, for example if the hub, your phone or the internet connection stops working. Your watch gets them through your iPhone, so it needs to be on and nearby.

            \(alarmsCaveat)
            """
        case (false, true): return calendarCaveat
        default: return caveat
        }
    }

    static let revokeReminder = "Also delete the app-specific password you made for LF Hub at account.apple.com, so it can no longer be used."

    static let accountURL = URL(string: "https://account.apple.com")!

    /// Seen counts of the contact copies the hub removed, by contact type, so each
    /// removal is told once.
    static let removedDuplicatesSeen = StorageValue<[String: Int]>(key: "hubICloudRemovedDuplicatesSeen", defaultValue: [:])

    /// The contact name for a type the hub reports.
    static func contactName(_ type: String) -> String {
        ContactType(rawValue: type)?.contactName() ?? "\(Bundle.main.displayName) - \(type)"
    }

    /// The status in a few words.
    static func statusTitle(configured: Bool, status: String?) -> String {
        guard configured else { return "Not set up" }
        switch status {
        case "ok": return "Working"
        case "pending": return "Waiting for the first update"
        case "unauthorized": return "Password not accepted"
        case "throttled": return "Paused by iCloud"
        case "unreachable": return "Can't reach iCloud"
        case "needsPassword": return "Enter the password again"
        case "noTimeZone": return "Waiting for this phone"
        default: return "Unknown"
        }
    }

    /// What the status means for the watch face and what to do; nil while all is well.
    static func statusDetail(_ status: String?, parts: Parts = .contactOnly) -> String? {
        let shown = parts.calendar ? "the value on your watch" : "the photo on your watch"
        switch status {
        case "pending":
            return "LF Hub updates the \(parts.noun) with the next reading."
        case "unauthorized":
            let photo = "The hub could not clear the contact photo, so the value it shows on your watch is old; check the time shown next to it."
            let event = "The calendar event disappears from your watch within about 12 minutes."
            let effects = [parts.contact ? photo : nil, parts.calendar ? event : nil].compactMap { $0 }
            return "Apple no longer accepts the app-specific password. The hub has stopped updating your \(parts.noun). "
                + effects.joined(separator: " ")
                + " This also happens when you change your Apple Account password. Create a new app-specific password and enter it here."
        case "throttled":
            return "iCloud asked LF Hub to slow down. It tries again shortly. Until then, \(shown) can be out of date."
        case "unreachable":
            return "LF Hub cannot reach iCloud right now and keeps trying. Until then, \(shown) can be out of date."
        case "needsPassword":
            return "LF Hub can no longer read the password it saved. Enter your Apple ID and an app-specific password again."
        case "noTimeZone":
            return "LF Hub is waiting for this phone's time zone. Open LoopFollow while the phone is online."
        default:
            return nil
        }
    }

    /// The status needs the user: the hub has stopped writing until they act.
    static func statusNeedsUser(_ status: String?) -> Bool {
        status.map(HubClient.icloudStoppedStatuses.contains) ?? false
    }

    /// iCloud has been unreachable or slowing the hub down this long before it shows as a problem.
    static let lastingFailure: TimeInterval = 15 * 60

    /// The status is a problem to show: the hub has stopped writing, or has not written
    /// for `lastingFailure`.
    static func statusIsProblem(_ status: String?, failingSince: Date?, now: Date) -> Bool {
        if statusNeedsUser(status) { return true }
        guard status == "throttled" || status == "unreachable", let failingSince else { return false }
        return now.timeIntervalSince(failingSince) >= lastingFailure
    }

    /// What the status means as a problem, for `statusIsProblem`.
    static func problemDetail(_ status: String?, parts: Parts = .contactOnly) -> String? {
        guard let detail = statusDetail(status, parts: parts) else { return nil }
        if statusNeedsUser(status) { return detail }
        return "LF Hub has not updated the \(parts.noun) for more than 15 minutes. " + detail
    }

    /// Why the hub does not update the photo even with iCloud set up: the contact setting
    /// is off, or the app is not in Hub mode. Nil when neither.
    static func inactiveNote(hubMode: Bool, contactEnabled: Bool) -> String? {
        if !contactEnabled {
            return "Contact BG Updates is off. Turn it on under Settings → Contact to let LF Hub update the photo."
        }
        if !hubMode {
            return "LF Hub updates the photo only while Background Refresh uses LF Hub. Until then, LoopFollow updates it itself while it runs."
        }
        return nil
    }

    /// Why the hub does not update the calendar event even with iCloud set up: Save BG to
    /// Calendar is off, no iCloud calendar is picked, or the app is not in Hub mode. Nil
    /// when none of these.
    static func calendarInactiveNote(hubMode: Bool, writeCalendarEvent: Bool, selected: CalendarChoice?) -> String? {
        if !writeCalendarEvent {
            return "Save BG to Calendar is off. Turn it on under Settings → Calendar to let LF Hub update the calendar event."
        }
        guard let selected else {
            return "No calendar is picked. Pick an iCloud calendar under Settings → Calendar."
        }
        if !selected.isICloud { return HubCalendar.notICloudNotice }
        if !hubMode {
            return "LF Hub updates the calendar event only while Background Refresh uses LF Hub. Until then, LoopFollow updates it itself while it runs."
        }
        return nil
    }

    /// What a contact's state means; nil while the contact is written.
    static func cardDetail(_ card: HubClient.ICloudStatus.Card) -> String? {
        let name = contactName(card.type)
        switch card.state {
        case "ok": return nil
        case "created": return "LF Hub created the contact \"\(name)\" in iCloud. Add it to your watch face."
        case "ambiguous":
            return "LF Hub found several contacts named \"\(name)\" that it will not delete, because they contain more than a name and a photo. Open Contacts on your iPhone and leave only one contact with that name."
        case "missing":
            return "LF Hub created the contact \"\(name)\", but it was deleted again. LF Hub does not create it again until you change the contact settings."
        case "noName":
            return "LF Hub does not know the name of the contact \"\(name)\" yet. Open LoopFollow while the phone is online."
        case "error":
            return "iCloud did not accept the update of the contact \"\(name)\". LF Hub tries again later."
        default: return nil
        }
    }

    /// The hub does not write this contact until the user acts or the app sends its settings.
    /// A refused write (`error`) is tried again by the hub and does not count.
    static func cardNeedsUser(_ card: HubClient.ICloudStatus.Card) -> Bool {
        ["ambiguous", "missing", "noName"].contains(card.state)
    }

    /// What is wrong with the hub's iCloud writing that the user should see: the status,
    /// then each contact that is not written; empty while all is well.
    static func problems(_ status: HubClient.ICloudStatus, now: Date = Date(), parts: Parts = .contactOnly) -> [String] {
        guard status.configured else { return [] }
        var problems: [String] = []
        if statusIsProblem(status.status, failingSince: status.failingSince, now: now),
           let detail = problemDetail(status.status, parts: parts)
        {
            problems.append(detail)
        }
        for card in status.contact?.cards ?? [] where cardNeedsUser(card) {
            if let detail = cardDetail(card) { problems.append(detail) }
        }
        return problems
    }

    /// The contact types whose removed copies grew since last seen, and the counts to
    /// remember. The hub counts again from zero when the credentials are set again, so a
    /// lower count is remembered as it is.
    static func newlyRemovedDuplicates(_ cards: [HubClient.ICloudStatus.Card], seen: [String: Int])
        -> (types: [String], seen: [String: Int])
    {
        var remembered = seen
        var types: [String] = []
        for card in cards {
            if card.removedDuplicates > seen[card.type, default: 0] { types.append(card.type) }
            remembered[card.type] = card.removedDuplicates
        }
        return (types, remembered)
    }

    /// The one-time notice after the hub removed copies of these contacts.
    static func removedDuplicatesNotice(_ types: [String]) -> String {
        types.map { type in
            "LF Hub found extra copies of the contact \"\(contactName(type))\" and removed them."
        }.joined(separator: " ")
            + " If the glucose value on your watch face has disappeared, add the contact to the watch face again."
    }
}

/// Points to the guide for creating an app-specific password, until the user has
/// given LF Hub one.
struct AppPasswordTip: Tip {
    static let guideAction = "guide"

    var title: Text { Text("Need an app-specific password?") }
    var message: Text? { Text("You create it at account.apple.com. It is not your normal Apple password.") }
    var image: Image? { Image(systemName: "key") }
    var actions: [Action] { [Action(id: Self.guideAction, title: "Show Me How")] }
}

/// The steps to create an app-specific password for LF Hub.
struct AppPasswordGuideView: View {
    private static let steps = [
        "Open account.apple.com and sign in with your own Apple Account.",
        "Go to Sign-In and Security, then App-Specific Passwords.",
        "Select Generate an app-specific password and name it \"LF Hub\". Apple shows the password only once.",
        "Type the password into LoopFollow. You do not need to save it anywhere else.",
    ]

    var body: some View {
        Form {
            Section(footer: Text("Your Apple Account needs two-factor authentication for this.")) {
                ForEach(Array(Self.steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\(index + 1).").font(.body.monospacedDigit()).foregroundColor(.secondary)
                        Text(step)
                    }
                    .padding(.vertical, 2)
                }
            }
            Section {
                Link(destination: HubICloud.accountURL) {
                    Label("Open account.apple.com", systemImage: "safari")
                }
            }
        }
        .preferredColorScheme(Storage.shared.appearanceMode.value.colorScheme)
        .navigationTitle("Create an App-Specific Password")
        .navigationBarTitleDisplayMode(.inline)
    }
}
