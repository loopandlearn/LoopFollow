// LoopFollow
// BolusStepTests.swift

@testable import LoopFollow
import Testing

struct BolusStepTests {
    @Test("amounts round down to the increment")
    func roundsDown() {
        #expect(BolusStep.rounded(0.772, step: 0.05) == 0.75)
        #expect(BolusStep.rounded(0.799, step: 0.05) == 0.75)
        #expect(BolusStep.rounded(0.772, step: 0.025) == 0.75)
        #expect(BolusStep.rounded(0.772, step: 0.1) == 0.7)
        #expect(BolusStep.rounded(2.6, step: 1) == 2)
    }

    @Test("amounts already on a step are kept, despite floating point")
    func keepsSteps() {
        #expect(BolusStep.rounded(0.8, step: 0.05) == 0.8)
        #expect(BolusStep.rounded(0.15, step: 0.05) == 0.15)
        #expect(BolusStep.rounded(1.35, step: 0.05) == 1.35)
        #expect(BolusStep.rounded(0.3, step: 0.1) == 0.3)
    }

    @Test("an amount below the increment rounds to zero")
    func belowStep() {
        #expect(BolusStep.rounded(0.03, step: 0.05) == 0)
    }

    @Test("decimals follow the increment")
    func digits() {
        #expect(BolusStep.fractionDigits(of: 0.05) == 2)
        #expect(BolusStep.fractionDigits(of: 0.025) == 3)
        #expect(BolusStep.fractionDigits(of: 0.1) == 1)
        #expect(BolusStep.fractionDigits(of: 1) == 0)
    }
}
