// LoopFollow
// PumpBolusIncrementTests.swift

@testable import LoopFollow
import Testing

struct PumpBolusIncrementTests {
    @Test("an Omnipod rounds to 0.05 U, whichever Omnipod driver named it")
    func omnipod() {
        // The earlier Omnipod drivers.
        #expect(PumpBolusIncrement.detected(bolusIncrement: nil, manufacturer: "Insulet", model: "Dash") == 0.05)
        // OmnipodKit, in Loop dev.
        #expect(PumpBolusIncrement.detected(bolusIncrement: nil, manufacturer: "Insulet", model: "Omnipod DASH") == 0.05)
        #expect(PumpBolusIncrement.detected(bolusIncrement: nil, manufacturer: "Insulet", model: "Omnipod 5") == 0.05)
        #expect(PumpBolusIncrement.detected(bolusIncrement: nil, manufacturer: "Insulet", model: "Omnipod Classic") == 0.05)
        // No pod paired yet.
        #expect(PumpBolusIncrement.detected(bolusIncrement: nil, manufacturer: "Insulet", model: nil) == 0.05)
    }

    @Test("a stated increment wins")
    func stated() {
        #expect(PumpBolusIncrement.detected(bolusIncrement: 0.1, manufacturer: "Insulet", model: "Omnipod DASH") == 0.1)
        #expect(PumpBolusIncrement.detected(bolusIncrement: 0.025, manufacturer: "Medtronic", model: "723") == 0.025)
    }

    @Test("other pumps without a stated increment are not detected")
    func unknown() {
        #expect(PumpBolusIncrement.detected(bolusIncrement: nil, manufacturer: "Medtronic", model: "723") == nil)
        #expect(PumpBolusIncrement.detected(bolusIncrement: 0, manufacturer: "Tandem", model: "Mobi") == nil)
        #expect(PumpBolusIncrement.detected(bolusIncrement: nil, manufacturer: nil, model: nil) == nil)
    }
}
