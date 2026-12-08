// LoopFollow
// ProfileSwitchStatus.swift

import Foundation

/// A profile switch that Loop or Trio confirmed in its reply. The reply is newer than the profiles it was received
/// with, so those are shown with the switch until the app's next upload arrives.
struct ConfirmedProfileSwitch: Equatable {
    let name: String
    let confirmedAt: Date
    /// When the profiles the reply was received with were uploaded.
    let baseUploadedAt: Date?

    /// True while `set` is the upload the reply was received with and another profile is active in it.
    func isAwaitingUpload(in set: TherapyProfileSet) -> Bool {
        guard let baseUploadedAt, set.uploadedAt == baseUploadedAt, let profile = set.profile(named: name) else { return false }
        return !set.isActive(profile)
    }

    func applied(to set: TherapyProfileSet) -> TherapyProfileSet {
        isAwaitingUpload(in: set) ? set.withActive(name) : set
    }
}

/// What the profile list shows on the row of a profile that is not active about a switch sent to it.
enum ProfileSwitchRowStatus: Equatable {
    /// Sent, and neither a reply nor an upload showing the switch has arrived.
    case waiting
    case noReply
    case notActivated

    init?(state: RemoteCommandTracker.State?, remote: ProfileRemote) {
        switch state {
        case .pending: self = .waiting
        case let .done(success, message, _) where !success:
            self = message == remote.timeoutMessage ? .noReply : .notActivated
        default: return nil
        }
    }

    func text(remote: ProfileRemote) -> String {
        switch self {
        case .waiting: return "Sent, waiting for \(remote.appName)"
        case .noReply: return "No reply from \(remote.appName)"
        case .notActivated: return "Not activated"
        }
    }
}
