// LoopFollow
// RemoteContentView.swift

import SwiftUI

struct RemoteContentView: View {
    @ObservedObject private var device = Storage.shared.device
    @ObservedObject private var remoteType = Storage.shared.remoteType
    private let embedsInNavigationStack: Bool

    init(embedsInNavigationStack: Bool = true) {
        self.embedsInNavigationStack = embedsInNavigationStack
    }

    var body: some View {
        if embedsInNavigationStack {
            NavigationStack {
                content
            }
        } else {
            content
        }
    }

    @ViewBuilder
    private var content: some View {
        switch remoteType.value {
        case .trc:
            if device.value == "Trio" {
                TrioRemoteControlView(viewModel: TrioRemoteControlViewModel())
            } else {
                Text("Trio Remote Control is only supported for 'Trio'")
            }

        case .loopAPNS:
            LoopAPNSRemoteView()

        case .none:
            Text("Please select a Remote Type in Settings.")
        }
    }
}
