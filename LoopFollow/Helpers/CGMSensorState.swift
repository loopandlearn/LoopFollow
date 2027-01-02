// LoopFollow
// CGMSensorState.swift

import Foundation

/// A CGM state without reliable glucose, as uploaded by Loop or Trio in a
/// Nightscout note of the form "CGM: <state>". The state is the CGM kit's own
/// name, for example "temporarySensorIssue", "warmup" or ".unknown(23)".
struct CGMSensorState: Equatable, Codable {
    /// The kit's name for the state.
    let name: String
    let date: Date

    init(name: String, date: Date) {
        self.name = name
        self.date = date
    }

    /// Parses a note text; nil when the note is not a sensor-state note.
    init?(note: String, date: Date) {
        let prefix = "CGM: "
        guard note.hasPrefix(prefix) else { return nil }
        let name = String(note.dropFirst(prefix.count))
        guard !name.isEmpty, !name.contains(where: \.isWhitespace) else { return nil }
        self.init(name: name, date: date)
    }

    /// The state in plain words, e.g. "Temporary sensor issue".
    var displayName: String {
        Self.displayName(for: name)
    }

    /// The state and its time, e.g. "Temporary sensor issue at 22:33".
    var summary: String {
        "\(displayName) at \(date.formatted(date: .omitted, time: .shortened))"
    }

    /// Whether the sensor is warming up.
    var isWarmup: Bool {
        name == "warmup"
    }

    /// Whether the state ends the sensor session: the sensor, its session or
    /// its transmitter failed, e.g. "sensorFailed", "sensorFailure11" or
    /// "sessionFailedDueToTransmitterError".
    var isSensorFailure: Bool {
        ["sensorFail", "sessionFail", "transmitterFail", "sivFail"].contains { name.hasPrefix($0) }
    }

    /// When a warmup lasting `duration` ends; nil for any other state. The
    /// warmup runs from the sensor start when one is known within `duration`
    /// before the note, since the note is written at the first reading and
    /// that can come well into the warmup. Otherwise it runs from the note.
    func warmupEnd(duration: TimeInterval, sensorStart: Date?) -> Date? {
        guard isWarmup else { return nil }
        if let sensorStart, sensorStart <= date, date.timeIntervalSince(sensorStart) < duration {
            return sensorStart.addingTimeInterval(duration)
        }
        return date.addingTimeInterval(duration)
    }

    /// The state for a notification or the Live Activity, which cannot count
    /// down: a warmup still running reads "Warmup until 23:03", every other
    /// state as `summary`.
    func summary(warmupEnd: Date?, now: Date = Date()) -> String {
        guard let warmupEnd, warmupEnd > now else { return summary }
        return "\(displayName) until \(warmupEnd.formatted(date: .omitted, time: .shortened))"
    }

    /// The newest failure reported after the newest reading. Unlike `active`
    /// it looks past a later state, such as the session ending after the
    /// sensor failed. A warmup after the failure means a new sensor is
    /// already in, so that failure is over.
    static func latestFailure(in states: [CGMSensorState], latestBGDate: Date?) -> CGMSensorState? {
        let failure = states
            .filter { state in
                guard state.isSensorFailure else { return false }
                if let latestBGDate, state.date <= latestBGDate { return false }
                return true
            }
            .max { $0.date < $1.date }
        guard let failure else { return nil }
        let replaced = states.contains { $0.isWarmup && $0.date > failure.date }
        return replaced ? nil : failure
    }

    /// The newest state reported after the newest reading. A reading after a
    /// state means the CGM delivers glucose again, so that state is over.
    static func active(in states: [CGMSensorState], latestBGDate: Date?) -> CGMSensorState? {
        guard let newest = states.max(by: { $0.date < $1.date }) else { return nil }
        if let latestBGDate, newest.date <= latestBGDate {
            return nil
        }
        return newest
    }

    /// Glucose to draw a state's marker at: the last reading at or before the
    /// state, else the first reading after it. `readings` are sorted by date.
    static func anchorSGV(at date: TimeInterval, readings: [ShareGlucoseData]) -> Int? {
        if let before = readings.last(where: { $0.date <= date }) {
            return before.sgv
        }
        return readings.first?.sgv
    }

    static func displayName(for name: String) -> String {
        if name.hasPrefix(".unknown("), name.hasSuffix(")") {
            let code = name.dropFirst(".unknown(".count).dropLast()
            return "Unknown state (\(code))"
        }
        if name == "questionMarks" {
            return "Question marks (???)"
        }

        // G7SensorKit spells some names "Dueto".
        let identifier = name.replacingOccurrences(of: "Dueto", with: "DueTo")

        var words: [String] = []
        var current = ""
        var previous: Character?
        for character in identifier {
            if let previous {
                let startsWord = (character.isUppercase && (previous.isLowercase || previous.isNumber))
                    || (character.isNumber && previous.isLetter)
                if startsWord {
                    words.append(current)
                    current = ""
                }
            }
            current.append(character)
            previous = character
        }
        words.append(current)

        // Acronyms such as "BGs" keep their case.
        let normalized = words.map { word -> String in
            word.dropFirst().contains(where: \.isUppercase) ? word : word.lowercased()
        }
        guard let first = normalized.first, !first.isEmpty else { return name }
        return ([first.prefix(1).uppercased() + first.dropFirst()] + normalized.dropFirst()).joined(separator: " ")
    }
}

/// How long a sensor warms up, by sensor model.
enum CGMWarmup: Int, CaseIterable, Identifiable {
    case thirtyMinutes = 30
    case oneHour = 60
    case twoHours = 120

    var id: Int { rawValue }

    var duration: TimeInterval {
        TimeInterval(rawValue * 60)
    }

    var label: String {
        switch self {
        case .thirtyMinutes: return "30 min (Dexcom G7, ONE+, Stelo)"
        case .oneHour: return "1 hour (Dexcom G7 15 Day)"
        case .twoHours: return "2 hours (Dexcom G6, ONE)"
        }
    }

    /// The warmup of the sensor an uploader names on its readings, e.g.
    /// "Dexcom ONE+ DX02iR" or "Dexcom G6 8N1234" from Loop; nil when the
    /// name does not say which sensor it is.
    static func detect(device: String) -> CGMWarmup? {
        let name = device.lowercased()
        if name.contains("15 day") { return .oneHour }
        if name.contains("one+") || name.contains("g7") || name.contains("stelo") { return .thirtyMinutes }
        if name.contains("g6") || name.contains("g5") { return .twoHours }
        return nil
    }

    /// The warmup to count down: the one chosen in settings, or with
    /// Automatic (0 minutes) the one detected from `device`.
    static func duration(settingMinutes: Int, device: String) -> TimeInterval? {
        if settingMinutes > 0 { return TimeInterval(settingMinutes * 60) }
        return detect(device: device)?.duration
    }
}

extension CGMSensorState {
    /// When the warmup ends, with the sensor warmup chosen in settings or
    /// read from the readings; nil when neither says how long it lasts.
    var warmupEnd: Date? {
        guard let duration = CGMWarmup.duration(
            settingMinutes: Storage.shared.sensorWarmupMinutes.value,
            device: Storage.shared.cgmDeviceName.value
        ) else { return nil }
        let insertTime = Storage.shared.sageInsertTime.value
        return warmupEnd(
            duration: duration,
            sensorStart: insertTime > 0 ? Date(timeIntervalSince1970: insertTime) : nil
        )
    }

    /// `summary` for a notification or the Live Activity.
    var currentSummary: String {
        summary(warmupEnd: warmupEnd)
    }
}
