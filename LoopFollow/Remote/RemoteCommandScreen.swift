// LoopFollow
// RemoteCommandScreen.swift

import SwiftUI

/// A command screen on the Remote tab. The tab's buttons and the Menu search both come from `entries(for:)`.
enum RemoteCommandScreen: String, CaseIterable, Hashable {
    case meal
    case bolus
    case tempTarget
    case overrides
    case profiles

    var title: String {
        switch self {
        case .meal: return "Meal"
        case .bolus: return "Bolus"
        case .tempTarget: return "Temp Target"
        case .overrides: return "Overrides"
        case .profiles: return "Profiles"
        }
    }

    var icon: String {
        switch self {
        case .meal: return "fork.knife"
        case .bolus: return "syringe"
        case .tempTarget: return "scope"
        case .overrides: return "slider.horizontal.3"
        case .profiles: return "arrow.triangle.2.circlepath"
        }
    }

    /// Extra words the Menu search matches besides the title.
    var keywords: [String] {
        let words: [String]
        switch self {
        case .meal: words = ["carbs", "food"]
        case .bolus: words = ["insulin"]
        case .tempTarget: words = ["target"]
        case .overrides: words = ["override"]
        case .profiles: words = ["profile", "therapy", "basal", "carb ratio", "sensitivity"]
        }
        return words + ["remote"]
    }

    /// What the Remote tab offers for a remote setup.
    struct State {
        var remoteType: RemoteType
        var device: String
        var loopAPNSSetup: Bool
        var trioAcceptsProfiles: Bool
        var loopAcceptsProfiles: Bool

        static var current: State {
            let storage = Storage.shared
            let remoteType = storage.remoteType.value
            return State(
                remoteType: remoteType,
                device: storage.device.value,
                loopAPNSSetup: remoteType == .loopAPNS && RemoteSettingsViewModel().loopAPNSSetup,
                trioAcceptsProfiles: ProfileRemote.trio.supportsAny(in: storage.remoteCommands.value),
                loopAcceptsProfiles: ProfileRemote.loop.supportsAny(in: ProfileRemote.loop.acceptedCommands(
                    profileDocument: storage.remoteCommands.value,
                    loopDeviceStatus: storage.loopRemoteCommands.value
                ))
            )
        }
    }

    /// A button on the Remote tab. An unavailable one is drawn greyed out with an explanation and is left out of search.
    struct Entry: Hashable {
        let screen: RemoteCommandScreen
        let remoteType: RemoteType
        var isAvailable: Bool = true
    }

    /// The Remote tab's command buttons, in display order. Empty when the tab shows a message instead.
    static func entries(for state: State) -> [Entry] {
        switch state.remoteType {
        case .trc:
            guard state.device == "Trio" else { return [] }
            var entries = [RemoteCommandScreen.meal, .bolus, .tempTarget, .overrides].map { Entry(screen: $0, remoteType: .trc) }
            if state.trioAcceptsProfiles {
                entries.append(Entry(screen: .profiles, remoteType: .trc))
            }
            return entries
        case .loopAPNS:
            guard state.loopAPNSSetup else { return [] }
            return [RemoteCommandScreen.meal, .bolus, .overrides].map { Entry(screen: $0, remoteType: .loopAPNS) }
                + [Entry(screen: .profiles, remoteType: .loopAPNS, isAvailable: state.loopAcceptsProfiles)]
        case .none:
            return []
        }
    }
}

extension RemoteCommandScreen.Entry {
    @ViewBuilder
    var destination: some View {
        switch (remoteType, screen) {
        case (.trc, .meal): MealView()
        case (.trc, .bolus): BolusView()
        case (.trc, .tempTarget): TempTargetView()
        case (.trc, .overrides): OverrideView()
        case (.trc, .profiles): TherapyProfilesView(remote: .trio)
        case (.loopAPNS, .meal): LoopAPNSCarbsView()
        case (.loopAPNS, .bolus): LoopAPNSBolusView()
        case (.loopAPNS, .overrides): OverridePresetsView()
        case (.loopAPNS, .profiles): TherapyProfilesView(remote: .loop)
        default: EmptyView()
        }
    }
}
