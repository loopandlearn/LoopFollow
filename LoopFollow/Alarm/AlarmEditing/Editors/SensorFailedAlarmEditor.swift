// LoopFollow
// SensorFailedAlarmEditor.swift

import SwiftUI

struct SensorFailedAlarmEditor: View {
    @Binding var alarm: Alarm

    var body: some View {
        Group {
            InfoBanner(
                text: "Alerts when the CGM reports that the sensor failed. " +
                    "Needs Loop or Trio to upload CGM sensor states to Nightscout.",
                alarmType: alarm.type
            )

            AlarmGeneralSection(alarm: $alarm)

            AlarmActiveSection(alarm: $alarm)
            AlarmAudioSection(alarm: $alarm, hideRepeat: true)
            AlarmSnoozeSection(alarm: $alarm)
        }
    }
}
