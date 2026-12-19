// LoopFollow
// HubCalendarTests.swift

import EventKit
import Foundation
@testable import LoopFollow
import Testing

struct HubCalendarContractTests {
    private func settings(hubMode: Bool, calendar: Bool, offersCalendar: Bool,
                          offersContact: Bool = false) -> [String: Any]
    {
        HubClient.hubSettings(hubMode: hubMode, badge: true, liveActivity: true, contact: true,
                              offersContact: offersContact, calendar: calendar, offersCalendar: offersCalendar,
                              unit: "mgdl", appVersion: "9.0.3")
    }

    @Test("the app reports that it takes the calendar event from the hub")
    func reportsFeature() {
        #expect(HubClient.features.contains("icloudCalendar"))
        #expect(HubClient.icloudCalendarFeature == "icloudCalendar")
        #expect(HubClient.features.contains("icloudContact"))
    }

    @Test("a hub without the iCloud calendar event never gets the calendar setting")
    func calendarNotSentToOlderHub() {
        for hubMode in [false, true] {
            for calendar in [false, true] {
                #expect(settings(hubMode: hubMode, calendar: calendar, offersCalendar: false)["calendar"] == nil)
                #expect(settings(hubMode: hubMode, calendar: calendar, offersCalendar: false, offersContact: true)["calendar"] == nil)
            }
        }
        #expect(settings(hubMode: true, calendar: true, offersCalendar: true)["contact"] == nil)
    }

    @Test("a hub with the iCloud calendar event writes it only in Hub mode with an iCloud calendar")
    func calendarFollowsHubMode() {
        #expect(settings(hubMode: true, calendar: true, offersCalendar: true)["calendar"] as? Bool == true)
        #expect(settings(hubMode: true, calendar: false, offersCalendar: true)["calendar"] as? Bool == false)
        #expect(settings(hubMode: false, calendar: true, offersCalendar: true)["calendar"] as? Bool == false)
    }

    @Test("the hub writes the calendar event only with Save BG to Calendar on and an iCloud calendar picked")
    func hubWrites() {
        let icloud = CalendarChoice(id: "1", title: "Follow", sourceTitle: "iCloud", source: "icloud", writable: true)
        let google = CalendarChoice(id: "2", title: "Follow", sourceTitle: "Google", source: "other", writable: true)
        #expect(HubCalendar.hubWrites(hubMode: true, writeCalendarEvent: true, selected: icloud))
        #expect(!HubCalendar.hubWrites(hubMode: true, writeCalendarEvent: true, selected: google))
        #expect(!HubCalendar.hubWrites(hubMode: true, writeCalendarEvent: true, selected: nil))
        #expect(!HubCalendar.hubWrites(hubMode: true, writeCalendarEvent: false, selected: icloud))
        #expect(!HubCalendar.hubWrites(hubMode: false, writeCalendarEvent: true, selected: icloud))
    }

    @Test("a settings call the hub refuses names the iCloud key to leave out")
    func refusedKey() {
        let both: [String: Any] = ["alarms": true, "contact": true, "calendar": false]
        #expect(HubClient.refusedSettingKey(body: both, detail: "unknown setting 'calendar'") == "calendar")
        #expect(HubClient.refusedSettingKey(body: both, detail: "unknown setting 'contact'") == "contact")
        #expect(HubClient.refusedSettingKey(body: ["alarms": true], detail: "unknown setting 'calendar'") == nil)
        #expect(HubClient.refusedSettingKey(body: both, detail: "unknown setting 'alarms'") == nil)
    }

    @Test("an iCloud calendar is a CalDAV calendar in the account named iCloud; any other is other")
    func sourceMapping() {
        #expect(HubCalendar.source(type: .calDAV, title: "iCloud") == "icloud")
        #expect(HubCalendar.source(type: .calDAV, title: "Google") == "other")
        #expect(HubCalendar.source(type: .calDAV, title: "icloud") == "other")
        #expect(HubCalendar.source(type: .exchange, title: "iCloud") == "other")
        #expect(HubCalendar.source(type: .local, title: "iCloud") == "other")
        #expect(HubCalendar.source(type: .subscribed, title: "iCloud") == "other")
        #expect(HubCalendar.source(type: nil, title: nil) == "other")
    }

    @Test("an iCloud calendar's title goes only to a hub that writes the event; any other pick is only \"other\"")
    func clientSettings() {
        let follow = CalendarChoice(id: "local-id", title: "Follow", sourceTitle: "iCloud", source: "icloud", writable: true)
        let work = CalendarChoice(id: "work-id", title: "Work", sourceTitle: "Jane's Exchange", source: "other", writable: true)
        let sent = HubCalendar.clientSettings(follow, offersCalendar: true)
        #expect(sent["calendarTitle"] as? String == "Follow")
        #expect(sent["calendarSource"] as? String == "icloud")
        #expect(Set(sent.keys) == ["calendarTitle", "calendarSource"])
        let other = HubCalendar.clientSettings(work, offersCalendar: true)
        #expect(Set(other.keys) == ["calendarSource"])
        #expect(other["calendarSource"] as? String == "other")
        let older = HubCalendar.clientSettings(follow, offersCalendar: false)
        #expect(Set(older.keys) == ["calendarSource"])
        #expect(older["calendarTitle"] == nil)
        #expect(HubCalendar.clientSettings(nil, offersCalendar: true).isEmpty)
        #expect(HubClient.currentClientSettings()["calendarSourceTitle"] == nil)
        #expect(HubCalendar.selected(identifier: "").map { _ in true } == nil)
    }

    @Test("the minus sign sent to the hub is the one the app's numbers carry")
    func minusSign() {
        let formatted = Localizer.toDisplayUnits("-18")
        #expect(formatted.hasPrefix(HubClient.minusSign()))
        #expect(HubClient.currentClientSettings()["minusSign"] as? String == HubClient.minusSign())
        #expect(HubClient.minusSign(locale: Locale(identifier: "sv_SE")) == "\u{2212}")
        #expect(HubClient.minusSign(locale: Locale(identifier: "en_US")) == "-")
    }

    @Test("the calendar text goes to the hub as client settings; the local calendar id does not")
    func calendarClientSettingKeys() {
        let keys = Set(HubClient.clientSettingKeys)
        #expect(keys.contains("watchLine1"))
        #expect(keys.contains("watchLine2"))
        #expect(!keys.contains("calendarIdentifier"))
        #expect(!keys.contains("writeCalendarEvent"))
        #expect(HubClient.currentClientSettings()["calendarIdentifier"] == nil)
    }

    @Test("the iCloud status decodes with the calendar state, without it, and with it null")
    func icloudStatusDecoding() throws {
        func decode(_ json: String) throws -> HubClient.ICloudStatus {
            try HubClient.decoder.decode(HubClient.ICloudStatus.self, from: Data(json.utf8))
        }
        let with = try decode(#"{"configured":true,"status":"ok","contact":null,"calendar":{"state":"notFound","matches":0}}"#)
        #expect(with.calendar == HubClient.ICloudStatus.CalendarStatus(state: "notFound", matches: 0))
        #expect(try decode(#"{"configured":true,"status":"ok","contact":null,"calendar":null}"#).calendar == nil)
        #expect(try decode(#"{"configured":true,"status":"ok"}"#).calendar == nil)
        #expect(try decode(#"{"configured":true,"status":"ok","calendar":{"state":"somethingNew","matches":2}}"#)
            .calendar?.state == "somethingNew")
    }

    @Test("the hub's settings carry whether it writes the calendar event")
    func settingsDecodeCalendar() throws {
        #expect(try JSONDecoder().decode(HubClient.Status.Settings.self, from: Data(#"{"alarms":true,"calendar":true}"#.utf8))
            .calendar == true)
        #expect(try JSONDecoder().decode(HubClient.Status.Settings.self, from: Data(#"{"alarms":true}"#.utf8)).calendar == nil)
    }

    @Test("a phone that replaces a device keeps Save BG to Calendar on when the hub wrote the event")
    func replaceKeepsCalendar() {
        #expect(HubClient.adoptsCalendar(.replaced, hubCalendar: true))
        #expect(!HubClient.adoptsCalendar(.replaced, hubCalendar: false))
        #expect(!HubClient.adoptsCalendar(.replaced, hubCalendar: nil))
        #expect(!HubClient.adoptsCalendar(.copied, hubCalendar: true))
        #expect(!HubClient.adoptsCalendar(.none, hubCalendar: true))
    }
}

struct CalendarPickerTests {
    private func choice(_ id: String, _ title: String, account: String = "iCloud", source: String = "icloud",
                        writable: Bool = true) -> CalendarChoice
    {
        CalendarChoice(id: id, title: title, sourceTitle: account, source: source, writable: writable)
    }

    @Test("the picker lists calendars LoopFollow can write to, from every account")
    func writableOnly() {
        let calendars = [
            choice("1", "Follow"),
            choice("2", "Holidays", account: "Subscribed Calendars", source: "other", writable: false),
            choice("3", "Work", account: "Exchange", source: "other"),
            choice("4", "Birthdays", account: "Other", source: "other", writable: false),
            choice("5", "Family", account: "Gmail", source: "other"),
        ]
        #expect(HubCalendar.pickerChoices(calendars, selected: "").map(\.id) == ["5", "1", "3"])
    }

    @Test("a saved read-only calendar stays in the list as it is")
    func savedReadOnlyKept() {
        let calendars = [choice("1", "Follow"), choice("2", "Holidays", source: "other", writable: false)]
        let choices = HubCalendar.pickerChoices(calendars, selected: "2")
        #expect(choices.map(\.id) == ["1", "2"])
        #expect(HubCalendar.pickerNote(choices[1]) != nil)
    }

    @Test("calendars with the same title sort by account")
    func sameTitle() {
        let calendars = [choice("1", "Follow", account: "iCloud"), choice("2", "follow", account: "Gmail", source: "other")]
        #expect(HubCalendar.pickerChoices(calendars, selected: "").map(\.id) == ["2", "1"])
    }

    @Test("calendars outside iCloud are marked as not working with LF Hub; iCloud calendars are not marked")
    func marks() {
        #expect(HubCalendar.pickerNote(choice("1", "Follow")) == nil)
        #expect(HubCalendar.pickerNote(choice("2", "Work", account: "Exchange", source: "other")) == "Doesn't work with LF Hub")
        #expect(HubCalendar.pickerNote(choice("3", "Holidays", writable: false))?.contains("Read-only") == true)
    }
}

struct HubCalendarStatusTests {
    private let icloud = CalendarChoice(id: "1", title: "Follow", sourceTitle: "iCloud", source: "icloud", writable: true)
    private let google = CalendarChoice(id: "2", title: "Follow", sourceTitle: "Gmail", source: "other", writable: true)

    @Test("a calendar outside iCloud is a problem from the app's own pick, whatever the hub says")
    func notICloudLocally() {
        for state in [nil, "off", "ok", "notICloud"] {
            #expect(HubCalendar.problem(writing: true, hubMode: true, selected: google, state: state) == HubCalendar.notICloudNotice)
        }
        #expect(HubCalendar.problem(writing: false, hubMode: true, selected: google, state: "off") == nil)
    }

    @Test("the hub not finding the calendar, or finding several, is told with the calendar's title")
    func hubStates() {
        let notFound = HubCalendar.problem(writing: true, hubMode: true, selected: icloud, state: "notFound")
        #expect(notFound?.contains("\"Follow\"") == true)
        #expect(notFound?.contains("could not find") == true)
        #expect(HubCalendar.problem(writing: true, hubMode: true, selected: icloud, state: "ambiguous")?.contains("more than one") == true)
        #expect(HubCalendar.problem(writing: true, hubMode: true, selected: icloud, state: "notICloud") == HubCalendar.notICloudNotice)
        for state in [nil, "ok", "error", "somethingNew"] {
            #expect(HubCalendar.problem(writing: true, hubMode: true, selected: icloud, state: state) == nil, "\(state ?? "nil")")
        }
    }

    @Test("with Save BG to Calendar on, no calendar picked, or the hub not writing in Hub mode, is a problem")
    func notWriting() {
        #expect(HubCalendar.problem(writing: true, hubMode: true, selected: nil, state: "off") == HubCalendar.noCalendarNotice)
        #expect(HubCalendar.problem(writing: true, hubMode: false, selected: nil, state: nil) == HubCalendar.noCalendarNotice)
        #expect(HubCalendar.problem(writing: true, hubMode: true, selected: icloud, state: "off") == HubCalendar.offNotice)
        #expect(HubCalendar.problem(writing: true, hubMode: false, selected: icloud, state: "off") == nil)
        #expect(HubCalendar.problem(writing: false, hubMode: true, selected: nil, state: "off") == nil)
    }

    @Test("a failed write is told as information, and the hub tries again")
    func failedWrite() {
        #expect(HubCalendar.stateDetail("error", title: "Follow")?.contains("tries again") == true)
        #expect(HubCalendar.stateTitle("error") != HubCalendar.stateTitle(nil))
        #expect(!HubCalendar.problemStates.contains("error"))
    }

    @Test("with iCloud set up, the page says why the hub is not updating the calendar")
    func inactiveNote() {
        #expect(HubICloud.calendarInactiveNote(hubMode: true, writeCalendarEvent: true, selected: icloud) == nil)
        #expect(HubICloud.calendarInactiveNote(hubMode: true, writeCalendarEvent: false, selected: icloud)?
            .contains("Save BG to Calendar") == true)
        #expect(HubICloud.calendarInactiveNote(hubMode: true, writeCalendarEvent: true, selected: nil) != nil)
        #expect(HubICloud.calendarInactiveNote(hubMode: true, writeCalendarEvent: true, selected: google)
            == HubCalendar.notICloudNotice)
        #expect(HubICloud.calendarInactiveNote(hubMode: false, writeCalendarEvent: true, selected: icloud)?
            .contains("Background Refresh") == true)
    }

    @Test("the texts name what the hub writes, and the safety caveat stays")
    func texts() {
        let both = HubICloud.Parts(contact: true, calendar: true)
        #expect(HubICloud.explanation(both).contains("a contact photo and a calendar event"))
        #expect(HubICloud.explanation(.contactOnly).contains("a contact photo in your iCloud"))
        #expect(HubICloud.access(both)[1].contains("one event in that calendar"))
        #expect(!HubICloud.access(.contactOnly)[1].contains("calendar"))
        #expect(HubICloud.access(both)[0].contains("iCloud Mail"))
        for parts in [both, .contactOnly, HubICloud.Parts(contact: false, calendar: true)] {
            let caveat = HubICloud.caveat(for: parts)
            #expect(caveat.contains("not a replacement for alarms"))
            #expect(caveat.contains("not medical advice"))
        }
        #expect(HubICloud.calendarCaveat.contains("not a replacement for alarms"))
        let unauthorizedBoth = HubICloud.statusDetail("unauthorized", parts: both) ?? ""
        #expect(unauthorizedBoth.contains("check the time shown"))
        #expect(unauthorizedBoth.contains("disappears from your watch within about 12 minutes"))
        let unauthorizedPhoto = HubICloud.statusDetail("unauthorized") ?? ""
        #expect(unauthorizedPhoto.contains("check the time shown"))
        #expect(!unauthorizedPhoto.contains("calendar"))
        let unauthorizedEvent = HubICloud.statusDetail("unauthorized", parts: HubICloud.Parts(contact: false, calendar: true)) ?? ""
        #expect(unauthorizedEvent.contains("within about 12 minutes"))
        #expect(!unauthorizedEvent.contains("value it shows on your watch is old"))
        #expect(HubICloud.Parts.offered(contact: false, calendar: false) == .contactOnly)
    }
}

struct HubCalendarGateTests {
    private let ok = HubClient.Status.ICloud(configured: true, status: "ok", lastWriteOkAt: nil)

    private func handles(hubMode: Bool = true, offers: Bool = true, icloud: HubClient.Status.ICloud?,
                         confirmed: Bool = true, pending: Bool = false) -> Bool
    {
        HubClient.hubHandlesCalendar(hubMode: hubMode, offersCalendar: offers, icloud: icloud,
                                     calendarConfirmed: confirmed, settingsPending: pending)
    }

    @Test("the hub handles the calendar only in Hub mode, when it offers it, holds the account and confirmed the setting")
    func handlesCalendar() {
        #expect(handles(icloud: ok))
        #expect(!handles(hubMode: false, icloud: ok))
        #expect(!handles(offers: false, icloud: ok))
        #expect(!handles(icloud: nil))
        #expect(!handles(icloud: .init(configured: false, status: nil, lastWriteOkAt: nil)))
        #expect(!handles(icloud: ok, confirmed: false))
        #expect(handles(icloud: ok, confirmed: false, pending: true))
        #expect(!handles(icloud: .init(configured: true, status: "unauthorized", lastWriteOkAt: nil)))
        #expect(!handles(icloud: .init(configured: true, status: "needsPassword", lastWriteOkAt: nil)))
        for status in ["pending", "throttled", "unreachable"] {
            #expect(handles(icloud: .init(configured: true, status: status, lastWriteOkAt: nil)), "\(status)")
        }
    }

    @Test("the calendar is limited in Hub mode unless the hub writes the event")
    func calendarLimited() {
        #expect(HubModeLimits.calendarLimited(hubMode: true, hubHandlesCalendar: false))
        #expect(!HubModeLimits.calendarLimited(hubMode: true, hubHandlesCalendar: true))
        #expect(!HubModeLimits.calendarLimited(hubMode: false, hubHandlesCalendar: false))
    }

    @Test("the calendar's limits apply again when the hub stops writing the event")
    func calendarAppliedAgain() {
        let key = "hubModeLimitsCalendarTest-\(UUID().uuidString)"
        let part = HubModeLimits.Part(applied: StorageValue<Bool>(key: key, defaultValue: false))
        defer { UserDefaults.standard.removeObject(forKey: key) }
        func limited(_ handles: Bool) -> Bool { HubModeLimits.calendarLimited(hubMode: true, hubHandlesCalendar: handles) }

        // Entering Hub mode with the hub writing the event: nothing is removed.
        #expect(!part.applyIfDue(limited: limited(true), canApply: true))
        // Apple rejects the password: the app's events are removed once.
        #expect(part.applyIfDue(limited: limited(false), canApply: true))
        #expect(!part.applyIfDue(limited: limited(false), canApply: true))
        // A new password: the hub writes again, then stops again.
        #expect(!part.applyIfDue(limited: limited(true), canApply: true))
        #expect(part.applyIfDue(limited: limited(false), canApply: true))
    }

    @Test("the calendar and the contact images are handled apart")
    func independent() {
        let contact = HubClient.hubHandlesContact(hubMode: true, offersContact: true, icloud: ok, contactConfirmed: true,
                                                  settingsPending: false)
        let calendar = HubClient.hubHandlesCalendar(hubMode: true, offersCalendar: false, icloud: ok,
                                                    calendarConfirmed: false, settingsPending: false)
        #expect(contact)
        #expect(!calendar)
        #expect(HubModeLimits.calendarLimited(hubMode: true, hubHandlesCalendar: calendar))
        #expect(!HubModeLimits.contactLimited(hubMode: true, hubHandlesContact: contact))
    }
}

struct HubCalendarChecklistTests {
    private let now = ISO8601DateFormatter().date(from: "2026-01-01T12:00:00Z")!
    private let icloud = CalendarChoice(id: "1", title: "Follow", sourceTitle: "iCloud", source: "icloud", writable: true)
    private let google = CalendarChoice(id: "2", title: "Follow", sourceTitle: "Gmail", source: "other", writable: true)

    private func status() throws -> HubClient.Status {
        let json: [String: Any] = [
            "hub": ["version": "1.0.0", "api": 1, "features": ["receipts", "icloudContact", "icloudCalendar"]],
            "device": [
                "name": "Phone", "apnsConfigured": true, "lastPushOkAt": "2026-01-01T11:59:00Z",
                "liveActivity": ["registered": true, "pushToStartRegistered": true, "renewalFailed": false],
                "icloud": ["configured": true, "status": "ok"],
            ],
            "patient": ["name": "Patient", "followed": true, "hasData": true, "nightscoutHost": "ns.example.com"],
            "live": ["connected": true, "staleAfterSeconds": 600],
        ]
        return try HubClient.decoder.decode(HubClient.Status.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func icloudStatus(calendar state: String?) -> HubClient.ICloudStatus {
        HubClient.ICloudStatus(configured: true, status: "ok", statusAt: nil, lastWriteOkAt: nil, failingSince: nil,
                               contact: nil,
                               calendar: state.map { HubClient.ICloudStatus.CalendarStatus(state: $0, matches: 0) })
    }

    private func item(contact: Bool = false, calendar: Bool = true, selected: CalendarChoice?,
                      state: String?) throws -> HubChecklist.Item?
    {
        var facts = HubChecklist.Facts()
        facts.notifications = .allowed
        facts.hubMode = true
        facts.contactViaHub = contact
        facts.calendarViaHub = calendar
        facts.calendar = selected
        facts.icloud = icloudStatus(calendar: state)
        return try HubChecklist.items(status: status(), error: nil, facts: facts, now: now).first { $0.id == .icloud }
    }

    @Test("the iCloud row shows for the calendar alone and names what the hub writes")
    func shown() throws {
        let calendarOnly = try #require(try item(selected: icloud, state: "ok"))
        #expect(calendarOnly.isReady)
        #expect(calendarOnly.title.contains("calendar event"))
        let both = try #require(try item(contact: true, selected: icloud, state: "ok"))
        #expect(both.title.contains("contact photo and calendar"))
        #expect(try item(calendar: false, selected: icloud, state: "ok") == nil)
    }

    @Test("the iCloud row needs the user when the hub cannot find the calendar or it is not in iCloud")
    func problems() throws {
        for state in ["notFound", "ambiguous", "notICloud"] {
            let row = try #require(try item(selected: icloud, state: state))
            #expect(!row.isReady, "\(state)")
            #expect(row.fix == .openICloud)
        }
        let local = try #require(try item(selected: google, state: "off"))
        #expect(!local.isReady)
        #expect(try !#require(try item(selected: icloud, state: "off")).isReady)
        #expect(try !#require(try item(selected: nil, state: "off")).isReady)
        #expect(try #require(try item(selected: icloud, state: "error")).isReady)
    }
}

/// A hub that refuses the iCloud settings named in `refused` with 400, naming the first,
/// as a hub refuses any key it does not know, and whose status offers no iCloud parts.
final class HubRefusingICloudProtocol: URLProtocol {
    static let host = "noicloud.lfhub-tests.invalid"
    private static let lock = NSLock()
    private nonisolated(unsafe) static var settingsBodies: [[String: Any]] = []
    private nonisolated(unsafe) static var refusedKeys: [String] = []

    static var bodies: [[String: Any]] { lock.withLock { settingsBodies } }
    static func reset(refusing keys: [String]) {
        lock.withLock {
            settingsBodies = []
            refusedKeys = keys
        }
    }

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == host
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        var code = 200
        var body = Data("{}".utf8)
        switch (request.httpMethod, request.url?.path) {
        case ("PUT", "/v1/device/settings"):
            let sent = (Self.read(request).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
            let refused = Self.lock.withLock {
                Self.settingsBodies.append(sent)
                return Self.refusedKeys.first { sent[$0] != nil }
            }
            if let refused {
                code = 400
                body = Data(#"{"detail":"unknown setting '\#(refused)'"}"#.utf8)
            }
        case ("GET", "/v1/me"):
            body = Data("""
            {"hub":{"version":"0.9.0","api":1,"features":["receipts","speak"]},
             "device":{"name":"Phone","apnsConfigured":true,
                       "liveActivity":{"registered":false,"pushToStartRegistered":false,"renewalFailed":false}},
             "patient":{"name":"Patient"},"live":{"connected":true,"staleAfterSeconds":600}}
            """.utf8)
        default:
            break
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func read(_ request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: buffer.count)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }
}

/// These change HubClient.shared's connection, so they run in the serialized suite.
extension HubForgottenTests {
    private func pushToRefusingHub(offered: [String], refusing: [String]) async throws -> [[String: Any]] {
        let storage = Storage.shared
        let client = HubClient.shared
        let saved = (storage.hubURL.value, client.deviceKey.store, storage.backgroundRefreshType.value,
                     client.hubInfo.value, client.icloud.value)
        client.deviceKey.store = MemoryKeyStore()
        // The other hub tests send the same settings; each push here reaches the hub.
        client.uploads.forget()
        HubRefusingICloudProtocol.reset(refusing: refusing)
        URLProtocol.registerClass(HubRefusingICloudProtocol.self)
        defer {
            URLProtocol.unregisterClass(HubRefusingICloudProtocol.self)
            client.uploads.forget()
            storage.hubURL.value = saved.0
            client.deviceKey.store = saved.1
            client.deviceKey.reload()
            storage.backgroundRefreshType.value = saved.2
            client.hubInfo.value = saved.3
            client.icloud.value = saved.4
        }
        try await MainActor.run {
            storage.hubURL.value = "https://\(HubRefusingICloudProtocol.host)"
            try client.deviceKey.set("lfh_test")
            storage.backgroundRefreshType.value = .silentTune
            client.hubInfo.value = HubClient.Status.Hub(version: "0.10.0", api: 1, features: ["receipts"] + offered)
        }

        try await client.pushHubSettings()
        let bodies = HubRefusingICloudProtocol.bodies
        await Self.stopBackgroundWork()
        return bodies
    }

    /// The settings in `body` without `keys`.
    private func without(_ body: [String: Any], _ keys: [String]) -> NSDictionary {
        var rest = body
        for key in keys {
            rest[key] = nil
        }
        return NSDictionary(dictionary: rest)
    }

    // The app's own sync can push the settings at the same time, so the number of calls
    // varies; these look for the settings sent without the refused keys.

    @Test("a hub that stopped offering the iCloud calendar event gets the settings again without the calendar key")
    func hubLostCalendarFeature() async throws {
        let bodies = try await pushToRefusingHub(offered: ["icloudContact", "icloudCalendar"], refusing: ["calendar"])
        let first = try #require(bodies.first)
        #expect(first["calendar"] as? Bool == false)
        #expect(first["contact"] as? Bool == false)
        #expect(bodies.contains { NSDictionary(dictionary: $0) == without(first, ["calendar"]) })
    }

    @Test("a hub that lost both iCloud parts still gets the rest of the settings")
    func hubLostBothFeatures() async throws {
        let bodies = try await pushToRefusingHub(offered: ["icloudContact", "icloudCalendar"],
                                                 refusing: ["contact", "calendar"])
        let first = try #require(bodies.first)
        #expect(bodies.contains { NSDictionary(dictionary: $0) == without(first, ["contact"]) })
        let rest = bodies.first { $0["contact"] == nil && $0["calendar"] == nil }
        #expect(rest.map { NSDictionary(dictionary: $0) } == without(first, ["contact", "calendar"]))
        #expect(rest?["alarms"] as? Bool == false)
    }
}
