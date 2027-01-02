// LoopFollow
// TrioAlarmSoundsView.swift

import SwiftUI

/// The Trio alarm sounds written for one kind of alarm: Acoustic and Electronic, each in
/// three urgency levels, and Voice. Picking a set selects it at Medium, or the first voice,
/// and shows the level or voice under it. Every pick plays the sound.
struct TrioAlarmSoundsView: View {
    @Binding var selected: SoundFile
    let occasion: AlarmToneCatalog.Occasion

    var body: some View {
        List {
            Section {
                ForEach(AlarmToneCatalog.entries(for: occasion)) { entry in
                    TrioSoundSetRow(entry: entry, selected: $selected)
                }
            } footer: {
                Text("The sounds Trio uses for this kind of alarm. Acoustic and Electronic come in three urgency levels, from Mild to Harsh. Voice speaks the alert.\n\nVoices made with Piper: Amy (CC BY-SA 4.0), Bryce (public domain).")
            }
        }
        .navigationTitle("Trio Alarm Sounds")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { AlarmSound.stop() }
    }
}

private struct TrioSoundSetRow: View {
    let entry: AlarmToneCatalog.Entry
    @Binding var selected: SoundFile

    private var isSelected: Bool { entry.contains(selected) }

    /// The picked level or voice while this set is selected, otherwise the set's default.
    private var option: AlarmToneCatalog.Option {
        entry.option(for: selected) ?? entry.defaultOption
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                select(option, replay: true)
            } label: {
                HStack {
                    Text(entry.displayName)
                        .foregroundColor(.primary)
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark")
                            .foregroundColor(.accentColor)
                    }
                }
                .contentShape(Rectangle())
            }
            // Plain, so that only the title line selects the set and the slider or
            // voice picker under it stays usable.
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)

            if isSelected {
                switch entry.selector {
                case .urgency: urgencySlider
                case .voice: voicePicker
                }
            }
        }
        .animation(.easeInOut(duration: 0.15), value: isSelected)
    }

    private var urgencySlider: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Urgency Level")
                Spacer()
                Text(option.displayName)
                    .foregroundColor(.secondary)
            }
            .font(.footnote)

            Slider(
                value: Binding(
                    get: { Double(entry.options.firstIndex(of: option) ?? 0) },
                    set: { raw in
                        let index = min(max(Int(raw.rounded()), 0), entry.options.count - 1)
                        select(entry.options[index], replay: false)
                    }
                ),
                in: 0 ... Double(entry.options.count - 1),
                step: 1
            )
            .accessibilityLabel(Text("Urgency Level"))
            .accessibilityValue(Text(option.displayName))

            HStack {
                ForEach(Array(entry.options.enumerated()), id: \.element.id) { index, level in
                    if index > 0 { Spacer() }
                    Text(level.displayName)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            .accessibilityHidden(true)
        }
    }

    private var voicePicker: some View {
        Picker("Voice", selection: Binding(
            get: { option.id },
            set: { id in
                guard let voice = entry.options.first(where: { $0.id == id }) else { return }
                select(voice, replay: false)
            }
        )) {
            ForEach(entry.options) { Text($0.displayName).tag($0.id) }
        }
        .pickerStyle(.segmented)
    }

    /// Selects and plays a level or voice. A slider drag reports the same level many
    /// times, so only a tap on the set plays the selected sound again.
    private func select(_ option: AlarmToneCatalog.Option, replay: Bool) {
        guard replay || option.sound != selected else { return }
        selected = option.sound
        AlarmSound.setSoundFile(option.sound)
        AlarmSound.stop()
        AlarmSound.playTest()
    }
}
