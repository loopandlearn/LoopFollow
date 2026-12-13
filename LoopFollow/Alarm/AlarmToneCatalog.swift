// LoopFollow
// AlarmToneCatalog.swift

import Foundation

/// How disruptive a Trio alarm sound is. Each level is its own recording, with timbre,
/// loudness and length changing together, not one recording at three volumes.
enum AlarmUrgencyLevel: String, CaseIterable, Identifiable {
    case mild
    case medium
    case harsh

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .mild: return "Mild"
        case .medium: return "Medium"
        case .harsh: return "Harsh"
        }
    }
}

/// The voices of the spoken Trio alarm sounds.
enum AlarmVoice: String, CaseIterable, Identifiable {
    case amy
    case bryce

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .amy: return "Amy"
        case .bryce: return "Bryce"
        }
    }
}

/// The Trio alarm sounds (`Resources/Alarm Sounds/`, the same recordings Trio ships).
///
/// Each set was written for one kind of alarm, so the Urgent Low set is not the High set at
/// another pitch. An alarm is offered only the sets written for it.
///
/// A Trio sound is stored as a plain `SoundFile.builtin` filename, so the picked set and
/// level are found by looking the filename back up, and nothing needs migrating.
enum AlarmToneCatalog {
    /// What a set was written for. The raw value is the filename slug.
    enum Occasion: String, CaseIterable, Identifiable {
        case urgentLow = "ulg"
        case low = "lg"
        case high = "hg"
        case fallingFast = "ff"
        case risingFast = "fr"
        case deviceCritical = "dcr"
        case deviceTimeSensitive = "dts"

        var id: String { rawValue }
    }

    /// What the settings page shows under a set once it is picked.
    enum Selector: Equatable {
        case urgency
        case voice
    }

    struct Option: Identifiable, Equatable {
        let id: String
        let displayName: String
        let sound: SoundFile
    }

    struct Entry: Identifiable, Equatable {
        let id: String
        let displayName: String
        let occasion: Occasion
        let selector: Selector
        let options: [Option]

        func option(for sound: SoundFile) -> Option? {
            options.first { $0.sound == sound }
        }

        func contains(_ sound: SoundFile) -> Bool {
            option(for: sound) != nil
        }

        /// Medium for the urgency sets, the first voice for the spoken ones.
        var defaultOption: Option {
            options.first { $0.id == AlarmUrgencyLevel.medium.rawValue } ?? options[0]
        }
    }

    // MARK: - Lookup

    static let entries: [Entry] = Occasion.allCases.flatMap { occasion in
        [
            themed("acoustic", "Acoustic", occasion),
            themed("electronic", "Electronic", occasion),
            Entry(
                id: "voice.\(occasion.rawValue)",
                displayName: "Voice",
                occasion: occasion,
                selector: .voice,
                options: AlarmVoice.allCases.map {
                    Option(
                        id: $0.rawValue,
                        displayName: $0.displayName,
                        sound: .builtin("voice_\(occasion.rawValue)_\($0.rawValue)")
                    )
                }
            ),
        ]
    }

    private static func themed(_ theme: String, _ displayName: String, _ occasion: Occasion) -> Entry {
        Entry(
            id: "\(theme).\(occasion.rawValue)",
            displayName: displayName,
            occasion: occasion,
            selector: .urgency,
            options: AlarmUrgencyLevel.allCases.map {
                Option(
                    id: $0.rawValue,
                    displayName: $0.displayName,
                    sound: .builtin("\(theme)_\(occasion.rawValue)_\($0.rawValue)")
                )
            }
        )
    }

    /// Every Trio sound, for checking that each one is bundled.
    static var allSounds: [SoundFile] {
        entries.flatMap { $0.options.map(\.sound) }
    }

    static func entries(for occasion: Occasion) -> [Entry] {
        entries.filter { $0.occasion == occasion }
    }

    static func entry(for sound: SoundFile) -> Entry? {
        guard case .builtin = sound else { return nil }
        return entries.first { $0.contains(sound) }
    }

    static func isTrioSound(_ sound: SoundFile) -> Bool {
        entry(for: sound) != nil
    }

    /// The occasion whose sets are offered on an alarm type.
    static func occasion(for type: AlarmType) -> Occasion {
        switch type {
        case .low:
            return .low
        case .high:
            return .high
        case .fastDrop:
            return .fallingFast
        case .fastRise:
            return .risingFast
        case .missedReading, .notLooping:
            return .deviceCritical
        case .temporary, .pump, .pumpBattery, .battery, .batteryDrop, .buildExpire,
             .iob, .cob, .missedBolus, .futureCarbs, .sensorChange, .pumpChange, .recBolus,
             .overrideStart, .overrideEnd, .tempTargetStart, .tempTargetEnd, .dbSize:
            return .deviceTimeSensitive
        }
    }

    /// A Low BG alarm set at or below this level (mg/dL) is an urgent low and is offered
    /// the Urgent Low sets. Trio keeps urgent low as its own alarm at 54 mg/dL by default;
    /// 55 also covers the usual CGM urgent low setting.
    static let urgentLowCutoffMgDL: Double = 55

    /// The occasion whose sets are offered on an alarm.
    static func occasion(for alarm: Alarm) -> Occasion {
        if alarm.type == .low, let level = alarm.belowBG, level <= urgentLowCutoffMgDL {
            return .urgentLow
        }
        return occasion(for: alarm.type)
    }

    /// The same set and level among another occasion's sets, so "Acoustic · Harsh" stays
    /// "Acoustic · Harsh". Nil when the sound is not a Trio sound.
    static func counterpart(of sound: SoundFile, in occasion: Occasion) -> SoundFile? {
        guard let entry = entry(for: sound), let option = entry.option(for: sound) else { return nil }
        let set = entry.id.prefix { $0 != "." }
        return entries(for: occasion)
            .first { $0.id == "\(set).\(occasion.rawValue)" }?
            .options.first { $0.id == option.id }?
            .sound
    }

    /// "Acoustic · Medium", or nil when the sound is not a Trio sound.
    static func displayName(for sound: SoundFile) -> String? {
        guard let entry = entry(for: sound), let option = entry.option(for: sound) else { return nil }
        return "\(entry.displayName) · \(option.displayName)"
    }
}
