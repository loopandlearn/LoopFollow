// LoopFollow
// SeenTreatments.swift

import Combine
import Foundation
import UIKit

/// The treatments the user has had on screen, as the marker a remote bolus or carb command carries.
///
/// `Observable.treatmentsKnownThroughID` is the newest treatment downloaded. `throughID` takes that value only while
/// Home is on screen, and when a bolus, meal or carb screen opens. It stands still while such a screen stays open.
/// Used on the main thread only.
final class SeenTreatments: ObservableObject {
    static let shared = SeenTreatments()

    enum Update: Equatable {
        case idle
        /// A command screen waits for the first download since the app came to the foreground.
        case loading
        /// That download failed or took too long; the marker is unchanged.
        case failed
    }

    /// Greatest Nightscout `_id` among the treatments the user has seen.
    @Published private(set) var throughID: String?
    @Published private(set) var update: Update = .idle

    /// How long a command screen waits for a download.
    static let downloadTimeout: TimeInterval = 15

    private let known: () -> String?
    private let isAppActive: () -> Bool
    private let canDownload: () -> Bool
    private let requestDownload: () -> Void

    private var homeIsVisible = false
    private var commandScreenIsOpen = false
    /// The foreground period the open command screen last appeared in.
    private var commandScreenPeriod: Int?
    /// Counts the times the app came to the foreground; a download belongs to the period it started in.
    private var foregroundPeriod = 0
    private var downloadedPeriod: Int?
    private var downloadsRunning: [Int: Int] = [:]
    private var timeout: DispatchWorkItem?

    init(
        known: @escaping () -> String? = { Observable.shared.treatmentsKnownThroughID.value },
        isAppActive: @escaping () -> Bool = { UIApplication.shared.applicationState == .active },
        canDownload: @escaping () -> Bool = { IsNightscoutEnabled() && Storage.shared.downloadTreatments.value },
        requestDownload: @escaping () -> Void = { TaskScheduler.shared.rescheduleTask(id: .treatments, to: Date()) }
    ) {
        self.known = known
        self.isAppActive = isAppActive
        self.canDownload = canDownload
        self.requestDownload = requestDownload
    }

    // MARK: - Home

    func homeAppeared() {
        homeIsVisible = true
        takeKnownIfHomeIsSeen()
    }

    func homeDisappeared() {
        homeIsVisible = false
    }

    // MARK: - App

    func appWillEnterForeground() {
        foregroundPeriod += 1
    }

    /// Also called when Face ID or Control Center closes, which leaves an open command screen as it is.
    func appDidBecomeActive() {
        takeKnownIfHomeIsSeen()
        if commandScreenIsOpen, commandScreenPeriod != foregroundPeriod {
            commandScreenAppeared()
        }
    }

    // MARK: - Command screens

    /// A command screen came on screen, or the app returned from the background with one on screen.
    func commandScreenAppeared() {
        commandScreenIsOpen = true
        commandScreenPeriod = foregroundPeriod
        guard canDownload(), downloadedPeriod != foregroundPeriod else {
            finishOpening()
            return
        }
        update = .loading
        let work = DispatchWorkItem { [weak self] in self?.openingFailed() }
        timeout?.cancel()
        timeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.downloadTimeout, execute: work)
        if downloadsRunning[foregroundPeriod, default: 0] == 0 {
            requestDownload()
        }
    }

    func commandScreenDisappeared() {
        commandScreenIsOpen = false
        timeout?.cancel()
        update = .idle
    }

    // MARK: - Downloads

    /// Returns the period to report the result of this download with.
    func downloadStarted() -> Int {
        downloadsRunning[foregroundPeriod, default: 0] += 1
        return foregroundPeriod
    }

    /// The download is done and `treatmentsKnownThroughID` holds its marker.
    func downloadFinished(period: Int) {
        downloadEnded(period: period)
        downloadedPeriod = max(period, downloadedPeriod ?? period)
        takeKnownIfHomeIsSeen()
        if commandScreenIsOpen, update != .idle, downloadedPeriod == foregroundPeriod {
            finishOpening()
        }
    }

    func downloadFailed(period: Int) {
        downloadEnded(period: period)
        if period == foregroundPeriod { openingFailed() }
    }

    /// The site or hub the treatments come from changed.
    func sourceChanged() {
        downloadedPeriod = nil
        throughID = nil
    }

    // MARK: - Private

    private func downloadEnded(period: Int) {
        let running = downloadsRunning[period, default: 0] - 1
        downloadsRunning[period] = running > 0 ? running : nil
    }

    private func takeKnownIfHomeIsSeen() {
        guard homeIsVisible, isAppActive() else { return }
        takeKnown()
    }

    private func finishOpening() {
        timeout?.cancel()
        takeKnown()
        update = .idle
    }

    private func openingFailed() {
        guard commandScreenIsOpen, update == .loading else { return }
        timeout?.cancel()
        update = .failed
    }

    private func takeKnown() {
        let marker = known()
        if throughID != marker { throughID = marker }
    }
}
