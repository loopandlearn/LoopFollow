// LoopFollow
// ContactType.swift

import Foundation

enum ContactType: String, CaseIterable, Codable {
    case BG
    case Trend
    case Delta
    case IOB

    /// The name of the contact this type's image goes to. LF Hub writes to the same
    /// contact, so the app sends it these names.
    func contactName(displayName: String = Bundle.main.displayName) -> String {
        "\(displayName) - \(rawValue)"
    }
}
