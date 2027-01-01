// LoopFollow
// SeenTreatments.swift

import Combine
import Foundation
import UIKit

/// The treatments the user has had on screen, as the marker a remote bolus or carb command carries.
///
/// `Observable.treatmentsKnownThroughID` is the newest treatment downloaded. `throughID` takes that value only while
/// Home is on screen, and when a bolus, meal or carb screen opens. It stands still while such a screen stays open,
/// except that the first download gives it a value.
/// Used on the main thread only.
final class SeenTreatments: ObservableObject {
    static let shared = SeenTreatments()

    /// Greatest Nightscout `_id` among the treatments the user has seen.
    @Published private(set) var throughID: String?

    private let known: () -> String?
    private let isAppActive: () -> Bool
    private var homeIsVisible = false

    init(
        known: @escaping () -> String? = { Observable.shared.treatmentsKnownThroughID.value },
        isAppActive: @escaping () -> Bool = { UIApplication.shared.applicationState == .active }
    ) {
        self.known = known
        self.isAppActive = isAppActive
    }

    func homeAppeared() {
        homeIsVisible = true
        takeKnownIfHomeIsSeen()
    }

    func homeDisappeared() {
        homeIsVisible = false
    }

    func appDidBecomeActive() {
        takeKnownIfHomeIsSeen()
    }

    /// `treatmentsKnownThroughID` holds the marker of a new download.
    func treatmentsDownloaded() {
        if throughID == nil {
            takeKnown()
        } else {
            takeKnownIfHomeIsSeen()
        }
    }

    func commandScreenAppeared() {
        takeKnown()
    }

    /// The site or hub the treatments come from changed.
    func sourceChanged() {
        throughID = nil
    }

    private func takeKnownIfHomeIsSeen() {
        guard homeIsVisible, isAppActive() else { return }
        takeKnown()
    }

    private func takeKnown() {
        let marker = known()
        if throughID != marker { throughID = marker }
    }
}
