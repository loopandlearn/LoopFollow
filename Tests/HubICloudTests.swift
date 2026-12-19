// LoopFollow
// HubICloudTests.swift

import Foundation
@testable import LoopFollow
import Testing

struct HubICloudContractTests {
    private func settings(hubMode: Bool, contact: Bool, offersContact: Bool) -> [String: Any] {
        HubClient.hubSettings(hubMode: hubMode, badge: true, liveActivity: true, contact: contact,
                              offersContact: offersContact, unit: "mgdl", appVersion: "9.0.3")
    }

    @Test("the app reports that it takes contact images from the hub")
    func reportsFeature() {
        #expect(HubClient.features.contains("icloudContact"))
        #expect(HubClient.icloudContactFeature == "icloudContact")
        let body = settings(hubMode: true, contact: true, offersContact: false)
        #expect(body["features"] as? [String] == HubClient.features)
    }

    @Test("a hub without iCloud contact images never gets the contact setting")
    func contactNotSentToOlderHub() {
        for hubMode in [false, true] {
            for contact in [false, true] {
                #expect(settings(hubMode: hubMode, contact: contact, offersContact: false)["contact"] == nil)
            }
        }
        #expect(Set(settings(hubMode: true, contact: true, offersContact: false).keys)
            == ["badge", "liveActivity", "alarms", "unit", "appVersion", "features"])
    }

    @Test("a hub with iCloud contact images writes them only in Hub mode with the contact setting on")
    func contactFollowsHubModeAndSetting() {
        #expect(settings(hubMode: true, contact: true, offersContact: true)["contact"] as? Bool == true)
        #expect(settings(hubMode: true, contact: false, offersContact: true)["contact"] as? Bool == false)
        #expect(settings(hubMode: false, contact: true, offersContact: true)["contact"] as? Bool == false)
        #expect(settings(hubMode: false, contact: true, offersContact: true)["alarms"] as? Bool == false)
    }

    @Test("the contact names sent to the hub are the names the app writes to")
    func contactNames() throws {
        let names = HubClient.contactNames()
        #expect(Set(names.keys) == ["BG", "Trend", "Delta", "IOB"])
        for type in ContactType.allCases {
            #expect(names[type.rawValue] == "\(Bundle.main.displayName) - \(type.rawValue)")
            #expect(names[type.rawValue] == type.contactName())
        }
        #expect(ContactSettingsViewModel().contactName == names["BG"])
        let sent = try #require(HubClient.currentClientSettings()["contactNames"] as? [String: String])
        #expect(sent == names)
        #expect(HubClient.contactNames(displayName: "LF Second")["Trend"] == "LF Second - Trend")
    }

    @Test("the contact layout and the BG lines go to the hub as client settings")
    func contactClientSettings() {
        let keys = Set(HubClient.clientSettingKeys)
        for key in ["contactTrend", "contactDelta", "contactIOB", "contactTrendTarget", "contactDeltaTarget",
                    "contactIOBTarget", "contactBackgroundColor", "contactTextColor", "contactColorMode",
                    "highLine", "lowLine"]
        {
            #expect(keys.contains(key), "\(key)")
        }
        #expect(!keys.contains("contactNames"))
        #expect(!keys.contains("contactEnabled"))
    }

    private func status(icloud: [String: Any]?) throws -> HubClient.Status {
        var device: [String: Any] = [
            "name": "Phone", "apnsConfigured": true,
            "liveActivity": ["registered": true, "pushToStartRegistered": true, "renewalFailed": false],
        ]
        if let icloud { device["icloud"] = icloud }
        let json: [String: Any] = [
            "hub": ["version": "1.0.0", "api": 1, "features": ["receipts", "icloudContact"]],
            "device": device,
            "patient": ["name": "Patient"],
            "live": ["connected": true, "staleAfterSeconds": 600],
        ]
        return try HubClient.decoder.decode(HubClient.Status.self, from: JSONSerialization.data(withJSONObject: json))
    }

    @Test("the hub's status decodes with and without the iCloud summary")
    func statusDecoding() throws {
        #expect(try status(icloud: nil).device.icloud == nil)
        let configured = try #require(try status(icloud: ["configured": true, "status": "ok",
                                                          "lastWriteOkAt": "2026-12-13T18:02:11.123Z"]).device.icloud)
        #expect(configured.configured)
        #expect(configured.status == "ok")
        #expect(configured.lastWriteOkAt != nil)
        let unconfigured = try #require(try status(icloud: ["configured": false, "status": NSNull(),
                                                            "lastWriteOkAt": NSNull()]).device.icloud)
        #expect(!unconfigured.configured)
        #expect(unconfigured.status == nil)
        #expect(try status(icloud: ["configured": true, "status": "somethingNew"]).device.icloud?.status == "somethingNew")
    }

    @Test("the iCloud status decodes as the hub sends it, configured or not")
    func icloudStatusDecoding() throws {
        let full = Data("""
        {"configured":true,"status":"ok","statusAt":"2026-12-13T18:02:11Z","lastWriteOkAt":"2026-12-13T18:02:11Z",
         "failingSince":null,"contact":{"cards":[{"type":"BG","state":"ok","matches":1,"removedDuplicates":2},
         {"type":"IOB","state":"futureState","matches":0,"removedDuplicates":0}]},"calendar":null}
        """.utf8)
        let decoded = try HubClient.decoder.decode(HubClient.ICloudStatus.self, from: full)
        #expect(decoded.configured)
        #expect(decoded.contact?.cards.map(\.type) == ["BG", "IOB"])
        #expect(decoded.contact?.cards.first?.removedDuplicates == 2)
        #expect(decoded.summary == HubClient.Status.ICloud(configured: true, status: "ok", lastWriteOkAt: decoded.lastWriteOkAt))

        let none = Data(#"{"configured":false,"status":null,"statusAt":null,"lastWriteOkAt":null,"failingSince":null,"contact":null,"calendar":null}"#.utf8)
        let empty = try HubClient.decoder.decode(HubClient.ICloudStatus.self, from: none)
        #expect(!empty.configured)
        #expect(empty.contact == nil)
        #expect(HubICloud.problems(empty).isEmpty)
    }

    @Test("the app checks the credentials as the hub does before sending them")
    func credentialForms() {
        #expect(HubClient.isAppleID("name@example.com"))
        #expect(!HubClient.isAppleID("name.example.com"))
        #expect(!HubClient.isAppleID("a@b@example.com"))
        #expect(!HubClient.isAppleID("na me@example.com"))
        #expect(!HubClient.isAppleID("name:x@example.com"))
        #expect(!HubClient.isAppleID(String(repeating: "a", count: 250) + "@x.se"))
        #expect(HubClient.isAppPassword("abcd-efgh-ijkl-mnop"))
        #expect(HubClient.isAppPassword("abcdefghijklmnop"))
        #expect(!HubClient.isAppPassword("abcd-efgh-ijkl-mno"))
        #expect(!HubClient.isAppPassword("abcd-efgh-ijkl-mnop1"))
        #expect(!HubClient.isAppPassword("abcd-efgh-ijkl-mn0p"))
    }

    @Test("failed iCloud calls are told in plain words")
    func icloudMessages() {
        #expect(HubClient.icloudMessage(for: HubClient.HubError.http(422, "Apple did not accept")).contains("Apple did not accept"))
        #expect(HubClient.icloudMessage(for: HubClient.HubError.http(429, "at most 5 attempts in 10 minutes")).contains("10 minutes"))
        #expect(HubClient.icloudMessage(for: HubClient.HubError.http(429, "at most 20 attempts an hour on this hub")).contains("an hour"))
        #expect(HubClient.icloudMessage(for: HubClient.HubError.http(502, "iCloud could not be reached")).contains("Nothing was saved"))
        #expect(HubClient.icloudMessage(for: HubClient.HubError.http(401, "")) == HubClient.userMessage(for: HubClient.HubError.http(401, "")))
    }
}

struct HubModeLimitsTests {
    @Test("the contact images are limited in Hub mode unless the hub writes them")
    func contactLimited() {
        #expect(HubModeLimits.contactLimited(hubMode: true, hubHandlesContact: false))
        #expect(!HubModeLimits.contactLimited(hubMode: true, hubHandlesContact: true))
        #expect(!HubModeLimits.contactLimited(hubMode: false, hubHandlesContact: false))
    }

    @Test("a part's limits apply once each time it becomes limited")
    func appliedPerPart() {
        let key = "hubModeLimitsTest-\(UUID().uuidString)"
        let part = HubModeLimits.Part(applied: StorageValue<Bool>(key: key, defaultValue: false))
        defer { UserDefaults.standard.removeObject(forKey: key) }

        #expect(part.applyIfDue(limited: true, canApply: true))
        #expect(!part.applyIfDue(limited: true, canApply: true))
        // The hub takes over the part, then stops: the limits apply again.
        #expect(!part.applyIfDue(limited: false, canApply: true))
        #expect(part.applyIfDue(limited: true, canApply: true))
        #expect(!part.applyIfDue(limited: true, canApply: true))
    }

    @Test("limits that cannot be applied yet (no Contacts access, contact setting off) are tried again")
    func notAppliedUntilWritten() {
        #expect(HubModeLimits.step(limited: true, applied: false, canApply: false) == (false, false))
        #expect(HubModeLimits.step(limited: true, applied: false, canApply: true) == (true, true))
        #expect(HubModeLimits.step(limited: true, applied: true, canApply: false) == (false, true))
        #expect(HubModeLimits.step(limited: false, applied: true, canApply: true) == (false, false))

        let key = "hubModeLimitsTest-\(UUID().uuidString)"
        let part = HubModeLimits.Part(applied: StorageValue<Bool>(key: key, defaultValue: false))
        defer { UserDefaults.standard.removeObject(forKey: key) }
        #expect(!part.applyIfDue(limited: true, canApply: false))
        #expect(!part.applied.value)
        #expect(part.applyIfDue(limited: true, canApply: true))
        #expect(part.applied.value)
    }

    @Test("the calendar and the contact images keep their own state")
    func separateParts() {
        #expect(HubModeLimits.calendar.applied.key != HubModeLimits.contact.applied.key)
        #expect(HubModeLimits.calendar.applied.key == "hubModeLimitsApplied")
    }
}

struct HubICloudNoticeTests {
    private func card(_ type: String, _ state: String = "ok", removed: Int = 0) -> HubClient.ICloudStatus.Card {
        HubClient.ICloudStatus.Card(type: type, state: state, matches: 1, removedDuplicates: removed)
    }

    @Test("removed copies are told once, and a count that starts over is remembered as it is")
    func removedDuplicates() {
        let first = HubICloud.newlyRemovedDuplicates([card("BG", removed: 2), card("IOB")], seen: [:])
        #expect(first.types == ["BG"])
        #expect(first.seen == ["BG": 2, "IOB": 0])

        let again = HubICloud.newlyRemovedDuplicates([card("BG", removed: 2), card("IOB")], seen: first.seen)
        #expect(again.types.isEmpty)

        let reset = HubICloud.newlyRemovedDuplicates([card("BG", removed: 0)], seen: first.seen)
        #expect(reset.types.isEmpty)
        #expect(reset.seen["BG"] == 0)

        let more = HubICloud.newlyRemovedDuplicates([card("BG", removed: 1)], seen: reset.seen)
        #expect(more.types == ["BG"])
        #expect(HubICloud.removedDuplicatesNotice(more.types).contains(ContactType.BG.contactName()))
    }

    @Test("only what stops the hub writing needs the user")
    func problems() {
        func status(_ value: String?, cards: [HubClient.ICloudStatus.Card] = []) -> HubClient.ICloudStatus {
            HubClient.ICloudStatus(configured: true, status: value, statusAt: nil, lastWriteOkAt: nil, failingSince: nil,
                                   contact: HubClient.ICloudStatus.Contact(cards: cards))
        }
        for value in ["ok", "pending", "throttled", "unreachable", "noTimeZone"] {
            #expect(HubICloud.problems(status(value, cards: [card("BG"), card("Trend", "created")])).isEmpty, "\(value)")
        }
        for value in ["unauthorized", "needsPassword"] {
            #expect(HubICloud.problems(status(value)).count == 1, "\(value)")
        }
        for state in ["ambiguous", "missing", "noName"] {
            #expect(HubICloud.problems(status("ok", cards: [card("BG"), card("IOB", state)])).count == 1, "\(state)")
        }
        #expect(HubICloud.problems(status("ok", cards: [card("BG", "error")])).isEmpty)
        #expect(HubICloud.problems(status("ok", cards: [card("BG", "ambiguous")]))[0].contains(ContactType.BG.contactName()))
    }
}

struct HubICloudChecklistTests {
    private let now = ISO8601DateFormatter().date(from: "2026-01-01T12:00:00Z")!

    private func status(icloud: [String: Any]?) throws -> HubClient.Status {
        var device: [String: Any] = [
            "name": "Phone", "apnsConfigured": true, "lastPushOkAt": "2026-01-01T11:59:00Z",
            "liveActivity": ["registered": true, "pushToStartRegistered": true, "renewalFailed": false],
        ]
        if let icloud { device["icloud"] = icloud }
        let json: [String: Any] = [
            "hub": ["version": "1.0.0", "api": 1, "features": ["receipts", "icloudContact"]],
            "device": device,
            "patient": ["name": "Patient", "followed": true, "hasData": true, "nightscoutHost": "ns.example.com"],
            "live": ["connected": true, "staleAfterSeconds": 600],
        ]
        return try HubClient.decoder.decode(HubClient.Status.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func items(_ status: HubClient.Status, contactViaHub: Bool = true,
                       icloud: HubClient.ICloudStatus? = nil) -> [HubChecklist.Item]
    {
        var facts = HubChecklist.Facts()
        facts.notifications = .allowed
        facts.contactViaHub = contactViaHub
        facts.icloud = icloud
        return HubChecklist.items(status: status, error: nil, facts: facts, now: now)
    }

    @Test("the iCloud row follows the alarms' row, only while the hub is set up to write the contact images")
    func shown() throws {
        let configured = try status(icloud: ["configured": true, "status": "ok"])
        let all = items(configured)
        #expect(all.map(\.id).suffix(2) == [.confirmed, .icloud])
        #expect(all.allSatisfy { $0.isReady })
        #expect(!items(configured, contactViaHub: false).contains { $0.id == .icloud })
        #expect(try !items(status(icloud: ["configured": false])).contains { $0.id == .icloud })
        #expect(try !items(status(icloud: nil)).contains { $0.id == .icloud })
    }

    @Test("the iCloud row needs the user when Apple rejects the password or a contact is not written")
    func problems() throws {
        let unauthorized = try #require(items(status(icloud: ["configured": true, "status": "unauthorized"]))
            .first { $0.id == .icloud })
        #expect(!unauthorized.isReady)
        #expect(unauthorized.fix == .openICloud)

        let cards = HubClient.ICloudStatus(configured: true, status: "ok", statusAt: nil, lastWriteOkAt: nil,
                                           failingSince: nil,
                                           contact: .init(cards: [.init(type: "BG", state: "missing", matches: 0,
                                                                        removedDuplicates: 0)]))
        let missing = try #require(items(status(icloud: ["configured": true, "status": "ok"]), icloud: cards)
            .first { $0.id == .icloud })
        #expect(!missing.isReady)

        let unreachable = try #require(items(status(icloud: ["configured": true, "status": "unreachable"]))
            .first { $0.id == .icloud })
        #expect(unreachable.isReady)
    }
}

struct HubContactGateTests {
    private let ok = HubClient.Status.ICloud(configured: true, status: "ok", lastWriteOkAt: nil)

    private func handles(hubMode: Bool = true, offers: Bool = true, icloud: HubClient.Status.ICloud?,
                         confirmed: Bool = true, pending: Bool = false) -> Bool
    {
        HubClient.hubHandlesContact(hubMode: hubMode, offersContact: offers, icloud: icloud,
                                    contactConfirmed: confirmed, settingsPending: pending)
    }

    @Test("the hub handles the contact images only in Hub mode, when it offers them, holds the account and confirmed the setting")
    func handlesContact() {
        #expect(handles(icloud: ok))
        #expect(!handles(hubMode: false, icloud: ok))
        #expect(!handles(offers: false, icloud: ok))
        #expect(!handles(icloud: nil))
        #expect(!handles(icloud: .init(configured: false, status: nil, lastWriteOkAt: nil)))
        #expect(!handles(icloud: ok, confirmed: false))
        for status in ["pending", "throttled", "unreachable", "noTimeZone"] {
            #expect(handles(icloud: .init(configured: true, status: status, lastWriteOkAt: nil)), "\(status)")
        }
    }

    @Test("an account Apple rejects, or the hub cannot open, is not handled")
    func stoppedAccount() {
        #expect(!handles(icloud: .init(configured: true, status: "unauthorized", lastWriteOkAt: nil)))
        #expect(!handles(icloud: .init(configured: true, status: "needsPassword", lastWriteOkAt: nil)))
    }

    @Test("settings on their way to the hub count as confirmed, so the switch shows no \"--\"")
    func pendingSettings() {
        #expect(handles(icloud: ok, confirmed: false, pending: true))
        #expect(!handles(icloud: ok, confirmed: false, pending: false))
    }

    @Test("a status without the iCloud summary, or one that says the account is gone, does not drop it at once")
    func transientFlip() {
        let gone = HubClient.Status.ICloud(configured: false, status: nil, lastWriteOkAt: nil)
        let unknown = HubClient.icloudSummary(stored: ok, reported: nil)
        #expect(unknown.value == ok)
        #expect(!unknown.verify)

        let flipped = HubClient.icloudSummary(stored: ok, reported: gone)
        #expect(flipped.value == ok)
        #expect(flipped.verify)

        let rejected = HubClient.Status.ICloud(configured: true, status: "unauthorized", lastWriteOkAt: nil)
        #expect(HubClient.icloudSummary(stored: ok, reported: rejected) == (rejected, false))
        #expect(HubClient.icloudSummary(stored: nil, reported: gone) == (gone, false))
        #expect(HubClient.icloudSummary(stored: gone, reported: ok) == (ok, false))
    }

    @Test("a phone that replaces a device keeps the contact images the hub wrote for it")
    func replaceKeepsContact() {
        #expect(HubClient.adoptsContact(.replaced, hubContact: true))
        #expect(!HubClient.adoptsContact(.replaced, hubContact: false))
        #expect(!HubClient.adoptsContact(.replaced, hubContact: nil))
        #expect(!HubClient.adoptsContact(.copied, hubContact: true))
        #expect(!HubClient.adoptsContact(.none, hubContact: true))
    }

    @Test("the hub's settings carry whether it writes the contact images")
    func settingsDecodeContact() throws {
        let json = Data(#"{"alarms":true,"contact":true}"#.utf8)
        #expect(try JSONDecoder().decode(HubClient.Status.Settings.self, from: json).contact == true)
        #expect(try JSONDecoder().decode(HubClient.Status.Settings.self, from: Data(#"{"alarms":true}"#.utf8)).contact == nil)
    }

    @Test("iCloud out of reach for 15 minutes is a problem; a moment is not")
    func lastingFailure() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func status(_ value: String, since minutes: Double) -> HubClient.ICloudStatus {
            HubClient.ICloudStatus(configured: true, status: value, statusAt: nil, lastWriteOkAt: nil,
                                   failingSince: now.addingTimeInterval(-minutes * 60), contact: nil)
        }
        #expect(HubICloud.problems(status("unreachable", since: 5), now: now).isEmpty)
        #expect(HubICloud.problems(status("unreachable", since: 15), now: now).count == 1)
        #expect(HubICloud.problems(status("throttled", since: 20), now: now).count == 1)
        #expect(HubICloud.problems(status("ok", since: 60), now: now).isEmpty)
    }

    @Test("with iCloud set up, the page says why the hub is not updating the photo")
    func inactiveNote() {
        #expect(HubICloud.inactiveNote(hubMode: true, contactEnabled: true) == nil)
        #expect(HubICloud.inactiveNote(hubMode: true, contactEnabled: false)?.contains("Contact BG Updates") == true)
        #expect(HubICloud.inactiveNote(hubMode: false, contactEnabled: true)?.contains("LF Hub") == true)
    }
}

/// A hub that lost iCloud contact images: it refuses the contact setting with 400, as a
/// hub refuses any key it does not know, and its status no longer offers the feature.
final class HubWithoutContactProtocol: URLProtocol {
    static let host = "nocontact.lfhub-tests.invalid"
    private static let lock = NSLock()
    private nonisolated(unsafe) static var settingsBodies: [[String: Any]] = []

    static var bodies: [[String: Any]] { lock.withLock { settingsBodies } }
    static func reset() { lock.withLock { settingsBodies = [] } }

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
            Self.lock.withLock { Self.settingsBodies.append(sent) }
            if sent["contact"] != nil {
                code = 400
                body = Data(#"{"detail":"unknown setting 'contact'"}"#.utf8)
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
    @Test("a hub that stopped offering iCloud contact images gets the settings again without the contact key")
    func hubLostContactFeature() async throws {
        let storage = Storage.shared
        let client = HubClient.shared
        let saved = (storage.hubURL.value, client.deviceKey.store, storage.backgroundRefreshType.value,
                     client.hubInfo.value, client.icloud.value)
        client.deviceKey.store = MemoryKeyStore()
        HubWithoutContactProtocol.reset()
        URLProtocol.registerClass(HubWithoutContactProtocol.self)
        defer {
            URLProtocol.unregisterClass(HubWithoutContactProtocol.self)
            storage.hubURL.value = saved.0
            client.deviceKey.store = saved.1
            client.deviceKey.reload()
            storage.backgroundRefreshType.value = saved.2
            client.hubInfo.value = saved.3
            client.icloud.value = saved.4
        }
        try await MainActor.run {
            storage.hubURL.value = "https://\(HubWithoutContactProtocol.host)"
            try client.deviceKey.set("lfh_test")
            storage.backgroundRefreshType.value = .silentTune
            client.hubInfo.value = HubClient.Status.Hub(version: "0.10.0", api: 1, features: ["receipts", "icloudContact"])
        }

        try await client.pushHubSettings()

        // The same settings without the contact key, once; the status that drops the
        // feature sends nothing more, as the hub just took the same.
        let bodies = HubWithoutContactProtocol.bodies
        #expect(bodies.count == 2)
        #expect(bodies.first?["contact"] as? Bool == false)
        var without = try #require(bodies.first)
        without["contact"] = nil
        #expect(NSDictionary(dictionary: bodies.last ?? [:]) == NSDictionary(dictionary: without))
        #expect(!client.offers(HubClient.icloudContactFeature))
        await Self.stopBackgroundWork()
    }
}
