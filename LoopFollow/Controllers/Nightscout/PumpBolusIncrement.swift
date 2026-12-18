// LoopFollow
// PumpBolusIncrement.swift

import Foundation

/// The smallest bolus step of the pump in a device status record.
enum PumpBolusIncrement {
    /// Every Omnipod delivers insulin in pulses of 0.05 U.
    static let omnipod = 0.05

    /// The step the record states in `bolusIncrement`; otherwise 0.05 U for an Omnipod; otherwise `nil`.
    ///
    /// Loop names an Omnipod by manufacturer and model: the earlier Omnipod drivers report the model "Dash",
    /// OmnipodKit (Loop dev) reports "Omnipod DASH", "Omnipod 5" or "Omnipod Classic", both with the
    /// manufacturer "Insulet".
    static func detected(bolusIncrement: Double?, manufacturer: String?, model: String?) -> Double? {
        if let bolusIncrement, bolusIncrement > 0 {
            return bolusIncrement
        }
        let pump = [manufacturer, model].compactMap { $0 }.joined(separator: " ").lowercased()
        if pump.contains("insulet") || pump.contains("omnipod") || pump.contains("dash") {
            return omnipod
        }
        return nil
    }
}
