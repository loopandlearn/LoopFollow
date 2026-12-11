// LoopFollow
// AlarmModeTests.swift

import Foundation
@testable import LoopFollow
import Testing

@Suite(.serialized)
struct AlarmModeTests {
    private static let weekendID = "5B0E2F4A-0000-4000-8000-000000000001"

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date())!
    }

    private func clockConfig(source: AlarmModeSource? = nil) -> AlarmConfiguration {
        var c = AlarmConfiguration.default
        c.dayStart = TimeOfDay(hour: 7, minute: 0)
        c.nightStart = TimeOfDay(hour: 22, minute: 0)
        c.modeSource = source
        return c
    }

    private func focusConfig(withWeekend: Bool = false) -> AlarmConfiguration {
        var c = clockConfig()
        var alarms: [Alarm] = []
        AlarmModeEditing.switchToFocus(config: &c, alarms: &alarms)
        if withWeekend {
            c.modes?.append(AlarmMode(id: Self.weekendID, name: "Weekend", icon: "sun.max"))
        }
        return c
    }

    private func lowData(endingAt now: Date) -> AlarmData {
        let readings = [60, 60, 60].enumerated().map { i, v in
            GlucoseValue(sgv: v, date: now.addingTimeInterval(-Double(2 - i) * 300))
        }
        return AlarmData.withGlucose(readings: readings)
    }

    /// Every combination of options the editors allow.
    private static var allowedCombinations: [(ActiveOption, PlaySoundOption, RepeatSoundOption)] {
        ActiveOption.allCases.flatMap { active in
            PlaySoundOption.allowed(for: active).flatMap { play in
                RepeatSoundOption.allowed(for: active).map { (active, play, $0) }
            }
        }
    }

    private func alarm(_ active: ActiveOption, _ play: PlaySoundOption, _ repeatOption: RepeatSoundOption) -> Alarm {
        var alarm = Alarm.low(belowBG: 80, persistentMinutes: 0)
        alarm.activeOption = active
        alarm.playSoundOption = play
        alarm.repeatSoundOption = repeatOption
        return alarm
    }

    // MARK: - Pre-fill and projection

    @Test("pre-fill followed by projection keeps every allowed option combination")
    func prefillThenProjectionIsIdentity() {
        for (active, play, repeatOption) in Self.allowedCombinations {
            let original = alarm(active, play, repeatOption)
            var config = clockConfig()
            var alarms = [original]
            AlarmModeEditing.switchToFocus(config: &config, alarms: &alarms)
            var focused = alarms[0]

            #expect(focused.modeLevels?[AlarmMode.defaultID] == original.clockLevel(night: false))
            #expect(focused.modeLevels?[AlarmMode.nightID] == original.clockLevel(night: true))

            focused.setLevel(focused.level(inMode: AlarmMode.defaultID), inMode: AlarmMode.defaultID, config: config)
            #expect(focused.activeOption == active, "\(active) \(play) \(repeatOption)")
            #expect(focused.playSoundOption == play, "\(active) \(play) \(repeatOption)")
            #expect(focused.repeatSoundOption == repeatOption, "\(active) \(play) \(repeatOption)")
        }
    }

    @Test("projection of any Default and Night levels gives those levels by day and by night")
    func projectionGivesLevels() {
        let config = focusConfig()
        for day in AlarmModeLevel.allCases {
            for night in AlarmModeLevel.allCases {
                var a = alarm(.always, .always, .always)
                a.setLevel(day, inMode: AlarmMode.defaultID, config: config)
                a.setLevel(night, inMode: AlarmMode.nightID, config: config)
                #expect(PlaySoundOption.allowed(for: a.activeOption).contains(a.playSoundOption))
                #expect(RepeatSoundOption.allowed(for: a.activeOption).contains(a.repeatSoundOption))
                if day == .off, night == .off {
                    #expect(a.activeOption == .always)
                    #expect(a.playSoundOption == .never)
                    #expect(a.repeatSoundOption == .never)
                } else {
                    #expect(a.clockLevel(night: false) == day, "\(day) \(night)")
                    #expect(a.clockLevel(night: true) == night, "\(day) \(night)")
                }
            }
        }
    }

    @Test("projection after level edits")
    func projectionAfterEdits() {
        let config = focusConfig()
        var a = alarm(.always, .always, .always)
        a.setLevel(.off, inMode: AlarmMode.nightID, config: config)
        #expect((a.activeOption, a.playSoundOption, a.repeatSoundOption) == (.day, .day, .day))

        a.setLevel(.silent, inMode: AlarmMode.defaultID, config: config)
        a.setLevel(.repeat, inMode: AlarmMode.nightID, config: config)
        #expect((a.activeOption, a.playSoundOption, a.repeatSoundOption) == (.always, .night, .night))
    }

    @Test("deleting Night projects Default at both times and removes its levels")
    func projectionAfterDeletingNight() {
        var config = focusConfig(withWeekend: true)
        var a = alarm(.always, .always, .always)
        a.setLevel(.silent, inMode: AlarmMode.nightID, config: config)
        #expect(a.playSoundOption == .day)
        var alarms = [a]
        AlarmModeEditing.deleteMode(AlarmMode.nightID, config: &config, alarms: &alarms)
        #expect(!config.hasNight)
        #expect(alarms[0].modeLevels?[AlarmMode.nightID] == nil)
        #expect(alarms[0].clockLevel(night: true) == .repeat)
        #expect(alarms[0].playSoundOption == .always)

        AlarmModeEditing.deleteMode(AlarmMode.defaultID, config: &config, alarms: &alarms)
        #expect(config.allModes.contains { $0.isDefault })
    }

    @Test("switching back to Focus keeps other modes and their levels")
    func switchKeepsOtherModes() {
        var config = focusConfig(withWeekend: true)
        var a = alarm(.always, .always, .always)
        a.setLevel(.off, inMode: Self.weekendID, config: config)
        var alarms = [a]
        AlarmModeEditing.switchToClock(config: &config, alarms: &alarms)
        #expect(!config.usesFocus)
        AlarmModeEditing.switchToFocus(config: &config, alarms: &alarms)
        #expect(config.allModes.map(\.id) == [AlarmMode.defaultID, AlarmMode.nightID, Self.weekendID])
        #expect(alarms[0].level(inMode: Self.weekendID) == .off)
    }

    @Test("a new mode copies Default's levels")
    func addModeCopiesDefault() {
        var config = focusConfig()
        var a = alarm(.always, .always, .always)
        a.setLevel(.silent, inMode: AlarmMode.defaultID, config: config)
        var alarms = [a]
        let mode = AlarmModeEditing.addMode(named: "School", config: &config, alarms: &alarms)
        #expect(mode != nil)
        #expect(alarms[0].level(inMode: mode!.id) == .silent)
        #expect(alarms[0].level(inMode: AlarmMode.nightID) == .repeat)
    }

    // MARK: - Level lookup

    @Test("mode lookup: known id, unknown id and none")
    func modeLookup() {
        let config = focusConfig(withWeekend: true)
        #expect(config.resolvedModeID(Self.weekendID) == Self.weekendID)
        #expect(config.resolvedModeID(AlarmMode.nightID) == AlarmMode.nightID)
        #expect(config.resolvedModeID("deleted-mode") == AlarmMode.defaultID)
        #expect(config.resolvedModeID(nil) == AlarmMode.defaultID)
    }

    @Test("level lookup: mode entry, else Default entry, else repeat; never off when missing")
    func levelLookup() {
        var a = alarm(.day, .day, .never)
        a.modeLevels = [AlarmMode.defaultID: .off, AlarmMode.nightID: .silent]
        #expect(a.level(inMode: AlarmMode.nightID) == .silent)
        #expect(a.level(inMode: Self.weekendID) == .off)

        a.modeLevels = [AlarmMode.nightID: .off]
        #expect(a.level(inMode: AlarmMode.defaultID) == .repeat)
        #expect(a.level(inMode: Self.weekendID) == .repeat)

        a.modeLevels = nil
        for id in [AlarmMode.defaultID, AlarmMode.nightID, Self.weekendID] {
            #expect(a.level(inMode: id) == .repeat)
        }
    }

    @Test("an alarm without levels gets the levels of its clock options")
    func fillsMissingLevels() {
        let config = focusConfig(withWeekend: true)
        let a = alarm(.day, .day, .never)
        let filled = AlarmModeEditing.filledLevels([a], config: config)
        #expect(filled?[0].modeLevels == [AlarmMode.defaultID: .once, AlarmMode.nightID: .off])
        #expect(filled?[0].level(inMode: Self.weekendID) == .once)
        #expect(AlarmModeEditing.filledLevels([a], config: clockConfig()) == nil)
        #expect(AlarmModeEditing.filledLevels(filled ?? [], config: config) == nil)
    }

    // MARK: - Evaluation

    @Test("Clock: results do not depend on mode levels or a stored mode list")
    func clockUnchanged() {
        var withModes = clockConfig(source: .clock)
        withModes.modes = [.builtInDefault, .night]
        for (active, play, repeatOption) in Self.allowedCombinations {
            let plain = alarm(active, play, repeatOption)
            var levelled = plain
            levelled.modeLevels = [AlarmMode.defaultID: .off, AlarmMode.nightID: .off]
            for now in [at(12), at(23), at(3)] {
                let expected = LowBGCondition().shouldFire(alarm: plain, data: lowData(endingAt: now), now: now, config: clockConfig())
                for config in [clockConfig(), clockConfig(source: .clock), withModes] {
                    for focusID in [nil, AlarmMode.nightID] {
                        #expect(LowBGCondition().shouldFire(alarm: levelled, data: lowData(endingAt: now), now: now, config: config, focusModeID: focusID) == expected)
                    }
                }
            }
        }
    }

    @Test("Clock: the stored configuration and alarms encode without mode keys")
    func clockEncodesNoModeKeys() throws {
        let config = try JSONSerialization.jsonObject(with: JSONEncoder().encode(AlarmConfiguration.default)) as? [String: Any]
        #expect(config?["modeSource"] == nil)
        #expect(config?["modes"] == nil)
        let alarm = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Alarm(type: .high))) as? [String: Any]
        #expect(alarm?["modeLevels"] == nil)
    }

    @Test("Focus: the level in the current mode gates firing")
    func focusGatesFiring() {
        let config = focusConfig(withWeekend: true)
        var a = alarm(.always, .always, .always)
        a.setLevel(.off, inMode: Self.weekendID, config: config)
        a.setLevel(.silent, inMode: AlarmMode.nightID, config: config)
        let now = at(12)
        let data = lowData(endingAt: now)
        #expect(!LowBGCondition().shouldFire(alarm: a, data: data, now: now, config: config, focusModeID: Self.weekendID))
        #expect(LowBGCondition().shouldFire(alarm: a, data: data, now: now, config: config, focusModeID: AlarmMode.nightID))
        #expect(LowBGCondition().shouldFire(alarm: a, data: data, now: now, config: config, focusModeID: nil))
        #expect(LowBGCondition().shouldFire(alarm: a, data: data, now: now, config: config, focusModeID: "deleted-mode"))
    }

    @Test("Focus: time of day does not matter")
    func focusIgnoresClock() {
        let config = focusConfig()
        var a = alarm(.day, .day, .day)
        a.setLevel(a.level(inMode: AlarmMode.defaultID), inMode: AlarmMode.defaultID, config: config)
        let night = at(3)
        #expect(LowBGCondition().shouldFire(alarm: a, data: lowData(endingAt: night), now: night, config: config, focusModeID: nil))
        #expect(!LowBGCondition().shouldFire(alarm: a, data: lowData(endingAt: night), now: night, config: config, focusModeID: AlarmMode.nightID))
    }

    @Test("a waiting alarm fires after a mode change, without being snoozed")
    func waitingAlarmFiresAfterModeChange() {
        let config = focusConfig()
        var a = alarm(.always, .always, .always)
        a.setLevel(.off, inMode: AlarmMode.defaultID, config: config)
        let now = at(12)
        let data = lowData(endingAt: now)
        #expect(!LowBGCondition().shouldFire(alarm: a, data: data, now: now, config: config, focusModeID: nil))
        #expect(a.snoozedUntil == nil)
        let later = now.addingTimeInterval(60)
        #expect(LowBGCondition().shouldFire(alarm: a, data: data, now: later, config: config, focusModeID: AlarmMode.nightID))
    }

    @Test("Temporary alarms ignore modes and are never off")
    func temporaryIgnoresModes() {
        let config = focusConfig(withWeekend: true)
        var a = Alarm(type: .temporary)
        a.belowBG = 80
        a.aboveBG = nil
        a.activeOption = .night
        a.setLevel(.silent, inMode: Self.weekendID, config: config)
        #expect(a.level(inMode: Self.weekendID) == .silent)
        #expect(a.modeLevels == [AlarmMode.defaultID: .silent])
        let now = at(12)
        for id in [nil, AlarmMode.nightID, Self.weekendID] {
            #expect(TemporaryCondition().shouldFire(alarm: a, data: lowData(endingAt: now), now: now, config: config, focusModeID: id))
        }
        a.modeLevels = [AlarmMode.defaultID: .off]
        #expect(a.level(inMode: AlarmMode.nightID) == .repeat)
        a.modeLevels = nil
        #expect(a.level(inMode: Self.weekendID) == .repeat)
    }

    // MARK: - Sound across a mode change

    @Test("sound follows the level of the current alarm")
    func soundRule() {
        #expect(AlarmModeSoundRule.action(firedWith: .silent, now: .once) == .sound)
        #expect(AlarmModeSoundRule.action(firedWith: .silent, now: .repeat) == .sound)
        #expect(AlarmModeSoundRule.action(firedWith: .repeat, now: .silent) == .quiet)
        #expect(AlarmModeSoundRule.action(firedWith: .once, now: .silent) == .quiet)
        #expect(AlarmModeSoundRule.action(firedWith: .once, now: .repeat) == .none)
        #expect(AlarmModeSoundRule.action(firedWith: .repeat, now: .once) == .none)
        #expect(AlarmModeSoundRule.action(firedWith: .repeat, now: .off) == .stop)
        #expect(AlarmModeSoundRule.action(firedWith: .silent, now: .off) == .stop)
        #expect(AlarmModeSoundRule.action(firedWith: nil, now: .off) == .stop)
        #expect(AlarmModeSoundRule.action(firedWith: nil, now: .repeat) == .none)
        #expect(AlarmModeSoundRule.action(firedWith: .silent, now: .silent) == .none)
    }

    // MARK: - Decoding

    /// The alarm as stored, with keys replaced or added.
    private func alarmJSON(_ alarm: Alarm, _ extra: [String: Any] = [:]) throws -> Data {
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(alarm)) as? [String: Any])
        object.merge(extra) { _, new in new }
        return try JSONSerialization.data(withJSONObject: object)
    }

    @Test("old stored alarms and configurations decode without modes")
    func decodesOldData() throws {
        var storedAlarm = Alarm(type: .high)
        storedAlarm.activeOption = .day
        storedAlarm.playSoundOption = .day
        storedAlarm.repeatSoundOption = .never
        let alarm = try JSONDecoder().decode(Alarm.self, from: alarmJSON(storedAlarm))
        #expect(alarm.modeLevels == nil)
        #expect(alarm.activeOption == .day)

        let stored = try JSONEncoder().encode(AlarmConfiguration.default)
        var object = try #require(JSONSerialization.jsonObject(with: stored) as? [String: Any])
        object.removeValue(forKey: "modeSource")
        object.removeValue(forKey: "modes")
        let config = try JSONDecoder().decode(AlarmConfiguration.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(config.modeSource == nil)
        #expect(config.modes == nil)
        #expect(!config.usesFocus)
    }

    @Test("unknown levels decode as repeat and unknown sources as clock")
    func decodesUnknownValues() throws {
        let alarm = try JSONDecoder().decode(Alarm.self, from: alarmJSON(Alarm(type: .high), ["modeLevels": ["default": "loud", "night": "silent"]]))
        #expect(alarm.modeLevels == [AlarmMode.defaultID: .repeat, AlarmMode.nightID: .silent])

        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(AlarmConfiguration.default)) as? [String: Any])
        object["modeSource"] = "calendar"
        object["modes"] = [["id": "default", "name": "Default", "icon": "bell"], ["id": "x", "name": "X"]]
        let config = try JSONDecoder().decode(AlarmConfiguration.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(config.modeSource == .clock)
        #expect(!config.usesFocus)
        #expect(config.modes?.count == 2)
    }

    @Test("an export in Focus round-trips modes, levels and the projection")
    func exportRoundTrip() throws {
        var config = focusConfig(withWeekend: true)
        var alarms = [alarm(.always, .always, .always)]
        AlarmModeEditing.switchToFocus(config: &config, alarms: &alarms)
        alarms[0].setLevel(.silent, inMode: AlarmMode.nightID, config: config)
        let export = AlarmSettingsExport(version: "1", alarms: alarms, alarmConfiguration: config)
        let decoded = try JSONDecoder().decode(AlarmSettingsExport.self, from: JSONEncoder().encode(export))
        #expect(decoded.alarms == alarms)
        #expect(decoded.alarmConfiguration == config)
        #expect(decoded.alarms[0].playSoundOption == .day)
    }

    @Test("the App Group gets every mode with its icon and color; the Focus filter offers all but Default")
    func sharedModes() {
        let config = focusConfig(withWeekend: true)
        let shared = AlarmModeMonitor.sharedModes(config)
        #expect(shared.map(\.id) == [AlarmMode.defaultID, AlarmMode.nightID, Self.weekendID])
        #expect(shared[1].icon == "moon.fill")
        #expect(shared[1].color == "indigo")
        #expect(shared.filter { !$0.isDefault }.map(\.id) == [AlarmMode.nightID, Self.weekendID])
        #expect(AlarmModeMonitor.sharedModes(clockConfig()).isEmpty)
    }

    @Test("the Live Activity reads the App Group under the names the app and the filter write")
    func sharedNames() {
        #expect(AlarmModeBadgeStore.fileName == AlarmModeStore.fileName)
        #expect(AlarmModeBadgeStore.focusModeIDKey == AlarmModeSignal.focusModeIDKey)
        #expect(AlarmModeBadgeStore.followsFocusKey == AlarmModeSignal.followsFocusKey)
        #expect(AlarmModeBadgeStore.defaultModeID == AlarmMode.defaultID)
        #expect(AlarmModeStore.groupID == AppGroupID.current())
    }

    @Test("the Live Activity's badge is the selected mode's, else Default's, and none from a file without icons")
    func badgeFromFile() throws {
        let config = focusConfig(withWeekend: true)
        let data = try JSONEncoder().encode(AlarmModeMonitor.sharedModes(config))
        #expect(AlarmModeBadgeStore.badge(for: AlarmMode.nightID, modesFile: data) == AlarmModeBadge(name: "Night", symbol: "moon.fill", color: "indigo"))
        #expect(AlarmModeBadgeStore.badge(for: nil, modesFile: data)?.name == "Default")
        #expect(AlarmModeBadgeStore.badge(for: "gone", modesFile: data)?.symbol == "bell.fill")
        #expect(AlarmModeBadgeStore.badge(for: AlarmMode.nightID, modesFile: Data(#"[{"id":"night","name":"Night"}]"#.utf8)) == nil)
        #expect(AlarmModeBadgeStore.badge(for: nil, modesFile: Data("garbage".utf8)) == nil)
    }

    @Test("a mode file written without icons and colors still reads")
    func oldModeFile() throws {
        let items = try JSONDecoder().decode([AlarmModeItem].self, from: Data(#"[{"id":"night","name":"Night"}]"#.utf8))
        #expect(items == [AlarmModeItem(id: "night", name: "Night")])
    }

    // MARK: - Lenient decoding

    @Test("a mode without an id is dropped, and bad levels and sources never fail the configuration")
    func lenientDecoding() throws {
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(AlarmConfiguration.default)) as? [String: Any])
        object["modeSource"] = 7
        object["modes"] = [["id": "default", "name": "Default"], ["name": "No id"], ["id": ""], ["id": 5], "text",
                           ["id": "w", "name": 3, "icon": false]]
        let config = try JSONDecoder().decode(AlarmConfiguration.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(config.modeSource == .clock)
        #expect(!config.usesFocus)
        #expect(config.modes?.map(\.id) == ["default", "w"])
        #expect(config.modes?.last?.name == "w")

        object["modeSource"] = "focus"
        object["modes"] = "not a list"
        let other = try JSONDecoder().decode(AlarmConfiguration.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(other.modeSource == .focus)
        #expect(other.modes == nil)

        let alarm = try JSONDecoder().decode(Alarm.self, from: alarmJSON(Alarm(type: .high), ["modeLevels": ["default": 3, "night": NSNull(), "x": "off"]]))
        #expect(alarm.modeLevels == [AlarmMode.defaultID: .repeat, AlarmMode.nightID: .repeat, "x": .off])
        let broken = try JSONDecoder().decode(Alarm.self, from: alarmJSON(Alarm(type: .high), ["modeLevels": "off"]))
        #expect(broken.modeLevels == nil)
    }

    // MARK: - Imports

    @Test("an import without Focus keeps this phone's Focus and modes, and fills the imported alarms' levels")
    func importIntoFocus() {
        let local = focusConfig(withWeekend: true)
        var imported = clockConfig()
        imported.dayStart = TimeOfDay(hour: 8, minute: 0)
        var withStrayLevels = alarm(.always, .always, .always)
        withStrayLevels.modeLevels = ["elsewhere": .off, Self.weekendID: .silent]
        let (config, alarms) = AlarmModeEditing.imported(imported, alarms: [alarm(.day, .day, .never), withStrayLevels], into: local)
        #expect(config.usesFocus)
        #expect(config.modes == local.modes)
        #expect(config.dayStart == TimeOfDay(hour: 8, minute: 0))
        #expect(alarms[0].modeLevels == [AlarmMode.defaultID: .once, AlarmMode.nightID: .off])
        #expect(alarms[1].modeLevels == [Self.weekendID: .silent])
        #expect(alarms[1].level(inMode: AlarmMode.defaultID) == .repeat)
    }

    @Test("an import in Focus, or into a phone on the clock, is taken as it is")
    func importTakenAsIs() {
        let focus = focusConfig(withWeekend: true)
        let plain = [alarm(.day, .day, .never)]
        let (fromFocus, focusAlarms) = AlarmModeEditing.imported(focusConfig(), alarms: plain, into: focus)
        #expect(fromFocus == focusConfig())
        #expect(focusAlarms == plain)
        let (onClock, clockAlarms) = AlarmModeEditing.imported(focus, alarms: plain, into: clockConfig())
        #expect(onClock == focus)
        #expect(clockAlarms == plain)
        let (clockIntoClock, _) = AlarmModeEditing.imported(clockConfig(), alarms: plain, into: clockConfig())
        #expect(clockIntoClock == clockConfig())
    }

    // MARK: - Snoozed alarms

    @Test("a snoozed alarm holds back its type, except while it is off in the current mode")
    func snoozedAlarmHoldsBack() {
        let config = focusConfig(withWeekend: true)
        var a = alarm(.always, .always, .always)
        a.setLevel(.off, inMode: Self.weekendID, config: config)
        #expect(AlarmModeEditing.snoozedAlarmHoldsBackItsType(a, config: config, focusModeID: nil))
        #expect(!AlarmModeEditing.snoozedAlarmHoldsBackItsType(a, config: config, focusModeID: Self.weekendID))
        #expect(AlarmModeEditing.snoozedAlarmHoldsBackItsType(a, config: clockConfig(), focusModeID: Self.weekendID))
        var clockOff = alarm(.day, .day, .day)
        clockOff.modeLevels = [AlarmMode.defaultID: .off]
        #expect(AlarmModeEditing.snoozedAlarmHoldsBackItsType(clockOff, config: clockConfig(source: .clock), focusModeID: nil))
    }

    // MARK: - LF Hub

    @Test("the hub's answer to a mode report")
    func modeReportOutcome() {
        func data(_ object: [String: Any]) -> Data { try! JSONSerialization.data(withJSONObject: object) }
        #expect(AlarmModeReporter.outcome(status: 200, data: data(["applied": true])) == .applied)
        #expect(AlarmModeReporter.outcome(status: 200, data: data(["modeId": "night"])) == .applied)
        #expect(AlarmModeReporter.outcome(status: 200, data: data(["applied": false])) == .notApplied)
        #expect(AlarmModeReporter.outcome(status: 404, data: data(["status": 404, "detail": "unknown mode token"])) == .tokenUnknown)
        #expect(AlarmModeReporter.outcome(status: 404, data: Data("<html>".utf8)) == .failed("HTTP 404", retryable: false))
        #expect(AlarmModeReporter.outcome(status: 503, data: Data()) == .failed("HTTP 503", retryable: true))
        #expect(AlarmModeReporter.outcome(status: 429, data: Data()).needsResend)
        #expect(!AlarmModeReporter.outcome(status: 400, data: Data()).needsResend)
        #expect(AlarmModeReporter.Outcome.tokenUnknown.needsResend)
        #expect(!AlarmModeReporter.Outcome.notApplied.needsResend)
    }

    @Test("the phone and the hub differ only after two minutes")
    func hubModeDiffers() {
        let now = Date()
        #expect(!AlarmModeMonitor.modesDiffer(phone: "night", hub: "night", phoneChangedAt: now, now: now))
        #expect(!AlarmModeMonitor.modesDiffer(phone: AlarmMode.defaultID, hub: nil, phoneChangedAt: nil, now: now))
        #expect(!AlarmModeMonitor.modesDiffer(phone: "night", hub: nil, phoneChangedAt: now.addingTimeInterval(-60), now: now))
        #expect(AlarmModeMonitor.modesDiffer(phone: "night", hub: nil, phoneChangedAt: now.addingTimeInterval(-180), now: now))
    }

    @Test("a read that does not finish times out")
    func readTimesOut() async {
        let started = Date()
        do {
            _ = try await AlarmModeMonitor.withTimeout(0.2) { () async throws -> String? in
                try await Task.sleep(nanoseconds: 5_000_000_000)
                return "late"
            }
            Issue.record("expected a timeout")
        } catch {
            #expect(error is AlarmModeMonitor.TimedOut)
        }
        #expect(Date().timeIntervalSince(started) < 2)
        let value = try? await AlarmModeMonitor.withTimeout(2) { () async throws -> String? in "night" }
        #expect(value == "night")
    }

    @Test("a pending report is cleared only by a report at least as new")
    func pendingReport() {
        let saved = AlarmModeSignal.pendingReport
        defer { AlarmModeSignal.pendingReport = saved }
        let at = Date()
        AlarmModeSignal.pendingReport = .init(modeID: "night", reportedAt: at)
        guard AlarmModeSignal.pendingReport != nil else { return }
        AlarmModeSignal.clearPendingReport(notNewerThan: at.addingTimeInterval(-1))
        #expect(AlarmModeSignal.pendingReport?.modeID == "night")
        AlarmModeSignal.clearPendingReport(notNewerThan: at)
        #expect(AlarmModeSignal.pendingReport == nil)
    }

    @Test("leaving Focus makes an alarm that is off in Default and Night active at all hours with sound")
    func switchToDayAndNightActivatesAlarmsOffInBoth() {
        var config = focusConfig(withWeekend: true)
        var offEverywhere = alarm(.always, .always, .always)
        offEverywhere.setLevel(.off, inMode: AlarmMode.defaultID, config: config)
        offEverywhere.setLevel(.off, inMode: AlarmMode.nightID, config: config)
        offEverywhere.setLevel(.off, inMode: Self.weekendID, config: config)
        var onceOnWeekends = offEverywhere
        onceOnWeekends.setLevel(.once, inMode: Self.weekendID, config: config)
        var overrideStart = Alarm(type: .overrideStart)
        overrideStart.modeLevels = [AlarmMode.defaultID: .off, AlarmMode.nightID: .off]
        var dayOnly = alarm(.always, .always, .always)
        dayOnly.setLevel(.off, inMode: AlarmMode.nightID, config: config)
        #expect(offEverywhere.playSoundOption == .never)

        var alarms = [offEverywhere, onceOnWeekends, overrideStart, dayOnly]
        AlarmModeEditing.switchToClock(config: &config, alarms: &alarms)
        #expect(config.modeSource == .clock)
        #expect((alarms[0].activeOption, alarms[0].playSoundOption, alarms[0].repeatSoundOption) == (.always, .always, .always))
        #expect((alarms[1].activeOption, alarms[1].playSoundOption, alarms[1].repeatSoundOption) == (.always, .always, .never))
        #expect((alarms[2].activeOption, alarms[2].playSoundOption, alarms[2].repeatSoundOption) == (.always, .always, .never))
        #expect((alarms[3].activeOption, alarms[3].playSoundOption, alarms[3].repeatSoundOption) == (.day, .day, .day))
        #expect(alarms[0].modeLevels == offEverywhere.modeLevels)
    }

    @Test("the source is shown as Day & Night and stored as clock")
    func sourceNameAndValue() throws {
        #expect(AlarmModeSource.clock.displayName == "Day & Night")
        #expect(AlarmModeSource.clock.rawValue == "clock")
        let data = try JSONEncoder().encode([AlarmModeSource.clock])
        #expect(String(decoding: data, as: UTF8.self) == "[\"clock\"]")
    }

    @Test("the hub's mode line uses the time of the last change, else the time of the report")
    func hubModeLineSince() throws {
        let config = focusConfig(withWeekend: true)
        let changed = Calendar.current.date(bySettingHour: 8, minute: 2, second: 0, of: Date())!
        let reported = Calendar.current.date(bySettingHour: 9, minute: 30, second: 0, of: Date())!
        let newer = try HubClient.decoder.decode(HubClient.Status.Mode.self, from: Data("""
        {"id":"\(Self.weekendID)","known":true,"effective":"\(Self.weekendID)","reportedAt":"\(ISO8601DateFormatter().string(from: reported))","since":"\(ISO8601DateFormatter().string(from: changed))"}
        """.utf8))
        #expect(newer.since != nil)
        #expect(AlarmModeMonitor.hubModeLine(newer, config: config) == "LF Hub has: Weekend, since \(changed.formatted(.dateTime.hour().minute()))")
        let older = HubClient.Status.Mode(id: nil, known: true, effective: AlarmMode.nightID, reportedAt: reported, receivedAt: nil)
        #expect(AlarmModeMonitor.hubModeLine(older, config: config) == "LF Hub has: Night, since \(reported.formatted(.dateTime.hour().minute()))")
    }

    @Test("an enabled alarm that is off in the current mode is shown as waiting")
    func waitingMode() {
        let config = focusConfig(withWeekend: true)
        var a = alarm(.always, .always, .always)
        a.setLevel(.off, inMode: Self.weekendID, config: config)
        #expect(AlarmModeEditing.waitingMode(of: a, config: config, focusModeID: Self.weekendID)?.name == "Weekend")
        #expect(AlarmModeEditing.waitingMode(of: a, config: config, focusModeID: nil) == nil)
        var disabled = a
        disabled.isEnabled = false
        #expect(AlarmModeEditing.waitingMode(of: disabled, config: config, focusModeID: Self.weekendID) == nil)
        #expect(AlarmModeEditing.waitingMode(of: a, config: clockConfig(), focusModeID: Self.weekendID) == nil)
    }
}
