// LoopFollow
// AlarmJointSection.swift

import SwiftUI

/// Joint Alarm: marks the alarm joint, so holding Snooze on it snoozes the joint alarms of its
/// type on every phone that follows the patient through LF Hub. While such a snooze holds, it
/// shows who snoozed and until when, with End for Everyone. Shown while the hub offers joint
/// alarms for the alarm's type, and for an alarm that is joint already, so it can be turned off.
struct AlarmJointSection: View {
    @Binding var alarm: Alarm

    @ObservedObject private var jointSnoozes = HubClient.shared.jointSnoozes
    @State private var confirmEnd = false
    @State private var ending = false
    @State private var error: String?

    private var offered: Bool { HubClient.shared.canBeJoint(alarm.type) }

    /// An alarm of this type the hub has, through which the joint snooze of the type ends.
    private var savedAlarmID: UUID? {
        let saved = Storage.shared.alarms.value.filter { $0.type == alarm.type }
        return saved.first { $0.id == alarm.id }?.id ?? saved.first?.id
    }

    var body: some View {
        if offered || alarm.joint {
            Section(header: Text("JOINT ALARM"), footer: Text(footer)) {
                Toggle("Joint Alarm", isOn: $alarm.joint)
                if alarm.joint, let snooze = HubClient.shared.jointSnooze(for: alarm.type) {
                    Label("Snoozed for everyone until \(Self.time(snooze.until)) by \(snooze.by)", systemImage: "zzz")
                        .foregroundColor(.secondary)
                    if savedAlarmID != nil {
                        Button("End for Everyone", role: .destructive) { confirmEnd = true }
                            .disabled(ending)
                    }
                }
            }
            .confirmationDialog("The joint \(alarm.type.rawValue) alarms sound again on every phone.",
                                isPresented: $confirmEnd, titleVisibility: .visible)
            {
                Button("End for Everyone", role: .destructive) { endForEveryone() }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Joint Alarm", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK", role: .cancel) { error = nil }
            } message: {
                Text(error ?? "")
            }
        }
    }

    private var footer: String {
        guard offered else {
            return "LF Hub does not offer joint alarms for this alarm now, so Snooze acts on this phone only."
        }
        let name = HubClient.shared.patientName.value
        let phones = name.isEmpty ? "every phone on LF Hub" : "every phone that follows \(name) through LF Hub"
        return "Hold Snooze on this alarm to snooze it on \(phones); a tap snoozes it on this phone only. "
            + "The other phones need a joint \(alarm.type.rawValue) alarm of their own. Each keeps its own limits and sound."
    }

    private func endForEveryone() {
        guard let id = savedAlarmID else { return }
        ending = true
        Task { @MainActor in
            do {
                try await HubClient.shared.endJointSnooze(id)
            } catch {
                self.error = HubClient.userMessage(for: error)
            }
            ending = false
        }
    }

    private static func time(_ date: Date) -> String {
        DateFormatter.localizedString(from: date, dateStyle: .none, timeStyle: .short)
    }
}
