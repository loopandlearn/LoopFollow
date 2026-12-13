// LoopFollow
// SnoozerViewModel.swift

import Combine
import Foundation

final class SnoozerViewModel: ObservableObject {
    @Published var activeAlarm: Alarm?
    @Published var alarmTitle: String = ""
    @Published var snoozeUnits: Int = 5
    @Published var timeUnitLabel: String = "minutes"

    private var cancellables = Set<AnyCancellable>()

    init() {
        Observable.shared.currentAlarm.$value
            .map { id -> Alarm? in
                guard let id = id else { return nil }
                return Storage.shared.alarms.value.first { $0.id == id }
            }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] alarm in
                self?.activeAlarm = alarm
                if let a = alarm {
                    self?.alarmTitle = Observable.shared.currentAlarmTitleOverride.value ?? a.name
                    self?.snoozeUnits = a.snoozeDuration
                    self?.timeUnitLabel = a.type.snoozeTimeUnit.label
                }
            }
            .store(in: &cancellables)
        Observable.shared.currentAlarmTitleOverride.$value
            .receive(on: DispatchQueue.main)
            .sink { [weak self] title in
                guard let self, let alarm = self.activeAlarm else { return }
                self.alarmTitle = title ?? alarm.name
            }
            .store(in: &cancellables)
        if let alarm = activeAlarm {
            snoozeUnits = alarm.snoozeDuration
        }
    }

    /// The sounding alarm is joint and the hub offers joint alarms, so holding Snooze snoozes it on every phone.
    var isJoint: Bool {
        guard let alarm = activeAlarm, alarm.joint else { return false }
        return HubClient.shared.canBeJoint(alarm.type)
    }

    /// Snoozes the alarm on this phone (a joint one on this phone only).
    func snoozeTapped() {
        AlarmManager.shared.performSnooze(snoozeUnits)
    }

    /// Snoozes a joint alarm on every phone.
    func snoozeForEveryone() {
        AlarmManager.shared.performSnooze(snoozeUnits, forEveryone: true)
    }
}
