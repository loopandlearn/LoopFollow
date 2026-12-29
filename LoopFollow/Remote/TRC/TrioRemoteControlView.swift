// LoopFollow
// TrioRemoteControlView.swift

import SwiftUI

struct TrioRemoteControlView: View {
    @ObservedObject var viewModel: TrioRemoteControlViewModel
    @ObservedObject private var activeOverrideNote = Observable.shared.override
    @ObservedObject private var activeTempTarget = Observable.shared.tempTarget
    @ObservedObject private var remoteCommands = Storage.shared.remoteCommands
    @Environment(\.presentationMode) var presentationMode

    var body: some View {
        VStack {
            let columns = [
                GridItem(.flexible(), spacing: 16),
                GridItem(.flexible(), spacing: 16),
            ]

            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(RemoteCommandScreen.entries(for: .current), id: \.self) { entry in
                    CommandButtonView(command: entry.screen.title, iconName: entry.screen.icon, destination: entry.destination, isActive: isActive(entry.screen))
                }
            }
            .padding(.horizontal)

            Spacer()
        }
        .navigationBarTitle("Trio Remote Control", displayMode: .inline)
    }

    private func isActive(_ screen: RemoteCommandScreen) -> Bool {
        switch screen {
        case .tempTarget: return activeTempTarget.value != nil
        case .overrides: return activeOverrideNote.value != nil
        default: return false
        }
    }
}

struct CommandButtonView<Destination: View>: View {
    let command: String
    let iconName: String
    let destination: Destination
    /// Lights the button up with a glow while the corresponding override /
    /// temp target is active.
    var isActive: Bool = false

    var body: some View {
        NavigationLink(destination: destination) {
            VStack {
                Image(systemName: iconName)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 50, height: 50)
                Text(command)
            }
            .frame(maxWidth: .infinity, minHeight: 100)
            .padding()
            .background(Color.blue)
            .foregroundColor(.white)
            .cornerRadius(8)
            .overlay {
                if isActive {
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.green, lineWidth: 2.5)
                }
            }
            .shadow(color: isActive ? Color.green.opacity(0.7) : .clear, radius: isActive ? 9 : 0)
        }
        .buttonStyle(PlainButtonStyle())
    }
}
