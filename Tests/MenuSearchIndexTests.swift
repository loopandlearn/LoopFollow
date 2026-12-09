// LoopFollow
// MenuSearchIndexTests.swift

import Foundation
@testable import LoopFollow
import Testing

struct MenuSearchIndexTests {
    private func remote(_ type: RemoteType, device: String = "Trio", apns: Bool = true, profiles: Bool = true) -> RemoteCommandScreen.State {
        RemoteCommandScreen.State(
            remoteType: type,
            device: device,
            loopAPNSSetup: apns,
            trioAcceptsProfiles: profiles,
            loopAcceptsProfiles: profiles
        )
    }

    private func results(_ query: String, remote: RemoteCommandScreen.State, alarms: [Alarm] = []) -> [MenuSearchItem] {
        MenuSearchIndex.filter(MenuSearchIndex.items(nightscoutConfigured: true, remote: remote, alarms: alarms), query: query)
    }

    private func remoteScreens(_ items: [MenuSearchItem]) -> [RemoteCommandScreen] {
        items.compactMap { if case let .remote(entry) = $0.kind { return entry.screen } else { return nil } }
    }

    private func titles(_ items: [MenuSearchItem]) -> [String] {
        items.map(\.title)
    }

    @Test("the search offers the same remote screens as the Remote tab")
    func remoteFollowsTab() {
        for state in [remote(.trc), remote(.trc, profiles: false), remote(.trc, device: "Loop"), remote(.loopAPNS), remote(.loopAPNS, profiles: false), remote(.loopAPNS, apns: false), remote(.none)] {
            let offered = RemoteCommandScreen.entries(for: state).filter(\.isAvailable).map(\.screen)
            #expect(remoteScreens(MenuSearchIndex.items(nightscoutConfigured: true, remote: state, alarms: [])) == offered)
        }
    }

    @Test("Trio offers Temp Target and Profiles; Loop offers no Temp Target")
    func remoteScreensPerType() {
        #expect(RemoteCommandScreen.entries(for: remote(.trc)).map(\.screen) == [.meal, .bolus, .tempTarget, .overrides, .profiles])
        #expect(RemoteCommandScreen.entries(for: remote(.trc, profiles: false)).map(\.screen) == [.meal, .bolus, .tempTarget, .overrides])
        #expect(RemoteCommandScreen.entries(for: remote(.trc, device: "Loop")).isEmpty)
        #expect(RemoteCommandScreen.entries(for: remote(.loopAPNS)).map(\.screen) == [.meal, .bolus, .overrides, .profiles])
        #expect(RemoteCommandScreen.entries(for: remote(.loopAPNS, profiles: false)).map(\.isAvailable) == [true, true, true, false])
        #expect(RemoteCommandScreen.entries(for: remote(.loopAPNS, apns: false)).isEmpty)
        #expect(RemoteCommandScreen.entries(for: remote(.none)).isEmpty)
    }

    @Test("temp finds Temp Target and the temp target alarms")
    func tempQuery() {
        let found = results("temp", remote: remote(.trc))
        #expect(remoteScreens(found) == [.tempTarget])
        #expect(titles(found).contains("Temp Target Started"))
        #expect(titles(found).contains("Temp Target Ended"))
        #expect(remoteScreens(results("temp target", remote: remote(.trc))) == [.tempTarget])
        #expect(remoteScreens(results("temp", remote: remote(.loopAPNS))).isEmpty)
    }

    @Test("prof finds Profiles only when the remote accepts profile commands")
    func profQuery() {
        for query in ["prof", "profile", "profiles"] {
            #expect(remoteScreens(results(query, remote: remote(.trc))) == [.profiles])
            #expect(remoteScreens(results(query, remote: remote(.loopAPNS))) == [.profiles])
            #expect(remoteScreens(results(query, remote: remote(.loopAPNS, profiles: false))).isEmpty)
        }
    }

    @Test("override finds the Overrides screen")
    func overrideQuery() {
        #expect(remoteScreens(results("override", remote: remote(.trc))) == [.overrides])
        #expect(remoteScreens(results("override", remote: remote(.loopAPNS))) == [.overrides])
    }

    @Test("a configured alarm opens itself; a type without one opens Add Alarm")
    func alarms() {
        var renamed = Alarm(type: .notLooping)
        renamed.name = "Loop stopped"
        let found = results("not looping", remote: remote(.none), alarms: [renamed])
        let targets: [AlarmsContainerView.MenuSearchTarget] = found.compactMap { if case let .alarm(target) = $0.kind { return target } else { return nil } }
        #expect(targets == [.alarm(renamed.id)])
        #expect(titles(found) == ["Loop stopped"])

        let missed = results("missed bolus", remote: remote(.none))
        #expect(missed.contains { if case .alarm(.addAlarm(.missedBolus)) = $0.kind { return true } else { return false } })
    }

    @Test("every alarm type is findable, and ids are unique")
    func coverage() {
        let items = MenuSearchIndex.items(nightscoutConfigured: true, remote: remote(.trc), alarms: [Alarm(type: .low), Alarm(type: .low)])
        for type in AlarmType.allCases {
            #expect(!MenuSearchIndex.filter(items, query: type.rawValue).isEmpty)
        }
        let ids = items.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test("screens rank above single settings")
    func ordering() {
        let found = results("prof", remote: remote(.trc))
        let profiles = found.firstIndex { if case .remote = $0.kind { return true } else { return false } }
        let leaf = found.firstIndex { $0.subtitle?.hasPrefix("Settings →") == true }
        #expect(profiles != nil && leaf != nil && profiles! < leaf!)
    }
}
