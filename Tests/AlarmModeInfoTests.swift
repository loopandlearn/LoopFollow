// LoopFollow
// AlarmModeInfoTests.swift

import Foundation
@testable import LoopFollow
import Testing

struct AlarmModeInfoTests {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        return c
    }

    private func date(_ hour: Int, _ minute: Int, day: Int = 7) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func clockConfig() -> AlarmConfiguration {
        var c = AlarmConfiguration.default
        c.dayStart = TimeOfDay(hour: 7, minute: 0)
        c.nightStart = TimeOfDay(hour: 22, minute: 0)
        return c
    }

    @Test("Alarm Mode is the last info item and hidden by default")
    func infoTypeAppended() {
        #expect(InfoType.allCases.last == .alarmMode)
        #expect(InfoType.alarmMode.name == "Alarm Mode")
        #expect(!InfoType.alarmMode.defaultVisible)
    }

    @Test("Day & Night shows Day or Night from the day and night times")
    func clockText() {
        let config = clockConfig()
        let today = Calendar.current.startOfDay(for: Date())
        let noon = today.addingTimeInterval(12 * 3600)
        let late = today.addingTimeInterval(23 * 3600)
        #expect(AlarmModeInfoUpdater.text(config: config, focusModeID: AlarmMode.nightID, now: noon) == "Day")
        #expect(AlarmModeInfoUpdater.text(config: config, focusModeID: nil, now: late) == "Night")
    }

    @Test("Focus shows the current mode's name, Default when none or unknown")
    func focusText() {
        var config = clockConfig()
        var alarms: [Alarm] = []
        AlarmModeEditing.switchToFocus(config: &config, alarms: &alarms)
        guard config.usesFocus else { return }
        #expect(AlarmModeInfoUpdater.text(config: config, focusModeID: nil, now: Date()) == "Default")
        #expect(AlarmModeInfoUpdater.text(config: config, focusModeID: AlarmMode.nightID, now: Date()) == "Night")
        #expect(AlarmModeInfoUpdater.text(config: config, focusModeID: "gone", now: Date()) == "Default")
    }

    @Test("the row shows the mode's icon in Focus, and a sun or moon in Day & Night")
    func symbols() {
        let config = clockConfig()
        let today = Calendar.current.startOfDay(for: Date())
        #expect(AlarmModeInfoUpdater.display(config: config, focusModeID: nil, now: today.addingTimeInterval(12 * 3600)).symbol == "sun.max.fill")
        #expect(AlarmModeInfoUpdater.display(config: config, focusModeID: nil, now: today.addingTimeInterval(23 * 3600)).symbol == "moon.fill")
        var focus = config
        var alarms: [Alarm] = []
        AlarmModeEditing.switchToFocus(config: &focus, alarms: &alarms)
        guard focus.usesFocus else { return }
        AlarmModeEditing.setAppearance(AlarmMode.nightID, icon: "bed.double.fill", color: .purple, config: &focus)
        let night = AlarmModeInfoUpdater.display(config: focus, focusModeID: AlarmMode.nightID, now: Date())
        #expect(night.text == "Night")
        #expect(night.symbol == "bed.double.fill")
        #expect(night.color == .purple)
    }

    @Test("next boundary is the nearest day or night start")
    func nextBoundary() {
        let config = clockConfig()
        #expect(config.nextDayNightBoundary(after: date(12, 0), calendar: calendar) == date(22, 0))
        #expect(config.nextDayNightBoundary(after: date(23, 0), calendar: calendar) == date(7, 0, day: 8))
        #expect(config.nextDayNightBoundary(after: date(7, 0), calendar: calendar) == date(22, 0))
        #expect(config.nextDayNightBoundary(after: date(3, 30), calendar: calendar) == date(7, 0))
    }
}
