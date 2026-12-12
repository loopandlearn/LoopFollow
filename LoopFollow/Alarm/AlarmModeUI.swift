// LoopFollow
// AlarmModeUI.swift

import SwiftUI
import UIKit

/// A white symbol on a colored rounded square, as in the Settings app.
struct SettingsIcon: View {
    let symbol: String
    let color: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 29, height: 29)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A Settings-style row: icon, title and an optional trailing value.
struct SettingsValueRow: View {
    let symbol: String
    let color: Color
    let title: String
    var value: String?
    var warning = false

    var body: some View {
        HStack(spacing: 12) {
            SettingsIcon(symbol: symbol, color: color)
            Text(title)
                .foregroundStyle(.primary)
            Spacer(minLength: 8)
            if warning {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .accessibilityLabel("Differs from this phone")
            }
            if let value {
                Text(value)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

extension AlarmMode {
    /// The mode's color: the chosen one, else gray for Default, indigo for Night and a fixed color per mode.
    var tint: Color { resolvedColor.color }

    var badge: AlarmModeBadge {
        AlarmModeBadge(name: name, symbol: filledIcon, color: resolvedColor.rawValue)
    }

    /// The filled variant of the mode's symbol when there is one.
    var filledIcon: String {
        let filled = icon.hasSuffix(".fill") ? icon : icon + ".fill"
        return UIImage(systemName: filled) != nil ? filled : icon
    }
}

extension AlarmConfiguration {
    /// The current mode's badge while alarms follow a Focus; nil in Day & Night.
    func modeBadge(focusModeID: String?) -> AlarmModeBadge? {
        guard usesFocus else { return nil }
        return (mode(withID: resolvedModeID(focusModeID)) ?? .builtInDefault).badge
    }
}

/// A mode's icon on a colored circle, as iOS Focus shows it at the top of a Focus.
struct AlarmModeBadgeView: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 72

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.45, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(color.gradient))
    }
}

/// A mode's name, color and icon, laid out like the editor of an iOS Focus.
struct AlarmModeAppearanceEditor: View {
    @Binding var name: String
    @Binding var icon: String
    @Binding var color: AlarmModeColor
    var onSubmitName: () -> Void = {}

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 5)

    var body: some View {
        Section {
            VStack(spacing: 16) {
                AlarmModeBadgeView(symbol: icon, color: color.color)
                TextField("Name", text: $name)
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color(.tertiarySystemFill)))
                    .submitLabel(.done)
                    .onSubmit(onSubmitName)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }

        Section {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(AlarmModeColor.choices, id: \.self) { choice in
                    Button { color = choice } label: {
                        Circle()
                            .fill(choice.color)
                            .frame(width: 36, height: 36)
                            .padding(4)
                            .overlay(Circle().strokeBorder(Color.secondary, lineWidth: choice == color ? 2.5 : 0))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(choice.rawValue.capitalized)
                    .accessibilityAddTraits(choice == color ? .isSelected : [])
                }
            }
            .padding(.vertical, 6)
        }

        Section {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(AlarmMode.iconChoices, id: \.self) { symbol in
                    Button { icon = symbol } label: {
                        Image(systemName: symbol)
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(Color.secondary)
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(Color(.tertiarySystemFill)))
                            .padding(3)
                            .overlay(Circle().strokeBorder(Color.secondary, lineWidth: symbol == icon ? 2.5 : 0))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(symbol)
                    .accessibilityAddTraits(symbol == icon ? .isSelected : [])
                }
            }
            .padding(.vertical, 6)
        }
    }
}

/// Names a new mode and picks its icon and color.
struct NewAlarmModeSheet: View {
    var onAdd: (String, String, AlarmModeColor) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var icon: String
    @State private var color: AlarmModeColor

    init(existing: [AlarmMode], onAdd: @escaping (String, String, AlarmModeColor) -> Void) {
        self.onAdd = onAdd
        let usedIcons = Set(existing.map(\.filledIcon))
        let usedColors = Set(existing.map(\.resolvedColor))
        _icon = State(initialValue: AlarmMode.iconChoices.first { !usedIcons.contains($0) } ?? "bell.fill")
        _color = State(initialValue: AlarmModeColor.choices.first { !usedColors.contains($0) } ?? .blue)
    }

    var body: some View {
        NavigationStack {
            Form {
                AlarmModeAppearanceEditor(name: $name, icon: $icon, color: $color)
                Section(footer: Text("The new mode starts with the levels of Default.")) {}
            }
            .navigationTitle("New Mode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        guard let trimmed = AlarmModeEditing.trimmedName(name) else { return }
                        onAdd(trimmed, icon, color)
                        dismiss()
                    }
                    .disabled(AlarmModeEditing.trimmedName(name) == nil)
                }
            }
        }
    }
}

/// Explains how to add LoopFollow's filter to an iOS Focus, in the style of Apple's
/// feature introductions.
struct FocusSetupSheet: View {
    /// The main page of the Settings app, where Focus is listed. An undocumented URL
    /// that iOS may stop supporting; opening it falls back to LoopFollow's page in
    /// Settings. On iOS 26 no URL opens the Focus page itself.
    static let focusSettingsURL = URL(string: "App-prefs:")

    @Environment(\.dismiss) private var dismiss

    private let steps: [(symbol: String, text: String)] = [
        ("moon.fill", "In Settings, tap Focus and choose a Focus, such as Sleep."),
        ("line.3.horizontal.decrease.circle.fill", "Under Focus Filters, tap Add Filter and choose LoopFollow."),
        ("bell.badge.fill", "Pick the alarm mode for that Focus."),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 28) {
                    VStack(spacing: 12) {
                        Image(systemName: "moon.circle.fill")
                            .font(.system(size: 72))
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(.indigo)
                            .accessibilityHidden(true)
                        Text("Add LoopFollow to a Focus")
                            .font(.largeTitle.bold())
                            .multilineTextAlignment(.center)
                        Text("When the Focus turns on, LoopFollow's alarms follow the mode you pick for it.")
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 24)

                    VStack(alignment: .leading, spacing: 22) {
                        ForEach(steps, id: \.text) { step in
                            HStack(alignment: .center, spacing: 16) {
                                Image(systemName: step.symbol)
                                    .font(.title2)
                                    .foregroundStyle(.indigo)
                                    .frame(width: 36)
                                    .accessibilityHidden(true)
                                Text(step.text)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }

                    Text("LoopFollow is not a medical device. Talk to your care team about how you use alarms.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 32)
                .padding(.bottom, 24)
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    Self.openFocusSettings()
                } label: {
                    Text("Open Settings")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.horizontal, 32)
                .padding(.bottom, 12)
                .background(.bar)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("Close")
                }
            }
        }
    }

    static func openFocusSettings() {
        let fallback = URL(string: UIApplication.openSettingsURLString)
        guard let url = focusSettingsURL else {
            if let fallback { UIApplication.shared.open(fallback) }
            return
        }
        UIApplication.shared.open(url) { opened in
            if !opened, let fallback { UIApplication.shared.open(fallback) }
        }
    }
}

#Preview("Focus setup") {
    FocusSetupSheet()
}

#Preview("Settings rows") {
    Form {
        Section {
            SettingsValueRow(symbol: AlarmMode.night.filledIcon, color: AlarmMode.night.tint, title: "Current Mode", value: "Night")
            SettingsValueRow(symbol: "server.rack", color: .blue, title: "LF Hub", value: "Night · 13:08", warning: true)
            SettingsValueRow(symbol: "square.stack.3d.up.fill", color: .purple, title: "Modes", value: "3")
        }
    }
}
