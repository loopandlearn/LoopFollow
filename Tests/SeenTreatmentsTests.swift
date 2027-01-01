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
        var canDownload = true
        var requests = 0

        lazy var seen = SeenTreatments(
            known: { [unowned self] in known },
            isAppActive: { [unowned self] in active },
            canDownload: { [unowned self] in canDownload },
            requestDownload: { [unowned self] in requests += 1 }
        )

        func download(_ marker: String?) {
            let period = seen.downloadStarted()
            known = marker
            seen.downloadFinished(period: period)
        }

        func toBackgroundAndBack() {
            active = false
            seen.appWillEnterForeground()
            active = true
            seen.appDidBecomeActive()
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
        #expect(f.seen.throughID == nil)
        f.active = false
        f.seen.homeAppeared()
        #expect(f.seen.throughID == nil)
        f.active = true
        f.seen.appDidBecomeActive()
        #expect(f.seen.throughID == "a")
        f.seen.homeDisappeared()
        f.download("b")
        #expect(f.seen.throughID == "a")
    }

    @Test("an open command screen keeps its marker when downloads arrive")
    func standsStillOnCommandScreen() {
        let f = Fixture()
        f.download("a")
        f.seen.commandScreenAppeared()
        #expect(f.seen.update == .idle)
        #expect(f.requests == 0)
        f.download("b")
        #expect(f.seen.throughID == "a")
    }

    @Test("a command screen left open takes the marker from a visit to Home")
    func leftOpenThenHome() {
        let f = Fixture()
        f.download("a")
        f.seen.commandScreenAppeared()
        f.seen.commandScreenDisappeared()
        f.seen.homeAppeared()
        f.download("b")
        #expect(f.seen.throughID == "b")
        f.seen.homeDisappeared()
        f.seen.commandScreenAppeared()
        #expect(f.seen.throughID == "b")
    }

    @Test("after the background a command screen waits for a new download")
    func waitsAfterBackground() {
        let f = Fixture()
        f.download("a")
        f.toBackgroundAndBack()
        f.seen.commandScreenAppeared()
        #expect(f.seen.update == .loading)
        #expect(f.requests == 1)
        #expect(f.seen.throughID == nil)
        f.download("b")
        #expect(f.seen.update == .idle)
        #expect(f.seen.throughID == "b")
    }

    @Test("a command screen on screen when the app returns waits for a new download")
    func waitsWhenOpenDuringBackground() {
        let f = Fixture()
        f.download("a")
        f.seen.commandScreenAppeared()
        f.toBackgroundAndBack()
        #expect(f.seen.update == .loading)
        #expect(f.seen.throughID == "a")
        f.download("b")
        #expect(f.seen.throughID == "b")
    }

    @Test("becoming active without having been in the background leaves the marker")
    func faceIDKeepsMarker() {
        let f = Fixture()
        f.download("a")
        f.seen.commandScreenAppeared()
        f.download("b")
        f.active = false
        f.active = true
        f.seen.appDidBecomeActive()
        #expect(f.seen.update == .idle)
        #expect(f.seen.throughID == "a")
    }

    @Test("a download that started before the app returned does not end the wait")
    func oldDownload() {
        let f = Fixture()
        let old = f.seen.downloadStarted()
        f.toBackgroundAndBack()
        f.seen.commandScreenAppeared()
        f.known = "old"
        f.seen.downloadFinished(period: old)
        #expect(f.seen.update == .loading)
        #expect(f.seen.throughID == nil)
    }

    @Test("a running download is waited for, not requested again")
    func runningDownload() {
        let f = Fixture()
        let period = f.seen.downloadStarted()
        f.seen.commandScreenAppeared()
        #expect(f.requests == 0)
        #expect(f.seen.update == .loading)
        f.known = "a"
        f.seen.downloadFinished(period: period)
        #expect(f.seen.throughID == "a")
    }

    @Test("a failed download keeps the marker, and a later one completes the opening")
    func failedDownload() {
        let f = Fixture()
        f.download("a")
        f.seen.commandScreenAppeared()
        f.toBackgroundAndBack()
        f.seen.downloadFailed(period: f.seen.downloadStarted())
        #expect(f.seen.update == .failed)
        #expect(f.seen.throughID == "a")
        f.seen.commandScreenAppeared()
        #expect(f.seen.update == .loading)
        #expect(f.requests == 2)
        f.download("b")
        #expect(f.seen.update == .idle)
        #expect(f.seen.throughID == "b")
    }

    @Test("without a treatment download the screen opens at once")
    func noDownload() {
        let f = Fixture()
        f.canDownload = false
        f.seen.commandScreenAppeared()
        #expect(f.seen.update == .idle)
        #expect(f.requests == 0)
        #expect(f.seen.throughID == nil)
    }

    @Test("a new site drops the marker and needs its own download")
    func newSite() {
        let f = Fixture()
        f.seen.homeAppeared()
        f.download("a")
        f.seen.homeDisappeared()
        f.known = nil
        f.seen.sourceChanged()
        #expect(f.seen.throughID == nil)
        f.seen.commandScreenAppeared()
        #expect(f.seen.update == .loading)
    }
}
