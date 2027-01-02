// LoopFollow
// AlarmToneCatalogTests.swift

import Foundation
@testable import LoopFollow
import Testing

struct AlarmToneCatalogTests {
    @Test("every Trio sound is bundled")
    func allBundled() {
        for sound in AlarmToneCatalog.allSounds {
            let name = sound.builtinName ?? ""
            #expect(Bundle.main.url(forResource: name, withExtension: "caf") != nil, "\(name).caf is missing")
        }
    }

    @Test("each sound belongs to one set")
    func noDuplicates() {
        let all = AlarmToneCatalog.allSounds
        #expect(Set(all).count == all.count)
    }

    @Test("every occasion has Acoustic, Electronic and Voice")
    func coverage() {
        for occasion in AlarmToneCatalog.Occasion.allCases {
            let ids = AlarmToneCatalog.entries(for: occasion).map(\.id)
            #expect(ids == ["acoustic.\(occasion.rawValue)", "electronic.\(occasion.rawValue)", "voice.\(occasion.rawValue)"])
        }
    }

    @Test("urgency sets have three levels, voice sets two voices")
    func optionCounts() {
        for entry in AlarmToneCatalog.entries {
            switch entry.selector {
            case .urgency: #expect(entry.options.count == AlarmUrgencyLevel.allCases.count)
            case .voice: #expect(entry.options.count == AlarmVoice.allCases.count)
            }
        }
    }

    @Test("a set starts at Medium, a voice set at the first voice")
    func defaults() {
        let acoustic = AlarmToneCatalog.entries(for: .high)[0]
        #expect(acoustic.defaultOption.sound == .builtin("acoustic_hg_medium"))
        let voice = AlarmToneCatalog.entries(for: .high)[2]
        #expect(voice.defaultOption.sound == .builtin("voice_hg_amy"))
    }

    @Test("the classic built-in list stays without the Trio sounds")
    func builtinsUnchanged() {
        #expect(!SoundFile.allBuiltins.contains(where: AlarmToneCatalog.isTrioSound))
    }

    @Test("Trio sounds show their set and level, other sounds their file name")
    func displayNames() {
        #expect(SoundFile.builtin("electronic_ulg_harsh").displayName == "Electronic · Harsh")
        #expect(SoundFile.builtin("voice_lg_bryce").displayName == "Voice · Bryce")
        #expect(SoundFile.indeed.displayName == "Indeed")
        #expect(SoundFile.custom(UUID()).displayName != "")
    }

    @Test("alarm types get the sets written for them")
    func occasionsByType() {
        #expect(AlarmToneCatalog.occasion(for: .low) == .low)
        #expect(AlarmToneCatalog.occasion(for: .high) == .high)
        #expect(AlarmToneCatalog.occasion(for: .fastDrop) == .fallingFast)
        #expect(AlarmToneCatalog.occasion(for: .fastRise) == .risingFast)
        #expect(AlarmToneCatalog.occasion(for: .missedReading) == .deviceCritical)
        #expect(AlarmToneCatalog.occasion(for: .notLooping) == .deviceCritical)
        #expect(AlarmToneCatalog.occasion(for: .pumpBattery) == .deviceTimeSensitive)
    }

    @Test("a Low BG alarm at or below 55 mg/dL gets the Urgent Low sets")
    func urgentLow() {
        var alarm = Alarm(type: .low)
        alarm.belowBG = 70
        #expect(AlarmToneCatalog.occasion(for: alarm) == .low)
        alarm.belowBG = 55
        #expect(AlarmToneCatalog.occasion(for: alarm) == .urgentLow)
        alarm.belowBG = 54
        #expect(AlarmToneCatalog.occasion(for: alarm) == .urgentLow)
    }

    @Test("a Trio sound keeps its set and level in another occasion")
    func counterpart() {
        #expect(AlarmToneCatalog.counterpart(of: .builtin("acoustic_lg_harsh"), in: .urgentLow) == .builtin("acoustic_ulg_harsh"))
        #expect(AlarmToneCatalog.counterpart(of: .builtin("voice_ulg_bryce"), in: .low) == .builtin("voice_lg_bryce"))
        #expect(AlarmToneCatalog.counterpart(of: .builtin("electronic_lg_mild"), in: .low) == .builtin("electronic_lg_mild"))
        #expect(AlarmToneCatalog.counterpart(of: .indeed, in: .urgentLow) == nil)
    }
}
