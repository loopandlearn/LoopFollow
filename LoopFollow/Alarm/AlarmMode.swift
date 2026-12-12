// LoopFollow
// AlarmMode.swift

import Foundation

/// An alarm mode an iOS Focus can select through LoopFollow's Focus filter.
/// Default is built in: it cannot be deleted and applies whenever no Focus names a mode.
struct AlarmMode: Codable, Equatable, Identifiable {
    static let defaultID = "default"
    static let nightID = "night"
    static let maxCount = 12

    var id: String
    var name: String
    var icon: String
    /// An `AlarmModeColor` raw value; nil or unknown is the mode's own fixed color.
    var color: String?

    static let builtInDefault = AlarmMode(id: defaultID, name: "Default", icon: "bell")
    static let night = AlarmMode(id: nightID, name: "Night", icon: "moon")

    /// The icons the editor offers, close to those of iOS Focus.
    static let iconChoices = [
        "moon.fill", "bed.double.fill", "sun.max.fill", "briefcase.fill", "house.fill",
        "car.fill", "figure.run", "book.fill", "graduationcap.fill", "gamecontroller.fill",
        "airplane", "heart.fill", "leaf.fill", "bell.fill", "sparkles",
        "person.fill", "fork.knife", "music.note", "tv.fill", "cup.and.saucer.fill",
    ]

    var isDefault: Bool { id == Self.defaultID }

    init(id: String, name: String, icon: String, color: String? = nil) {
        self.id = id
        self.name = name
        self.icon = icon
        self.color = color
    }

    enum CodingKeys: String, CodingKey { case id, name, icon, color }

    /// The chosen color, else gray for Default, indigo for Night and a fixed color per mode.
    var resolvedColor: AlarmModeColor {
        if let color, let chosen = AlarmModeColor(rawValue: color) { return chosen }
        switch id {
        case Self.defaultID: return .gray
        case Self.nightID: return .indigo
        default:
            let palette: [AlarmModeColor] = [.blue, .orange, .green, .pink, .purple, .teal, .red, .mint, .cyan, .brown]
            let sum = id.unicodeScalars.reduce(0) { $0 + Int($1.value) }
            return palette[sum % palette.count]
        }
    }

    /// A mode needs a non-empty id; a missing or unreadable name or icon is filled in.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        guard !id.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: container, debugDescription: "An alarm mode needs an id")
        }
        name = (try? container.decodeIfPresent(String.self, forKey: .name)) ?? id
        icon = (try? container.decodeIfPresent(String.self, forKey: .icon)) ?? "bell"
        color = try? container.decodeIfPresent(String.self, forKey: .color)
    }

    /// Decodes a list of modes, leaving out each one that cannot be read.
    static func lenientList<K: CodingKey>(from container: KeyedDecodingContainer<K>, forKey key: K) -> [AlarmMode]? {
        (try? container.decodeIfPresent([LenientEntry].self, forKey: key))?.compactMap(\.mode)
    }

    private struct LenientEntry: Decodable {
        let mode: AlarmMode?
        init(from decoder: Decoder) throws { mode = try? AlarmMode(from: decoder) }
    }
}

/// What an alarm does in a mode. An unknown or unreadable value decodes as `repeat`,
/// so a level added later never silences an alarm.
enum AlarmModeLevel: String, CaseIterable, Codable {
    case off, silent, once, `repeat`

    init(from decoder: Decoder) throws {
        let raw = try? decoder.singleValueContainer().decode(String.self)
        self = raw.flatMap(AlarmModeLevel.init(rawValue:)) ?? .repeat
    }

    var isActive: Bool { self != .off }
    var playsSound: Bool { self == .once || self == .repeat }

    var displayName: String {
        switch self {
        case .off: return "Off"
        case .silent: return "Silent"
        case .once: return "Sound Once"
        case .repeat: return "Sound & Repeat"
        }
    }
}

/// What decides when alarms apply. An unknown or unreadable value decodes as `clock`.
enum AlarmModeSource: String, CaseIterable, Codable {
    case clock, focus

    init(from decoder: Decoder) throws {
        let raw = try? decoder.singleValueContainer().decode(String.self)
        self = raw.flatMap(AlarmModeSource.init(rawValue:)) ?? .clock
    }

    var displayName: String {
        switch self {
        case .clock: return "Day & Night"
        case .focus: return "Focus"
        }
    }
}

// MARK: - Configuration

extension AlarmConfiguration {
    /// Focus is in use. Mac Catalyst has no Focus filter and always follows the clock.
    var usesFocus: Bool {
        #if targetEnvironment(macCatalyst)
            return false
        #else
            return modeSource == .focus
        #endif
    }

    /// The configured modes with Default first; Default alone before Focus was chosen.
    var allModes: [AlarmMode] {
        var list = modes ?? []
        if !list.contains(where: \.isDefault) { list.insert(.builtInDefault, at: 0) }
        return list
    }

    var hasNight: Bool { allModes.contains { $0.id == AlarmMode.nightID } }

    /// The mode in effect for a Focus signal: the named mode when it exists, else Default.
    func resolvedModeID(_ focusModeID: String?) -> String {
        guard let id = focusModeID, allModes.contains(where: { $0.id == id }) else { return AlarmMode.defaultID }
        return id
    }

    func mode(withID id: String) -> AlarmMode? {
        allModes.first { $0.id == id }
    }
}

// MARK: - Alarm levels

extension Alarm {
    /// The level the clock options give for the day or night period.
    func clockLevel(night: Bool) -> AlarmModeLevel {
        let active: Bool
        switch activeOption {
        case .always: active = true
        case .day: active = !night
        case .night: active = night
        }
        guard active else { return .off }

        let plays: Bool
        switch playSoundOption {
        case .always: plays = true
        case .never: plays = false
        case .day: plays = !night
        case .night: plays = night
        }
        guard plays else { return .silent }

        switch repeatSoundOption {
        case .always: return .repeat
        case .never: return .once
        case .day: return night ? .once : .repeat
        case .night: return night ? .repeat : .once
        }
    }

    /// A Temporary alarm's single sound choice: its Default level, where off and a
    /// missing entry count as repeat.
    var temporaryLevel: AlarmModeLevel {
        let level = modeLevels?[AlarmMode.defaultID] ?? .repeat
        return level == .off ? .repeat : level
    }

    /// The louder of the clock's day and night levels, at least silent.
    var temporaryLevelFromClock: AlarmModeLevel {
        let levels = [clockLevel(night: false), clockLevel(night: true)]
        if levels.contains(.repeat) { return .repeat }
        if levels.contains(.once) { return .once }
        return .silent
    }

    /// The alarm's level in a mode, the same rule as LF Hub's: the mode's entry, else
    /// the Default entry, else repeat. A missing entry is never off. A Temporary alarm
    /// has one level for every mode.
    func level(inMode modeID: String) -> AlarmModeLevel {
        if type == .temporary { return temporaryLevel }
        return modeLevels?[modeID] ?? modeLevels?[AlarmMode.defaultID] ?? .repeat
    }

    /// The levels the clock options give: the day level in Default, the night level in
    /// Night. Other modes have no entry and use Default.
    func clockModeLevels(hasNight: Bool) -> [String: AlarmModeLevel] {
        if type == .temporary { return [AlarmMode.defaultID: temporaryLevelFromClock] }
        var levels = [AlarmMode.defaultID: clockLevel(night: false)]
        if hasNight { levels[AlarmMode.nightID] = clockLevel(night: true) }
        return levels
    }

    /// Gives an alarm without levels (new, or imported from a phone on Clock, Android
    /// or an older version) the levels its clock options give.
    mutating func fillModeLevelsIfMissing(hasNight: Bool) {
        if modeLevels == nil { modeLevels = clockModeLevels(hasNight: hasNight) }
    }

    /// Sets the level in one mode, fills every other configured mode with the level it
    /// has now, and rewrites the clock options as the projection.
    mutating func setLevel(_ level: AlarmModeLevel, inMode modeID: String, config: AlarmConfiguration) {
        fillModeLevelsIfMissing(hasNight: config.hasNight)
        var levels: [String: AlarmModeLevel] = [:]
        for mode in config.allModes {
            levels[mode.id] = self.level(inMode: mode.id)
        }
        if type == .temporary {
            levels = [AlarmMode.defaultID: level]
        } else {
            levels[modeID] = level
        }
        modeLevels = levels
        applyProjection(hasNight: config.hasNight)
    }

    /// Writes the clock options so that they give Default by day and Night by night
    /// (Default at both when there is no Night). Options that already give those
    /// levels are kept as they are.
    mutating func applyProjection(hasNight: Bool) {
        let day = level(inMode: AlarmMode.defaultID)
        let night = hasNight ? level(inMode: AlarmMode.nightID) : day
        guard clockLevel(night: false) != day || clockLevel(night: true) != night else { return }

        func option(_ dayOn: Bool, _ nightOn: Bool) -> String {
            switch (dayOn, nightOn) {
            case (true, true): return "always"
            case (true, false): return "day"
            case (false, true): return "night"
            case (false, false): return "never"
            }
        }

        if !day.isActive, !night.isActive {
            activeOption = .always
            playSoundOption = .never
            repeatSoundOption = .never
            return
        }
        activeOption = ActiveOption(rawValue: option(day.isActive, night.isActive)) ?? .always
        playSoundOption = PlaySoundOption(rawValue: option(day.playsSound, night.playsSound)) ?? .always
        repeatSoundOption = RepeatSoundOption(rawValue: option(day == .repeat, night == .repeat)) ?? .always
    }
}

// MARK: - Switching and editing modes

enum AlarmModeEditing {
    /// While alarms follow a Focus, gives every alarm without levels the levels its
    /// clock options give. Returns nil when nothing changes.
    static func filledLevels(_ alarms: [Alarm], config: AlarmConfiguration) -> [Alarm]? {
        guard config.usesFocus, alarms.contains(where: { $0.modeLevels == nil }) else { return nil }
        return alarms.map { alarm in
            var alarm = alarm
            alarm.fillModeLevelsIfMissing(hasNight: config.hasNight)
            return alarm
        }
    }

    /// The configuration and alarms an import gives this phone. A phone that follows a
    /// Focus keeps its modes when the import does not follow one; the imported alarms
    /// then get levels from their clock options, and levels for modes this phone does
    /// not have are dropped. Otherwise the import is taken as it is.
    static func imported(_ config: AlarmConfiguration, alarms: [Alarm],
                         into local: AlarmConfiguration) -> (AlarmConfiguration, [Alarm])
    {
        guard local.usesFocus, config.modeSource != .focus else { return (config, alarms) }
        var merged = config
        merged.modeSource = local.modeSource
        merged.modes = local.modes
        let known = Set(merged.allModes.map(\.id))
        let adjusted = alarms.map { alarm in
            var alarm = alarm
            alarm.modeLevels = alarm.modeLevels?.filter { known.contains($0.key) }
            if alarm.modeLevels?.isEmpty == true { alarm.modeLevels = nil }
            alarm.fillModeLevelsIfMissing(hasNight: merged.hasNight)
            return alarm
        }
        return (merged, adjusted)
    }

    /// The current mode when an enabled alarm is off in it and waits (Focus only).
    static func waitingMode(of alarm: Alarm, config: AlarmConfiguration, focusModeID: String?) -> AlarmMode? {
        guard config.usesFocus, alarm.isEnabled, alarm.type != .temporary else { return nil }
        let id = config.resolvedModeID(focusModeID)
        guard !alarm.level(inMode: id).isActive else { return nil }
        return config.mode(withID: id)
    }

    /// Whether a snoozed alarm holds back lower alarms of its type: always under the
    /// clock, and under a Focus only while it applies in the current mode.
    static func snoozedAlarmHoldsBackItsType(_ alarm: Alarm, config: AlarmConfiguration, focusModeID: String?) -> Bool {
        guard config.usesFocus, alarm.type != .temporary else { return true }
        return alarm.level(inMode: config.resolvedModeID(focusModeID)).isActive
    }

    /// Clock → Focus: Default and Night are created if missing, and every alarm gets
    /// its day level in Default and its night level in Night. Other modes and their
    /// levels are kept. The clock options are left as they are.
    static func switchToFocus(config: inout AlarmConfiguration, alarms: inout [Alarm]) {
        var modes = config.modes ?? []
        if !modes.contains(where: \.isDefault) { modes.insert(.builtInDefault, at: 0) }
        if !modes.contains(where: { $0.id == AlarmMode.nightID }) {
            let index = (modes.firstIndex(where: \.isDefault) ?? 0) + 1
            modes.insert(.night, at: index)
        }
        config.modes = modes
        config.modeSource = .focus

        for index in alarms.indices {
            var levels = alarms[index].type == .temporary ? [:] : alarms[index].modeLevels ?? [:]
            levels.merge(alarms[index].clockModeLevels(hasNight: true)) { _, clock in clock }
            alarms[index].modeLevels = levels
        }
    }

    /// Focus → day and night: the clock options hold the projection. An alarm that is
    /// off in both Default and Night becomes active at all hours with sound, repeating
    /// unless its loudest level in another mode is sound once or it offers no repeat.
    static func switchToClock(config: inout AlarmConfiguration, alarms: inout [Alarm]) {
        let hasNight = config.hasNight
        for index in alarms.indices where alarms[index].type != .temporary {
            let alarm = alarms[index]
            let night = hasNight ? alarm.level(inMode: AlarmMode.nightID) : alarm.level(inMode: AlarmMode.defaultID)
            guard !alarm.level(inMode: AlarmMode.defaultID).isActive, !night.isActive else { continue }
            let levels = config.allModes.map { alarm.level(inMode: $0.id) }
            let repeats = !alarm.type.announcesSingleEvent && (levels.contains(.repeat) || !levels.contains(.once))
            alarms[index].activeOption = .always
            alarms[index].playSoundOption = .always
            alarms[index].repeatSoundOption = repeats ? .always : .never
        }
        config.modeSource = .clock
    }

    /// Adds a mode whose levels copy those of `source` in every alarm.
    @discardableResult
    static func addMode(named name: String, icon: String = "bell", color: AlarmModeColor? = nil,
                        copying source: String = AlarmMode.defaultID,
                        config: inout AlarmConfiguration, alarms: inout [Alarm]) -> AlarmMode?
    {
        var modes = config.allModes
        guard modes.count < AlarmMode.maxCount else { return nil }
        let mode = AlarmMode(id: UUID().uuidString, name: name, icon: icon, color: color?.rawValue)
        for index in alarms.indices where alarms[index].type != .temporary {
            alarms[index].fillModeLevelsIfMissing(hasNight: config.hasNight)
            var levels: [String: AlarmModeLevel] = [:]
            for existing in modes {
                levels[existing.id] = alarms[index].level(inMode: existing.id)
            }
            levels[mode.id] = alarms[index].level(inMode: source)
            alarms[index].modeLevels = levels
        }
        modes.append(mode)
        config.modes = modes
        return mode
    }

    /// A mode name without surrounding whitespace; nil when empty.
    static func trimmedName(_ text: String) -> String? {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    static func renameMode(_ id: String, to name: String, config: inout AlarmConfiguration) {
        var modes = config.allModes
        guard let index = modes.firstIndex(where: { $0.id == id }) else { return }
        modes[index].name = name
        config.modes = modes
    }

    /// Sets a mode's icon and color.
    static func setAppearance(_ id: String, icon: String, color: AlarmModeColor, config: inout AlarmConfiguration) {
        var modes = config.allModes
        guard let index = modes.firstIndex(where: { $0.id == id }) else { return }
        modes[index].icon = icon
        modes[index].color = color.rawValue
        config.modes = modes
    }

    /// Deletes a mode and its level in every alarm. Default cannot be deleted.
    /// Deleting Night makes the projection's night equal Default.
    static func deleteMode(_ id: String, config: inout AlarmConfiguration, alarms: inout [Alarm]) {
        guard id != AlarmMode.defaultID else { return }
        for index in alarms.indices {
            alarms[index].fillModeLevelsIfMissing(hasNight: config.hasNight)
        }
        var modes = config.allModes
        modes.removeAll { $0.id == id }
        config.modes = modes
        for index in alarms.indices {
            alarms[index].modeLevels?.removeValue(forKey: id)
            alarms[index].applyProjection(hasNight: config.hasNight)
        }
    }
}

extension AlarmType {
    /// Alarms that announce a single event and offer no repeat.
    var announcesSingleEvent: Bool {
        switch self {
        case .overrideStart, .overrideEnd, .tempTargetStart, .tempTargetEnd: return true
        default: return false
        }
    }
}

// MARK: - Sound across a mode change

/// What happens to the current alarm when its level changes between checks (Focus
/// only): off stops it, silent to sound triggers it again, sound to silent quiets it.
enum AlarmModeSoundRule {
    enum Action: Equatable { case none, sound, quiet, stop }

    static func action(firedWith previous: AlarmModeLevel?, now level: AlarmModeLevel) -> Action {
        guard level.isActive else { return .stop }
        guard let previous, previous != level else { return .none }
        if !previous.playsSound, level.playsSound { return .sound }
        if previous.playsSound, !level.playsSound { return .quiet }
        return .none
    }
}
