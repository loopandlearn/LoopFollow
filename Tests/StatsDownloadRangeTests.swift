// LoopFollow
// StatsDownloadRangeTests.swift

import Foundation
@testable import LoopFollow
import Testing

struct StatsDownloadRangeTests {
    private let day: TimeInterval = 24 * 60 * 60

    @Test("Downloaded data covers ranges that end at or before the end of the download")
    func reachesEnd() {
        #expect(StatsDataService.reachesEnd(7 * day, downloadedThrough: 7 * day))
        #expect(StatsDataService.reachesEnd(5 * day, downloadedThrough: 7 * day))
        #expect(!StatsDataService.reachesEnd(8 * day, downloadedThrough: 7 * day))
        #expect(!StatsDataService.reachesEnd(7 * day, downloadedThrough: nil))
    }

    @Test("A temp basal's length comes from the millisecond field when it is there")
    func tempBasalMinutes() {
        let short = ["duration": 0, "durationInMilliseconds": 24000] as [String: Any] as [String: AnyObject]
        let whole = ["duration": 30] as [String: Any] as [String: AnyObject]
        let missing = ["absolute": 1.0] as [String: Any] as [String: AnyObject]
        #expect(StatsDataFetcher.tempBasalMinutes(short) == 0.4)
        #expect(StatsDataFetcher.tempBasalMinutes(whole) == 30)
        #expect(StatsDataFetcher.tempBasalMinutes(missing) == nil)
    }
}
