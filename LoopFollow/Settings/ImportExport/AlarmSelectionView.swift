// LoopFollow
// AlarmSelectionView.swift

import SwiftUI

struct AlarmSelectionView: View {
    @ObservedObject private var allAlarms = Storage.shared.alarms
    @State private var selectedAlarmIds: Set<UUID> = []

    let exportedAlarmIds: Set<UUID>
    let onConfirm: ([Alarm]) -> Void
    let onCancel: () -> Void

    private var selectedAlarms: [Alarm] {
        allAlarms.value.filter { selectedAlarmIds.contains($0.id) }
    }

    private var allSelected: Bool {
        selectedAlarms.count == allAlarms.value.count
    }

    var body: some View {
        let code = selectedAlarms.isEmpty ? nil : AlarmQRCode(.fromSelectedAlarms(selectedAlarms))

        NavigationView {
            VStack {
                selectionSummary(code)

                List {
                    ForEach(allAlarms.value) { alarm in
                        AlarmSelectionRow(
                            alarm: alarm,
                            isSelected: selectedAlarmIds.contains(alarm.id),
                            isExported: exportedAlarmIds.contains(alarm.id),
                            onToggle: { toggleAlarm(alarm) }
                        )
                    }
                }
            }
            .navigationTitle("Select Alarms to Export")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarItems(
                leading: Button("Cancel") {
                    onCancel()
                },
                trailing: Button("Export") {
                    onConfirm(selectedAlarms)
                }
                .disabled(code?.fits != true)
            )
        }
    }

    private func selectionSummary(_ code: AlarmQRCode?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Selected Alarms: \(selectedAlarms.count)")
                    .font(.headline)
                Spacer()
                Button(allSelected ? "Deselect All" : "Select All") {
                    selectedAlarmIds = allSelected ? [] : Set(allAlarms.value.map(\.id))
                }
                .disabled(allAlarms.value.isEmpty)
            }

            if let code {
                if !code.fits {
                    Text("Too many alarms for one QR code. Deselect some and export them in a second code. Importing a code keeps the alarms already on the other phone.")
                        .font(.caption)
                        .foregroundColor(.red)
                } else if code.isCompressed {
                    Text("The phone that scans this code needs this version of LoopFollow or later. For an older version, select fewer alarms.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding()
        .background(Color(.systemGray6))
    }

    private func toggleAlarm(_ alarm: Alarm) {
        if selectedAlarmIds.contains(alarm.id) {
            selectedAlarmIds.remove(alarm.id)
        } else {
            selectedAlarmIds.insert(alarm.id)
        }
    }
}

struct AlarmSelectionRow: View {
    let alarm: Alarm
    let isSelected: Bool
    let isExported: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(alarm.name)
                            .font(.headline)

                        if isExported {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.green)
                                .font(.caption)
                        }
                    }

                    Text(alarmTypeDescription)
                        .font(.caption)
                        .foregroundColor(.secondary)

                    if let aboveBG = alarm.aboveBG {
                        Text("Above: \(String(format: "%.0f", aboveBG))")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }

                    if let belowBG = alarm.belowBG {
                        Text("Below: \(String(format: "%.0f", belowBG))")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }

                Spacer()

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(isSelected ? .blue : .primary)
                    .font(.title2)
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }

    private var alarmTypeDescription: String {
        switch alarm.type {
        case .temporary:
            return "Temporary Alert"
        case .iob:
            return "IOB Alert"
        case .cob:
            return "COB Alert"
        case .low:
            return "Low BG Alert"
        case .high:
            return "High BG Alert"
        case .fastDrop:
            return "Fast Drop Alert"
        case .fastRise:
            return "Fast Rise Alert"
        case .missedReading:
            return "Missed Reading Alert"
        case .notLooping:
            return "Not Looping Alert"
        case .missedBolus:
            return "Missed Bolus Alert"
        case .futureCarbs:
            return "Future Carbs Alert"
        case .sensorChange:
            return "Sensor Change Alert"
        case .pumpChange:
            return "Pump Change Alert"
        case .pump:
            return "Pump Insulin Alert"
        case .pumpBattery:
            return "Pump Battery Alert"
        case .battery:
            return "Low Battery"
        case .batteryDrop:
            return "Battery Drop"
        case .recBolus:
            return "Rec. Bolus"
        case .overrideStart:
            return "Override Started"
        case .overrideEnd:
            return "Override Ended"
        case .tempTargetStart:
            return "Temp Target Started"
        case .tempTargetEnd:
            return "Temp Target Ended"
        case .buildExpire:
            return "Looping app expiration"
        case .dbSize:
            return "Nightscout Database Size"
        }
    }
}

#Preview {
    AlarmSelectionView(
        exportedAlarmIds: [],
        onConfirm: { _ in },
        onCancel: {}
    )
}
