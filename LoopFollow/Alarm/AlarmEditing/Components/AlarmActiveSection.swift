// LoopFollow
// AlarmActiveSection.swift

import SwiftUI

struct AlarmActiveSection: View {
    @Binding var alarm: Alarm
    @ObservedObject private var cfgStore = Storage.shared.alarmConfiguration

    var body: some View {
        if cfgStore.value.usesFocus {
            AlarmModeLevelsSection(alarm: $alarm, config: cfgStore.value)
                .onAppear { alarm.fillModeLevelsIfMissing(hasNight: cfgStore.value.hasNight) }
        } else {
            Section(header: Text("Active During")) {
                AlarmEnumMenuPicker(title: "Active",
                                    selection: $alarm.activeOption)
            }
        }
    }
}

/// One row per alarm mode with the alarm's level in it. A Temporary alarm has a
/// single sound choice that applies in every mode.
struct AlarmModeLevelsSection: View {
    @Binding var alarm: Alarm
    let config: AlarmConfiguration

    /// Alarms that announce a single event offer no repeat.
    private var levels: [AlarmModeLevel] {
        let all: [AlarmModeLevel] = alarm.type == .temporary ? [.silent, .once, .repeat] : AlarmModeLevel.allCases
        return alarm.type.announcesSingleEvent ? all.filter { $0 != .repeat } : all
    }

    /// A level the picker does not offer shows as the nearest one it does: repeat as
    /// sound once for alarms that offer no repeat.
    private func binding(_ modeID: String) -> Binding<AlarmModeLevel> {
        Binding(
            get: {
                let level = alarm.level(inMode: modeID)
                return levels.contains(level) ? level : .once
            },
            set: { alarm.setLevel($0, inMode: modeID, config: config) }
        )
    }

    var body: some View {
        if alarm.type == .temporary {
            Section(header: Text("Sound"), footer: Text("A temporary alert fires in every alarm mode.")) {
                levelPicker("Sound", modeID: AlarmMode.defaultID)
            }
        } else {
            Section(header: Text("Alarm Modes"),
                    footer: Text("What this alarm does in each mode. An alarm that is off in the current mode waits and fires when a mode change turns it on, if its condition still holds."))
            {
                ForEach(config.allModes) { mode in
                    levelPicker(mode.name, mode: mode, modeID: mode.id)
                }
            }
        }
    }

    private func levelPicker(_ title: String, mode: AlarmMode? = nil, modeID: String) -> some View {
        Picker(selection: binding(modeID)) {
            ForEach(levels, id: \.self) { level in
                Text(level.displayName).tag(level)
            }
        } label: {
            if let mode {
                HStack(spacing: 12) {
                    SettingsIcon(symbol: mode.filledIcon, color: mode.tint)
                    Text(title)
                }
            } else {
                Text(title)
            }
        }
        .tint(.secondary)
    }
}
