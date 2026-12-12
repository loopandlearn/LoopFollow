// LoopFollow
// AlarmModeStore.swift

import Foundation

/// An alarm mode as kept in the App Group, with the icon and color the Live Activity shows.
struct AlarmModeItem: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var icon: String? = nil
    var color: String? = nil

    var isDefault: Bool { id == "default" }
}

/// The alarm modes, kept in the App Group so the Focus
/// filter extension can list them and the Live Activity can show the current one. The
/// file has no data protection, so it can be read before the first unlock.
enum AlarmModeStore {
    /// Also read by the Live Activity (`AlarmModeBadgeStore`).
    static let fileName = "alarm-modes.json"

    /// The App Group: from the extension's `LFAppGroupBaseBundleID`, or the app's own
    /// bundle identifier, which is the base.
    static var groupID: String? {
        ((Bundle.main.object(forInfoDictionaryKey: "LFAppGroupBaseBundleID") as? String) ?? Bundle.main.bundleIdentifier)
            .map { "group.\($0)" }
    }

    private static var library: URL? {
        groupID.flatMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }?
            .appendingPathComponent("Library", isDirectory: true)
    }

    private static var fileURL: URL? {
        library?.appendingPathComponent(fileName)
    }

    static func load() -> [AlarmModeItem] {
        guard let url = fileURL, let data = try? Data(contentsOf: url),
              let modes = try? JSONDecoder().decode([AlarmModeItem].self, from: data)
        else { return [] }
        return modes
    }

    /// The modes a Focus filter can select: all but Default.
    static func offered() -> [AlarmModeItem] {
        load().filter { !$0.isDefault }
    }

    static func save(_ modes: [AlarmModeItem]) {
        guard let url = fileURL, let data = try? JSONEncoder().encode(modes) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: [.atomic, .noFileProtection])
    }

    static var defaults: UserDefaults? {
        groupID.flatMap { UserDefaults(suiteName: $0) }
    }

    /// The hub's address while the app is connected to one (`HubAppGroup.hubURLKey`).
    static var hubURL: String? {
        defaults?.string(forKey: "lfhubURL").flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// Appends to Library/Logs/lf-focus-filter.log in the App Group, newest last.
enum FocusFilterLog {
    static let fileName = "lf-focus-filter.log"
    private static let limit = 128 * 1024

    private static var url: URL? {
        guard let groupID = AlarmModeStore.groupID,
              let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
        else { return nil }
        return container.appendingPathComponent("Library/Logs/\(fileName)")
    }

    /// The process that writes: the app or the extension.
    static var process: String {
        let id = Bundle.main.bundleIdentifier ?? "?"
        return "\(id.hasSuffix(".LoopFollowIntents") ? "extension" : "app") pid=\(ProcessInfo.processInfo.processIdentifier)"
    }

    static func write(_ message: String) {
        guard let url else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int, size > limit,
           let data = try? Data(contentsOf: url)
        {
            var kept = data.suffix(limit / 2)
            if let newline = kept.firstIndex(of: UInt8(ascii: "\n")) { kept = kept[kept.index(after: newline)...] }
            try? Data(kept).write(to: url, options: .atomic)
        }
        let line = Data("\(ISO8601DateFormatter().string(from: Date())) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(line)
            try? handle.close()
        } else {
            try? line.write(to: url, options: .completeFileProtectionUntilFirstUserAuthentication)
        }
    }

    static func tail(_ lines: Int) -> String {
        guard let url, let text = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return text.split(separator: "\n").suffix(lines).joined(separator: "\n")
    }
}
