// LoopFollow
// SeenTreatmentsTests.swift

import Foundation
@testable import LoopFollow
import Testing

@MainActor
struct SeenTreatmentsTests {
    private final class Fixture {
        var known: String?
        var active = true

        lazy var seen = SeenTreatments(
            known: { [unowned self] in known },
            isAppActive: { [unowned self] in active }
        )

        func download(_ marker: String?) {
            known = marker
            seen.treatmentsDownloaded()
        }
    }

    @Test("the marker follows downloads while Home is on screen")
    func followsHome() {
        let f = Fixture()
        f.seen.homeAppeared()
        f.download("a")
        #expect(f.seen.throughID == "a")
        f.download("b")
        #expect(f.seen.throughID == "b")
    }

    @Test("a download with Home hidden or the app inactive is not seen until Home is on screen")
    func hiddenHome() {
        let f = Fixture()
        f.download("a")
        f.active = false
        f.seen.homeAppeared()
        f.download("b")
        #expect(f.seen.throughID == "a")
        f.active = true
        f.seen.appDidBecomeActive()
        #expect(f.seen.throughID == "b")
        f.seen.homeDisappeared()
        f.download("c")
        #expect(f.seen.throughID == "b")
    }

    @Test("a command screen opened before the first download takes its marker, and only that one")
    func firstDownload() {
        let f = Fixture()
        f.seen.commandScreenAppeared()
        #expect(f.seen.throughID == nil)
        f.download("a")
        #expect(f.seen.throughID == "a")
        f.download("b")
        #expect(f.seen.throughID == "a")
    }

    @Test("an open command screen keeps its marker when downloads arrive and the app becomes active")
    func standsStillOnCommandScreen() {
        let f = Fixture()
        f.download("a")
        f.seen.commandScreenAppeared()
        #expect(f.seen.throughID == "a")
        f.download("b")
        #expect(f.seen.throughID == "a")
        f.seen.appDidBecomeActive()
        #expect(f.seen.throughID == "a")
    }

    @Test("a command screen left open takes the marker from a visit to Home")
    func leftOpenThenHome() {
        let f = Fixture()
        f.download("a")
        f.seen.commandScreenAppeared()
        f.seen.homeAppeared()
        f.download("b")
        #expect(f.seen.throughID == "b")
        f.seen.homeDisappeared()
        f.seen.commandScreenAppeared()
        #expect(f.seen.throughID == "b")
    }

    @Test("a new site drops the marker")
    func newSite() {
        let f = Fixture()
        f.seen.homeAppeared()
        f.download("a")
        f.known = nil
        f.seen.sourceChanged()
        #expect(f.seen.throughID == nil)
    }
}
