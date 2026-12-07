// LoopFollow
// AlarmModeAppearanceTests.swift

import Foundation
@testable import LoopFollow
import Testing

struct AlarmModeAppearanceTests {
    private func focusConfig() -> AlarmConfiguration {
        var config = AlarmConfiguration.default
        var alarms: [Alarm] = []
        AlarmModeEditing.switchToFocus(config: &config, alarms: &alarms)
        return config
    }

    @Test("a mode without a color decodes with its fixed color, and an unknown color falls back to it")
    func colorDecoding() throws {
        let old = try JSONDecoder().decode(AlarmMode.self, from: Data(#"{"id":"night","name":"Night","icon":"moon"}"#.utf8))
        #expect(old.color == nil)
        #expect(old.resolvedColor == .indigo)
        let unknown = try JSONDecoder().decode(AlarmMode.self, from: Data(#"{"id":"default","name":"Default","icon":"bell","color":"chartreuse"}"#.utf8))
        #expect(unknown.resolvedColor == .gray)
        let wrongType = try JSONDecoder().decode(AlarmMode.self, from: Data(#"{"id":"x","icon":"bell","color":7}"#.utf8))
        #expect(wrongType.color == nil)
    }

    @Test("a chosen color is written and read back; no color writes no key")
    func colorRoundTrip() throws {
        let mode = AlarmMode(id: "w", name: "Weekend", icon: "sun.max.fill", color: AlarmModeColor.orange.rawValue)
        let back = try JSONDecoder().decode(AlarmMode.self, from: JSONEncoder().encode(mode))
        #expect(back == mode)
        #expect(back.resolvedColor == .orange)
        let plain = try JSONEncoder().encode(AlarmMode.night)
        #expect(!String(decoding: plain, as: UTF8.self).contains("color"))
    }

    @Test("the fixed color per mode is one of the colors a mode can have")
    func fallbackColors() {
        #expect(AlarmMode.builtInDefault.resolvedColor == .gray)
        for id in ["a", "school", UUID().uuidString] {
            #expect(AlarmModeColor.allCases.contains(AlarmMode(id: id, name: id, icon: "bell").resolvedColor))
        }
    }

    @Test("a new mode keeps its icon and color, and Default's can be changed")
    func editing() throws {
        var config = focusConfig()
        var alarms = [Alarm(type: .low)]
        let added = try #require(AlarmModeEditing.addMode(named: "Gym", icon: "figure.run", color: .green, config: &config, alarms: &alarms))
        #expect(config.mode(withID: added.id)?.icon == "figure.run")
        #expect(config.mode(withID: added.id)?.resolvedColor == .green)
        AlarmModeEditing.setAppearance(AlarmMode.defaultID, icon: "house.fill", color: .teal, config: &config)
        #expect(config.mode(withID: AlarmMode.defaultID)?.icon == "house.fill")
        #expect(config.mode(withID: AlarmMode.defaultID)?.resolvedColor == .teal)
    }

    @Test("the offered icons and colors are as listed")
    func choices() {
        #expect(AlarmMode.iconChoices.count == 20)
        #expect(Set(AlarmMode.iconChoices).count == 20)
        #expect(AlarmModeColor.choices.map(\.rawValue) == ["indigo", "purple", "pink", "red", "orange", "yellow", "green", "teal", "blue", "gray"])
    }
}
