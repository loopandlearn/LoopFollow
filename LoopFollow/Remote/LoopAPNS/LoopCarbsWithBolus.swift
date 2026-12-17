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
}
