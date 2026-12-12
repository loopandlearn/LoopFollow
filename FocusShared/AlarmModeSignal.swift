// LoopFollow
// AlarmModeSignal.swift

import Foundation

/// The Focus filter's mode as shared between the filter extension and the app through
/// the App Group: the last mode a Focus selected, whether alarms follow a Focus, and a
/// report to LF Hub that still has to be sent. A Darwin notification tells a running app
/// that the mode changed.
enum AlarmModeSignal {
    static let focusModeIDKey = "lfFocusModeId"
    static let focusModeReadAtKey = "lfFocusModeReadAt"
    static let followsFocusKey = "lfAlarmsFollowFocus"
    static let pendingReportKey = "lfPendingModeReport"

    /// A mode a Focus selected (nil is none, which is Default) and when it was taken.
    struct Reading: Codable, Equatable {
        var modeID: String?
        var at: Date
    }

    /// A mode report LF Hub has not taken yet.
    struct PendingReport: Codable, Equatable {
        var modeID: String?
        var reportedAt: Date
    }

    static var darwinName: String {
        "\(AlarmModeStore.groupID ?? "LoopFollow").alarmModeChanged"
    }

    static var lastReading: Reading? {
        guard let defaults = AlarmModeStore.defaults,
              let at = defaults.object(forKey: focusModeReadAtKey) as? Date
        else { return nil }
        return Reading(modeID: defaults.string(forKey: focusModeIDKey), at: at)
    }

    static func record(_ reading: Reading) {
        guard let defaults = AlarmModeStore.defaults else { return }
        if let id = reading.modeID {
            defaults.set(id, forKey: focusModeIDKey)
        } else {
            defaults.removeObject(forKey: focusModeIDKey)
        }
        defaults.set(reading.at, forKey: focusModeReadAtKey)
    }

    /// Written by the app: whether alarms follow a Focus. Under the clock the filter
    /// records the mode and reports nothing.
    static var followsFocus: Bool {
        get { AlarmModeStore.defaults?.bool(forKey: followsFocusKey) ?? false }
        set {
            guard AlarmModeStore.defaults?.bool(forKey: followsFocusKey) != newValue else { return }
            AlarmModeStore.defaults?.set(newValue, forKey: followsFocusKey)
        }
    }

    static var pendingReport: PendingReport? {
        get {
            AlarmModeStore.defaults?.data(forKey: pendingReportKey)
                .flatMap { try? JSONDecoder().decode(PendingReport.self, from: $0) }
        }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                AlarmModeStore.defaults?.set(data, forKey: pendingReportKey)
            } else {
                AlarmModeStore.defaults?.removeObject(forKey: pendingReportKey)
            }
        }
    }

    /// Removes the pending report unless it is newer than `date`.
    static func clearPendingReport(notNewerThan date: Date) {
        if let pending = pendingReport, pending.reportedAt <= date {
            pendingReport = nil
        }
    }

    static func postChange() {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName(darwinName as CFString), nil, nil, true)
    }

    /// What the Focus filter does with a mode: records it, tells a running app, and while
    /// alarms follow a Focus reports it to LF Hub. A report that cannot be sent is kept
    /// for the app to send. Returns a line for the log.
    static func received(_ modeID: String?, at date: Date = Date()) async -> String {
        record(Reading(modeID: modeID, at: date))
        postChange()
        guard followsFocus else { return "recorded; alarms follow day and night" }
        guard AlarmModeStore.hubURL != nil else { return "recorded; no hub" }
        let outcome = await AlarmModeReporter.reportWithRetries(modeID: modeID, reportedAt: date)
        if outcome.needsResend {
            pendingReport = PendingReport(modeID: modeID, reportedAt: date)
        } else {
            clearPendingReport(notNewerThan: date)
        }
        return outcome.description
    }
}
