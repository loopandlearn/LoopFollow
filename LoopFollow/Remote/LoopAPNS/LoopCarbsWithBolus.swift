// LoopFollow
// LoopCarbsWithBolus.swift

import Foundation

/// Carbs that Loop covers with its recommended bolus, never more than these carbs need, sent as one command.
enum LoopCarbsWithBolus {
    /// The remote command a Loop lists in its device status when it runs this command and its user allows it.
    static let remoteCommand = "carbs-bolus-entry"

    /// Offered only while Loop APNS targets a Loop that lists the command.
    static func isAvailable(remoteType: RemoteType, device: String, loopRemoteCommands: [String]) -> Bool {
        LoopCarbTreatment.remoteControlActive(remoteType: remoteType, device: device) && loopRemoteCommands.contains(remoteCommand)
    }

    enum Command: Equatable {
        case carbs
        case carbsWithBolus
    }

    /// The command to send for what the user confirmed, or nil when they confirmed a bolus that Loop no longer
    /// offers. Carbs confirmed without a bolus stay plain carbs, also when Loop starts offering the bolus meanwhile.
    static func command(confirmedWithBolus: Bool, availableNow: Bool) -> Command? {
        guard confirmedWithBolus else { return .carbs }
        return availableNow ? .carbsWithBolus : nil
    }

    static let noLongerAvailableMessage = "Loop no longer offers carbs with its recommended bolus. Nothing was sent."
}
