// LoopFollow
// DeviceStatusQueryTests.swift

import Foundation
@testable import LoopFollow
import Testing

struct DeviceStatusQueryTests {
    @Test("The loop record query asks for one record with loop or openaps data from the last day")
    func loopRecordQuery() {
        let now = Date(timeIntervalSince1970: 1_796_308_000)
        let query = DeviceStatusSummary.loopRecordQuery(now: now)
        #expect(query["count"] == "1")
        #expect(query["find[$or][0][loop][$exists]"] == "true")
        #expect(query["find[$or][1][openaps][$exists]"] == "true")
        #expect(query["find[created_at][$gte]"] == "2026-12-02T14:26:40.000Z")
        #expect(query.count == 4)
    }

    @Test("The fallback query asks for the newest record of any kind")
    func latestRecordQuery() {
        #expect(DeviceStatusSummary.latestRecordQuery == ["count": "1"])
    }
}
