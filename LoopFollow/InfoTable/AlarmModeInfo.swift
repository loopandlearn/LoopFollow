// LoopFollow
// AlarmModeInfo.swift

import Combine
import Foundation
import SwiftUI
import UIKit

/// Keeps the Alarm Mode info row current: the Focus mode's name while alarms follow a
/// Focus, else Day or Night by the day and night times.
final class AlarmModeInfoUpdater {
    private weak var infoManager: InfoManager?
    private var cancellables = Set<AnyCancellable>()
    private var boundaryTimer: Timer?

    init(infoManager: InfoManager) {
        self.infoManager = infoManager
        AlarmModeMonitor.shared.$focusModeID.map { _ in () }
            .merge(with: Storage.shared.alarmConfiguration.$value.map { _ in () },
                   NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification).map { _ in () },
                   NotificationCenter.default.publisher(for: .NSSystemClockDidChange).map { _ in () },
                   NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange).map { _ in () })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.update() }
            .store(in: &cancellables)
        update()
    }

    deinit {
        boundaryTimer?.invalidate()
    }

    /// Sets the row now and again at the next day or night start.
    func update(now: Date = Date()) {
        let config = Storage.shared.alarmConfiguration.value
        let shown = Self.display(config: config, focusModeID: AlarmModeMonitor.focusModeID, now: now)
        infoManager?.updateInfoData(type: .alarmMode, value: shown.text, symbol: shown.symbol, symbolColor: shown.color)
        boundaryTimer?.invalidate()
        boundaryTimer = nil
        guard !config.usesFocus else { return }
        let next = config.nextDayNightBoundary(after: now)
        let timer = Timer(fire: next.addingTimeInterval(1), interval: 0, repeats: false) { [weak self] _ in self?.update() }
        RunLoop.main.add(timer, forMode: .common)
        boundaryTimer = timer
    }

    static func text(config: AlarmConfiguration, focusModeID: String?, now: Date) -> String {
        display(config: config, focusModeID: focusModeID, now: now).text
    }

    /// The row's text and icon: the Focus mode's name, icon and color, else Day with a
    /// sun or Night with a moon.
    static func display(config: AlarmConfiguration, focusModeID: String?, now: Date) -> (text: String, symbol: String, color: Color) {
        if config.usesFocus {
            let mode = config.mode(withID: config.resolvedModeID(focusModeID)) ?? .builtInDefault
            return (mode.name, mode.filledIcon, mode.tint)
        }
        return config.isNight(at: now) ? ("Night", "moon.fill", .indigo) : ("Day", "sun.max.fill", .yellow)
    }
}

extension AlarmConfiguration {
    /// The next day or night start after `date`.
    func nextDayNightBoundary(after date: Date, calendar: Calendar = .current) -> Date {
        [dayStart, nightStart].compactMap { time in
            calendar.nextDate(after: date, matching: DateComponents(hour: time.hour, minute: time.minute, second: 0),
                              matchingPolicy: .nextTime)
        }.min() ?? date.addingTimeInterval(3600)
    }
}
