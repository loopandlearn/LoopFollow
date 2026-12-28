// LoopFollow
// HubBGSourceTests.swift

import Foundation
@testable import LoopFollow
import Testing

struct HubBGSourceTests {
    private func decode(_ json: String) throws -> [ShareGlucoseData] {
        try JSONDecoder().decode([ShareGlucoseData].self, from: Data(json.utf8))
    }

    @Test func decodesTheHubSource() throws {
        let readings = try decode(#"[{"sgv":120,"date":1790000000000,"direction":"Flat","type":"sgv","source":"dexcom"}]"#)
        #expect(readings.first?.source == "dexcom")
    }

    @Test func readingWithoutSourceDecodes() throws {
        let readings = try decode(#"[{"sgv":120,"date":1790000000000,"direction":"Flat","type":"sgv"}]"#)
        #expect(readings.first?.sgv == 120)
        #expect(readings.first?.source == nil)
    }

    @Test func nonStringSourceDoesNotFailTheReading() throws {
        let readings = try decode(#"[{"sgv":120,"date":1790000000000,"source":{"app":"x"}}]"#)
        #expect(readings.first?.sgv == 120)
        #expect(readings.first?.source == nil)
    }

    @Test func labels() {
        #expect(MainViewController.hubSourceName("dexcom") == "Dexcom")
        #expect(MainViewController.hubSourceName("nightscout") == "Nightscout")
        #expect(MainViewController.hubSourceName(nil) == "LF Hub")
    }
}
