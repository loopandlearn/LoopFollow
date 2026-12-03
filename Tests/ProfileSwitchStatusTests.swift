// LoopFollow
// ProfileSwitchStatusTests.swift

import Foundation
@testable import LoopFollow
import Testing

@MainActor
struct ProfileSwitchStatusTests {
    private static let uploaded = Date(timeIntervalSince1970: 1_800_000_000)

    private static func profile(_ name: String) throws -> TherapyProfile {
        try TherapyProfile(name: name, store: TherapyProfileTests.store(units: "mg/dL", sens: 45, low: 100, high: 110))
    }

    private static func profiles(active: String, uploadedAt: Date? = uploaded) throws -> TherapyProfileSet {
        try TherapyProfileSet(profiles: [profile("Default"), profile("Sport")], activeName: active, uploadedAt: uploadedAt)
    }

    @Test("a sent switch leaves the uploaded active profile in place and marks its own row as waiting")
    func sentSwitchIsNotShownAsActive() throws {
        var loaded = try Self.profiles(active: "Default")
        let tracker = RemoteCommandTracker(timeout: 60) { loaded }
        let sport = try Self.profile("Sport")
        let key = tracker.beginProfileCommand(.activate(sport), to: .trio)

        #expect(tracker.confirmedSwitch == nil)
        #expect(tracker.shownProfiles(loaded)?.activeName == "Default")
        #expect(ProfileSwitchRowStatus(state: tracker.states[key], remote: .trio) == .waiting)

        loaded = try Self.profiles(active: "Default", uploadedAt: Self.uploaded.addingTimeInterval(30))
        #expect(tracker.shownProfiles(loaded)?.activeName == "Default")
        #expect(ProfileSwitchRowStatus(state: tracker.states[key], remote: .trio) == .waiting)
    }

    @Test("a refused switch and a switch without a reply are never shown as active")
    func failedSwitch() throws {
        let loaded = try Self.profiles(active: "Default")
        let tracker = RemoteCommandTracker(timeout: 60) { loaded }
        let sport = try Self.profile("Sport")
        let key = tracker.beginProfileCommand(.activate(sport), to: .trio)

        tracker.resolve(key: key, success: false, message: "Profile 'Sport' not activated: The pump is suspended.")
        #expect(tracker.confirmedSwitch == nil)
        #expect(tracker.shownProfiles(loaded)?.activeName == "Default")
        #expect(ProfileSwitchRowStatus(state: tracker.states[key], remote: .trio) == .notActivated)

        _ = tracker.beginProfileCommand(.activate(sport), to: .trio)
        tracker.resolve(key: key, success: false, message: ProfileRemote.trio.timeoutMessage)
        #expect(tracker.confirmedSwitch == nil)
        #expect(tracker.shownProfiles(loaded)?.activeName == "Default")
        #expect(ProfileSwitchRowStatus(state: tracker.states[key], remote: .trio) == .noReply)

        tracker.consume(key: key)
        #expect(ProfileSwitchRowStatus(state: tracker.states[key], remote: .trio) == nil)
    }

    @Test("a confirmed switch is shown as active until the next upload, which then decides")
    func confirmedSwitch() throws {
        var loaded = try Self.profiles(active: "Default")
        let tracker = RemoteCommandTracker(timeout: 60) { loaded }
        let sport = try Self.profile("Sport")
        let key = tracker.beginProfileCommand(.activate(sport), to: .trio)
        tracker.resolve(key: key, success: true, message: "Profile 'Sport' activated")

        let confirmed = try #require(tracker.confirmedSwitch)
        #expect(confirmed.name == "Sport")
        #expect(confirmed.isAwaitingUpload(in: loaded))
        #expect(tracker.shownProfiles(loaded)?.activeName == "Sport")
        #expect(tracker.shownProfiles(loaded)?.profiles == loaded.profiles)
        #expect(ProfileSwitchRowStatus(state: tracker.states[key], remote: .trio) == nil)

        // The upload after the switch shows it.
        loaded = try Self.profiles(active: "Sport", uploadedAt: Self.uploaded.addingTimeInterval(5))
        #expect(!confirmed.isAwaitingUpload(in: loaded))
        #expect(tracker.shownProfiles(loaded) == loaded)

        // A newer upload with another active profile is shown as uploaded.
        loaded = try Self.profiles(active: "Default", uploadedAt: Self.uploaded.addingTimeInterval(60))
        #expect(!confirmed.isAwaitingUpload(in: loaded))
        #expect(tracker.shownProfiles(loaded)?.activeName == "Default")
    }

    @Test("a confirmed switch applies only to dated profiles that hold the profile")
    func confirmedSwitchLimits() throws {
        let undated = try Self.profiles(active: "Default", uploadedAt: nil)
        #expect(!ConfirmedProfileSwitch(name: "Sport", confirmedAt: Date(), baseUploadedAt: nil).isAwaitingUpload(in: undated))

        let loaded = try Self.profiles(active: "Default")
        #expect(!ConfirmedProfileSwitch(name: "Gone", confirmedAt: Date(), baseUploadedAt: Self.uploaded).isAwaitingUpload(in: loaded))
        #expect(!ConfirmedProfileSwitch(name: "Default", confirmedAt: Date(), baseUploadedAt: Self.uploaded).isAwaitingUpload(in: loaded))
        #expect(tracker(loaded).shownProfiles(nil) == nil)
    }

    @Test("a later refused switch keeps the last confirmed one, a later confirmed one replaces it")
    func laterSwitches() throws {
        let loaded = try Self.profiles(active: "Default")
        let tracker = tracker(loaded)
        let sport = try Self.profile("Sport")
        let standard = try Self.profile("Default")
        tracker.resolve(key: tracker.beginProfileCommand(.activate(sport), to: .loop), success: true, message: "Profile 'Sport' activated")

        tracker.resolve(key: tracker.beginProfileCommand(.activate(standard), to: .loop), success: false, message: "Profile 'Default' not activated: x")
        #expect(tracker.shownProfiles(loaded)?.activeName == "Sport")

        tracker.resolve(key: tracker.beginProfileCommand(.delete(sport), to: .loop), success: true, message: "Profile 'Sport' deleted")
        #expect(tracker.confirmedSwitch?.name == "Sport")

        tracker.resolve(key: tracker.beginProfileCommand(.activate(standard), to: .loop), success: true, message: "Profile 'Default' activated")
        #expect(tracker.confirmedSwitch?.name == "Default")
        #expect(tracker.shownProfiles(loaded)?.activeName == "Default")
    }

    private func tracker(_ loaded: TherapyProfileSet) -> RemoteCommandTracker {
        RemoteCommandTracker(timeout: 60) { loaded }
    }
}
