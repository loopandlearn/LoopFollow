// LoopFollow
// PumpBolusIncrement.swift

import Foundation

/// The smallest bolus step of the pump in a device status record.
enum PumpBolusIncrement {
    /// The step of every pump below, as Loop's drivers dose it.
    static let fiveHundredths = 0.05

    /// Words in the manufacturer or model of the pumps that Loop doses in 0.05 U steps. Loop reports an Omnipod
    /// as "Insulet" with the model "Dash" (the earlier Omnipod drivers) or "Omnipod DASH", "Omnipod 5" or
    /// "Omnipod Classic" (OmnipodKit, in Loop dev), a Dana as "Sooil" with a model such as "DanaRS" or "Dana-i",
    /// a Medtrum Nano as "Medtrum" and a Tandem Mobi or t:slim X2 as "Tandem". Medtronic pumps step differently
    /// below and above 1 U, so they are left to the increment set by hand.
    private static let pumpsInFiveHundredths = ["insulet", "omnipod", "dash", "sooil", "dana", "medtrum", "tandem"]

    /// The step the record states in `bolusIncrement`; otherwise 0.05 U for the pumps above; otherwise `nil`.
    static func detected(bolusIncrement: Double?, manufacturer: String?, model: String?) -> Double? {
        if let bolusIncrement, bolusIncrement > 0 {
            return bolusIncrement
        }
        let pump = [manufacturer, model].compactMap { $0 }.joined(separator: " ").lowercased()
        if pumpsInFiveHundredths.contains(where: { pump.contains($0) }) {
            return fiveHundredths
        }
        return nil
    }
}
