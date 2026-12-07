// LoopFollow
// AlarmModeFocusFilter.swift

import AppIntents
import Foundation

/// An alarm mode as the Focus filter's parameter.
struct AlarmModeEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Alarm Mode"
    static let defaultQuery = AlarmModeQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

/// Lists the modes from the App Group. An id that is no longer in the list is not returned.
struct AlarmModeQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [AlarmModeEntity] {
        let modes = AlarmModeStore.offered()
        FocusFilterLog.write("query entities(for: \(identifiers)) \(FocusFilterLog.process)")
        return identifiers.compactMap { id in modes.first { $0.id == id }.map { AlarmModeEntity(id: $0.id, name: $0.name) } }
    }

    func suggestedEntities() async throws -> [AlarmModeEntity] {
        AlarmModeStore.offered().map { AlarmModeEntity(id: $0.id, name: $0.name) }
    }
}

/// LoopFollow's Focus filter. iOS runs `perform()` when a Focus that has the filter
/// turns on, with the chosen mode, and when it turns off, with the mode unset. Each run
/// records the mode for the app, reports it to LF Hub while alarms follow a Focus, and
/// is logged to the App Group.
struct AlarmModeFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "Set Alarm Mode"
    static let description: IntentDescription? = "Selects the LoopFollow alarm mode while this Focus is on."

    @Parameter(title: "Alarm Mode")
    var mode: AlarmModeEntity?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "Alarm Mode", subtitle: "\(mode?.name ?? "Default")")
    }

    func perform() async throws -> some IntentResult {
        let started = Date()
        let known = mode.map { m in AlarmModeStore.offered().contains { $0.id == m.id } }
        let modeText = mode.map { "\($0.name) id=\($0.id) known=\(known == true)" } ?? "default"
        FocusFilterLog.write("perform mode=\(modeText) \(FocusFilterLog.process) groupDefaults=\(AlarmModeStore.defaults == nil ? "unavailable" : "ok") hubURL=\(AlarmModeStore.hubURL == nil ? "none" : "set")")
        let result = await AlarmModeSignal.received(mode?.id, at: started)
        FocusFilterLog.write("perform mode=\(modeText) \(result) in \(Int(Date().timeIntervalSince(started) * 1000)) ms")
        return .result()
    }
}
