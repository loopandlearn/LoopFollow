// LoopFollow
// AlarmModeBadge.swift

import Foundation
import SwiftUI

/// The colors an alarm mode can have. `choices` are offered in the editor; the
/// other cases are the colors modes have before one is chosen.
enum AlarmModeColor: String, CaseIterable, Codable {
    case indigo, purple, pink, red, orange, yellow, green, teal, blue, gray
    case mint, cyan, brown

    static let choices: [AlarmModeColor] = [.indigo, .purple, .pink, .red, .orange, .yellow, .green, .teal, .blue, .gray]

    var color: Color {
        switch self {
        case .indigo: .indigo
        case .purple: .purple
        case .pink: .pink
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .teal: .teal
        case .blue: .blue
        case .gray: .gray
        case .mint: .mint
        case .cyan: .cyan
        case .brown: .brown
        }
    }
}

/// An alarm mode as the watch and the Live Activity show it.
struct AlarmModeBadge: Codable, Equatable {
    var name: String
    /// An SF Symbol name.
    var symbol: String
    /// An `AlarmModeColor` raw value; an unknown one shows gray.
    var color: String

    var tint: Color { AlarmModeColor(rawValue: color)?.color ?? .gray }
}

/// Reads the current alarm mode's badge from the App Group, where the app keeps the
/// modes (`AlarmModeStore`) and whether alarms follow a Focus, and the Focus filter
/// records the mode it selected (`AlarmModeSignal`).
enum AlarmModeBadgeStore {
    static let fileName = "alarm-modes.json"
    static let focusModeIDKey = "lfFocusModeId"
    static let followsFocusKey = "lfAlarmsFollowFocus"
    static let defaultModeID = "default"

    private struct Entry: Decodable {
        let id: String
        let name: String?
        let icon: String?
        let color: String?
    }

    private struct LenientEntry: Decodable {
        let entry: Entry?
        init(from decoder: Decoder) throws { entry = try? Entry(from: decoder) }
    }

    /// The badge of the mode a Focus selected, Default when none or an unknown one;
    /// nil while alarms follow day and night, or when the modes carry no icons.
    static func current(groupID: String = AppGroupID.current()) -> AlarmModeBadge? {
        guard let defaults = UserDefaults(suiteName: groupID), defaults.bool(forKey: followsFocusKey),
              let library = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)?
              .appendingPathComponent("Library", isDirectory: true),
              let data = try? Data(contentsOf: library.appendingPathComponent(fileName))
        else { return nil }
        return badge(for: defaults.string(forKey: focusModeIDKey), modesFile: data)
    }

    /// The badge of `modeID`, or of Default when the file does not hold it.
    static func badge(for modeID: String?, modesFile data: Data) -> AlarmModeBadge? {
        guard let entries = (try? JSONDecoder().decode([LenientEntry].self, from: data))?.compactMap(\.entry),
              let entry = entries.first(where: { $0.id == modeID }) ?? entries.first(where: { $0.id == defaultModeID }),
              let symbol = entry.icon
        else { return nil }
        return AlarmModeBadge(name: entry.name ?? entry.id, symbol: symbol, color: entry.color ?? AlarmModeColor.gray.rawValue)
    }
}
