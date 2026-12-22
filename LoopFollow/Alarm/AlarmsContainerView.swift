// LoopFollow
// AlarmsContainerView.swift

import SwiftUI

struct AlarmsContainerView: View {
    /// What a Menu search hit opens on top of the alarm list.
    enum MenuSearchTarget: Hashable {
        case alarm(UUID)
        case addAlarm(AlarmType)
    }

    private let embedsInNavigationStack: Bool
    private let menuSearchTarget: MenuSearchTarget?

    init(embedsInNavigationStack: Bool = true, menuSearchTarget: MenuSearchTarget? = nil) {
        self.embedsInNavigationStack = embedsInNavigationStack
        self.menuSearchTarget = menuSearchTarget
    }

    var body: some View {
        Group {
            if embedsInNavigationStack {
                NavigationStack {
                    content
                }
            } else {
                content
            }
        }
        .preferredColorScheme(Storage.shared.appearanceMode.value.colorScheme)
    }

    private var content: some View {
        AlarmListView(menuSearchTarget: menuSearchTarget)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    NavigationLink {
                        AlarmSettingsView()
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
    }
}
