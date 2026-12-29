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

    /// How long a bolus recommendation is held back after the command, while Nightscout shows no bolus from after it.
    static let recommendationHold: TimeInterval = 5 * 60

    /// True while a recommendation must not be offered after carbs were sent with Loop's bolus: a loop cycle can
    /// run between Loop saving the carbs and recording the bolus, and its recommendation covers the carbs again.
    /// It ends when Nightscout shows a manual bolus from after the command, or after `recommendationHold`.
    static func holdsRecommendation(sentAt: TimeInterval?, latestNightscoutBolusAt: TimeInterval?, now: TimeInterval) -> Bool {
        guard let sentAt, now - sentAt < recommendationHold else { return false }
        if let latestNightscoutBolusAt, latestNightscoutBolusAt >= sentAt { return false }
        return true
    }
}
