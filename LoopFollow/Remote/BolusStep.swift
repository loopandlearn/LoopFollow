// LoopFollow
// BolusStep.swift

import Foundation

/// Bolus amounts rounded down to the pump's bolus increment, so an amount shown is one the pump can deliver.
enum BolusStep {
    /// `value` rounded down to a multiple of `step`, with no more decimals than `step` has.
    static func rounded(_ value: Double, step: Double) -> Double {
        guard step > 0 else { return value }
        let stepped = ((value / step) + 1e-10).rounded(.down) * step
        let precision = pow(10.0, Double(fractionDigits(of: step)))
        return (stepped * precision).rounded() / precision
    }

    /// The decimals `step` is written with, at most 5.
    static func fractionDigits(of step: Double) -> Int {
        if step >= 1 { return 0 }
        var value = step
        var digits = 0
        while digits < 6 && abs(round(value) - value) > 1e-10 {
            value *= 10
            digits += 1
        }
        return min(max(digits, 0), 5)
    }
}
