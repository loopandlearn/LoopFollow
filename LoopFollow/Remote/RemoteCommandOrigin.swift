// LoopFollow
// RemoteCommandOrigin.swift

import Foundation
import SwiftUI

/// Where a bolus or carb command was entered.
enum RemoteCommandOrigin: Equatable {
    /// Entered on a command screen of the phone; `screenOpenedWith` is the treatments marker when that screen appeared,
    /// read from `site`.
    case phone(screenOpenedWith: String?, site: MainViewController.TreatmentsSite)
    /// Relayed from Apple Watch, which may show older data than the phone.
    case watch

    /// A phone command screen that is opening now: it keeps the current treatments marker for as long as it stays open.
    static func phoneScreenAppeared() -> RemoteCommandOrigin {
        .phone(screenOpenedWith: Observable.shared.treatmentsKnownThroughID.value, site: .current)
    }

    /// The treatments marker the command carries.
    var knownThroughID: String? {
        knownThroughID(current: Observable.shared.treatmentsKnownThroughID.value, currentSite: .current)
    }

    /// The older of the marker when the screen appeared and `current`, or whichever of them exists. The marker from
    /// when the screen appeared counts only while its site is `currentSite`. Watch commands carry none.
    func knownThroughID(current: String?, currentSite: MainViewController.TreatmentsSite) -> String? {
        switch self {
        case let .phone(screenOpenedWith, site):
            let opened = site == currentSite ? screenOpenedWith : nil
            return [opened, current].compactMap { $0 }.min()
        case .watch:
            return nil
        }
    }

    /// A phone origin that has no marker of the current site takes `marker` from `site`; every other origin is unchanged.
    func adoptingFirstMarker(_ marker: String?, site: MainViewController.TreatmentsSite) -> RemoteCommandOrigin {
        guard let marker, case let .phone(screenOpenedWith, openedSite) = self,
              screenOpenedWith == nil || openedSite != site
        else { return self }
        return .phone(screenOpenedWith: marker, site: site)
    }
}

extension View {
    /// Keeps `origin` at the treatments marker of the moment this phone command screen opened, through app and tab
    /// switches, until the screen closes. A screen that opened without a marker of the current site takes the first
    /// marker that arrives and keeps that one.
    func remoteCommandOrigin(_ origin: Binding<RemoteCommandOrigin>) -> some View {
        modifier(RemoteCommandOriginTracker(origin: origin))
    }
}

private struct RemoteCommandOriginTracker: ViewModifier {
    @Binding var origin: RemoteCommandOrigin
    @State private var appeared = false

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard !appeared else { return }
                appeared = true
                origin = .phoneScreenAppeared()
            }
            .onReceive(Observable.shared.treatmentsKnownThroughID.$value.dropFirst()) { marker in
                origin = origin.adoptingFirstMarker(marker, site: .current)
            }
    }
}
