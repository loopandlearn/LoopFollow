// LoopFollow
// RemoteCommandScreen.swift

import SwiftUI

/// Where a bolus or carb command was entered.
enum RemoteCommandOrigin: Equatable {
    case phone
    /// Relayed from Apple Watch, which may show older data than the phone.
    case watch

    /// The treatments marker the command carries; watch commands carry none.
    var knownThroughID: String? {
        switch self {
        case .phone: SeenTreatments.shared.throughID
        case .watch: nil
        }
    }
}

extension View {
    /// Ties a bolus, meal or carb screen to `SeenTreatments`. `clear` empties what the user has entered and returns
    /// whether there was anything; it runs whenever the marker has moved since the values were entered.
    func remoteCommandScreen(clear: @escaping () -> Bool) -> some View {
        modifier(RemoteCommandScreen(clear: clear))
    }
}

private struct RemoteCommandScreen: ViewModifier {
    let clear: () -> Bool

    private let seen = SeenTreatments.shared
    @State private var enteredWith: String?
    @State private var showsCleared = false

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .top, spacing: 0) {
                if showsCleared { clearedMessage }
            }
            .onAppear {
                seen.commandScreenAppeared()
                markerMayHaveMoved(to: seen.throughID)
            }
            .onDisappear {
                endEditing()
                showsCleared = false
            }
            .onReceive(seen.$throughID.dropFirst()) { markerMayHaveMoved(to: $0) }
    }

    private var clearedMessage: some View {
        Text("There may be new treatments, so what you had entered was cleared. Check Home before you enter it again.")
            .font(.callout)
            .frame(maxWidth: .infinity)
            .padding(.horizontal)
            .padding(.vertical, 10)
            .background(.bar)
    }

    /// A field stores its value on the next pass of the main queue after editing ends, so `clear` runs after that.
    private func endEditing() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func markerMayHaveMoved(to marker: String?) {
        guard marker != enteredWith else { return }
        enteredWith = marker
        endEditing()
        DispatchQueue.main.async {
            if clear() { showsCleared = true }
        }
    }
}
