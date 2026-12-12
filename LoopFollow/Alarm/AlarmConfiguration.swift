// LoopFollow
// AlarmConfiguration.swift

import Foundation

struct AlarmConfiguration: Codable, Equatable {
    // MARK: Core

    var snoozeUntil: Date?
    var muteUntil: Date?
    var dayStart: TimeOfDay
    var nightStart: TimeOfDay

    // MARK: System audio overrides

    var overrideSystemOutputVolume: Bool
    var forcedOutputVolume: Float // 0 … 1
    var audioDuringCalls: Bool
    var ignoreZeroBG: Bool
    var autoSnoozeCGMStart: Bool
    var enableVolumeButtonSnooze: Bool

    // MARK: Alarm modes

    /// What decides when alarms apply; nil is the clock.
    var modeSource: AlarmModeSource? = nil
    /// The alarm modes; present once Focus has been chosen.
    var modes: [AlarmMode]? = nil

    static let `default` = AlarmConfiguration(
        muteUntil: nil,
        dayStart: TimeOfDay(hour: 6, minute: 0),
        nightStart: TimeOfDay(hour: 22, minute: 0),
        overrideSystemOutputVolume: true,
        forcedOutputVolume: 0.5,
        audioDuringCalls: true,
        ignoreZeroBG: true,
        autoSnoozeCGMStart: false,
        enableVolumeButtonSnooze: false
    )

    /// Night runs from `nightStart` up to the next `dayStart`, wrapping past midnight
    /// when `nightStart` is later in the day than `dayStart`.
    func isNight(at date: Date, calendar: Calendar = .current) -> Bool {
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        let now = comps.hour! * 60 + comps.minute!
        let day = dayStart.minutesSinceMidnight
        let night = nightStart.minutesSinceMidnight
        if night >= day {
            return now >= night || now < day
        }
        return now >= night && now < day
    }
}

extension AlarmConfiguration {
    enum CodingKeys: String, CodingKey {
        case snoozeUntil, muteUntil, dayStart, nightStart
        case overrideSystemOutputVolume, forcedOutputVolume, audioDuringCalls, ignoreZeroBG
        case autoSnoozeCGMStart, enableVolumeButtonSnooze
        case modeSource, modes
    }

    /// The mode keys are read leniently: an unreadable source is the clock, and a mode
    /// that cannot be read is left out, so they never fail the configuration.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        snoozeUntil = try container.decodeIfPresent(Date.self, forKey: .snoozeUntil)
        muteUntil = try container.decodeIfPresent(Date.self, forKey: .muteUntil)
        dayStart = try container.decode(TimeOfDay.self, forKey: .dayStart)
        nightStart = try container.decode(TimeOfDay.self, forKey: .nightStart)
        overrideSystemOutputVolume = try container.decode(Bool.self, forKey: .overrideSystemOutputVolume)
        forcedOutputVolume = try container.decode(Float.self, forKey: .forcedOutputVolume)
        audioDuringCalls = try container.decode(Bool.self, forKey: .audioDuringCalls)
        ignoreZeroBG = try container.decode(Bool.self, forKey: .ignoreZeroBG)
        autoSnoozeCGMStart = try container.decode(Bool.self, forKey: .autoSnoozeCGMStart)
        enableVolumeButtonSnooze = try container.decode(Bool.self, forKey: .enableVolumeButtonSnooze)
        modeSource = try? container.decodeIfPresent(AlarmModeSource.self, forKey: .modeSource)
        modes = AlarmMode.lenientList(from: container, forKey: .modes)
    }
}
