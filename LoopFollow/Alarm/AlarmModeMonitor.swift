// LoopFollow
// AlarmModeMonitor.swift

import AppIntents
import Combine
import Foundation
import UIKit

/// Keeps the Focus filter's current alarm mode for the alarm checks, and mirrors the
/// configured modes to the App Group, where the filter offers them (Default excluded).
/// The mode comes from the filter's own record in the App Group, announced by a Darwin
/// notification, and from reading the filter; the last one is kept across launches.
final class AlarmModeMonitor: ObservableObject {
    static let shared = AlarmModeMonitor()

    /// How long a read of the filter may take.
    static let readTimeout: TimeInterval = 5

    /// The mode id the Focus filter names; nil is no mode (Default).
    @Published private(set) var focusModeID: String?
    /// When that mode was taken.
    @Published private(set) var readAt: Date?
    /// When the phone's mode last changed.
    @Published private(set) var modeChangedAt: Date?
    /// The mode LF Hub holds for this phone, from its status.
    @Published private(set) var hubMode: HubClient.Status.Mode?

    static var focusModeID: String? { shared.focusModeID }

    private let stored = StorageValue<AlarmModeSignal.Reading?>(key: "alarmFocusModeReading", defaultValue: nil)
    private var cancellables = Set<AnyCancellable>()
    private var started = false
    private var reading = false

    private init() {
        if let reading = stored.value {
            focusModeID = reading.modeID
            readAt = reading.at
            modeChangedAt = reading.at
        }
    }

    /// Mirrors the modes now and after every change of the configuration, gives alarms
    /// without levels their clock levels while in Focus, takes the filter's record now,
    /// on its Darwin notification and on each return to the foreground, and reads the
    /// filter.
    func start() {
        guard !started else { return }
        started = true
        Storage.shared.alarmConfiguration.$value
            .sink { [weak self] config in
                let wrote = Self.mirror(config)
                let follows = AlarmModeSignal.followsFocus
                AlarmModeSignal.followsFocus = config.usesFocus
                if wrote || follows != config.usesFocus { Self.refreshModeBadges() }
                self?.refresh(config: config)
            }
            .store(in: &cancellables)
        Storage.shared.alarms.$value
            .combineLatest(Storage.shared.alarmConfiguration.$value)
            .sink { alarms, config in
                guard AlarmModeEditing.filledLevels(alarms, config: config) != nil else { return }
                DispatchQueue.main.async {
                    let store = Storage.shared
                    if let filled = AlarmModeEditing.filledLevels(store.alarms.value, config: store.alarmConfiguration.value) {
                        store.alarms.value = filled
                    }
                }
            }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)
            .sink { [weak self] _ in
                self?.signalReceived()
                if AlarmModeSignal.pendingReport != nil {
                    Task { await HubClient.shared.reportFocusMode() }
                }
            }
            .store(in: &cancellables)
        HubClient.shared.hubInfo.$value.map { _ in () }
            .merge(with: Storage.shared.backgroundRefreshType.$value.map { _ in () },
                   Storage.shared.alarmConfiguration.$value.map { _ in () })
            .receive(on: DispatchQueue.main)
            .map { _ in Self.hubLacksModes(Storage.shared.alarmConfiguration.value) }
            .removeDuplicates()
            .sink { lacks in
                if lacks { LogManager.shared.log(category: .alarm, message: Self.hubLacksModesWarning) }
            }
            .store(in: &cancellables)
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), nil,
            { _, _, _, _, _ in DispatchQueue.main.async { AlarmModeMonitor.shared.signalReceived() } },
            AlarmModeSignal.darwinName as CFString, nil, .deliverImmediately
        )
        signalReceived()
    }

    /// Takes the mode the filter recorded in the App Group, then reads the filter.
    func signalReceived() {
        if let reading = AlarmModeSignal.lastReading { take(reading) }
        refresh()
    }

    /// Takes a mode newer than the one held. When it differs, the alarms are checked at once.
    func take(_ reading: AlarmModeSignal.Reading) {
        if let readAt, reading.at < readAt { return }
        let changed = reading.modeID != focusModeID
        focusModeID = reading.modeID
        readAt = reading.at
        stored.value = reading
        guard changed else { return }
        modeChangedAt = Date()
        LogManager.shared.log(category: .alarm, message: "Focus alarm mode: \(reading.modeID ?? AlarmMode.defaultID)")
        if Storage.shared.alarmConfiguration.value.usesFocus {
            TaskScheduler.shared.rescheduleTask(id: .alarmCheck, to: Date())
            Self.refreshModeBadges()
        }
    }

    /// Reads the filter's current mode while alarms follow a Focus.
    func refresh(config: AlarmConfiguration = Storage.shared.alarmConfiguration.value) {
        #if !targetEnvironment(macCatalyst)
            guard config.usesFocus, !reading else { return }
            reading = true
            Task { @MainActor in
                let stamp = Date()
                let result = await readFilter()
                reading = false
                if let result { take(AlarmModeSignal.Reading(modeID: result.value, at: stamp)) }
            }
        #endif
    }

    /// The filter's current mode id (nil value: no mode), or nil when it cannot be read
    /// within `readTimeout`.
    func readFilter() async -> ModeID? {
        #if targetEnvironment(macCatalyst)
            return nil
        #else
            do {
                let id = try await Self.withTimeout(Self.readTimeout) { try await AlarmModeFocusFilter.current.mode?.id }
                return ModeID(value: id)
            } catch {
                LogManager.shared.log(category: .alarm, message: "Focus alarm mode read failed: \(error.localizedDescription)")
                return nil
            }
        #endif
    }

    struct ModeID {
        let value: String?
    }

    struct TimedOut: LocalizedError {
        var errorDescription: String? { "timed out" }
    }

    /// Runs `operation` and gives up after `seconds`; the operation is left to finish.
    static func withTimeout<T>(_ seconds: TimeInterval, _ operation: @escaping () async throws -> T) async throws -> T {
        let once = Once()
        return try await withCheckedThrowingContinuation { continuation in
            Task {
                do {
                    let value = try await operation()
                    if once.claim() { continuation.resume(returning: value) }
                } catch {
                    if once.claim() { continuation.resume(throwing: error) }
                }
            }
            Task {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                if once.claim() { continuation.resume(throwing: TimedOut()) }
            }
        }
    }

    private final class Once {
        private let lock = NSLock()
        private var done = false

        func claim() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            guard !done else { return false }
            done = true
            return true
        }
    }

    // MARK: - LF Hub

    @MainActor func recordHubMode(_ mode: HubClient.Status.Mode?) {
        if hubMode != mode { hubMode = mode }
    }

    /// The hub follows the day and night times while the phone follows a Focus.
    static func hubLacksModes(_ config: AlarmConfiguration) -> Bool {
        config.usesFocus && HubClient.shared.isHubMode && !HubClient.shared.offers("modes")
    }

    static let hubLacksModesWarning = "LF Hub does not support alarm modes; it follows the day/night times."

    /// "LF Hub has: Weekend, since 08:02", while the hub takes alarm modes.
    func hubModeLine(_ config: AlarmConfiguration) -> String? {
        guard HubClient.shared.isConnected, HubClient.shared.offers("modes"), let hubMode else { return nil }
        return Self.hubModeLine(hubMode, config: config)
    }

    /// The hub's mode by name, since the hub's mode last changed; a hub that does not
    /// tell gives the time of the last report.
    static func hubModeLine(_ hubMode: HubClient.Status.Mode, config: AlarmConfiguration, calendar: Calendar = .current) -> String {
        let (name, since) = hubModeParts(hubMode, config: config, calendar: calendar)
        return since.map { "LF Hub has: \(name), since \($0)" } ?? "LF Hub has: \(name)"
    }

    /// "Night · 13:08" for a Settings row, while the hub takes alarm modes.
    func hubModeSummary(_ config: AlarmConfiguration) -> String? {
        guard HubClient.shared.isConnected, HubClient.shared.offers("modes"), let hubMode else { return nil }
        let (name, since) = Self.hubModeParts(hubMode, config: config)
        return since.map { "\(name) · \($0)" } ?? name
    }

    /// The name of the mode the hub uses and when it took it.
    static func hubModeParts(_ hubMode: HubClient.Status.Mode, config: AlarmConfiguration,
                             calendar: Calendar = .current) -> (name: String, since: String?)
    {
        let id = hubMode.effective ?? hubMode.id ?? AlarmMode.defaultID
        let name = config.mode(withID: id)?.name ?? id
        guard let since = hubMode.since ?? hubMode.reportedAt ?? hubMode.receivedAt else { return (name, nil) }
        let format: Date.FormatStyle = calendar.isDateInToday(since)
            ? .dateTime.hour().minute() : .dateTime.weekday(.abbreviated).hour().minute()
        return (name, since.formatted(format))
    }

    /// LF Hub has held another mode than this phone for more than two minutes.
    func hubModeDiffers(_ config: AlarmConfiguration, now: Date = Date()) -> Bool {
        guard HubClient.shared.isConnected, HubClient.shared.offers("modes"), let hubMode else { return false }
        return Self.modesDiffer(phone: config.resolvedModeID(focusModeID), hub: hubMode.effective ?? hubMode.id,
                                phoneChangedAt: modeChangedAt, now: now)
    }

    static func modesDiffer(phone: String, hub: String?, phoneChangedAt: Date?, now: Date) -> Bool {
        guard phone != (hub ?? AlarmMode.defaultID) else { return false }
        guard let phoneChangedAt else { return true }
        return now.timeIntervalSince(phoneChangedAt) > 120
    }

    /// Why alarms cannot follow a Focus on this phone now; nil when they can.
    static var focusUnavailableReason: String? {
        #if targetEnvironment(macCatalyst)
            return "Alarm modes need iOS Focus, which LoopFollow cannot use on a Mac."
        #else
            if HubClient.shared.isHubMode, !HubClient.shared.offers("modes") {
                return "LF Hub needs an update before alarms can follow a Focus."
            }
            return nil
        #endif
    }

    /// The modes for the App Group, Default included, with their icons and colors.
    static func sharedModes(_ config: AlarmConfiguration) -> [AlarmModeItem] {
        guard config.modes != nil else { return [] }
        return config.allModes.map { AlarmModeItem(id: $0.id, name: $0.name, icon: $0.filledIcon, color: $0.resolvedColor.rawValue) }
    }

    /// Writes the modes once Focus has been chosen; before that the App Group file is
    /// left as it is.
    @discardableResult
    static func mirror(_ config: AlarmConfiguration) -> Bool {
        guard config.modes != nil else { return false }
        let items = sharedModes(config)
        guard AlarmModeStore.load() != items else { return false }
        AlarmModeStore.save(items)
        return true
    }

    /// Redraws the Live Activity and sends the watch a new state, which both show the mode.
    private static func refreshModeBadges() {
        LiveActivityManager.shared.refreshFromCurrentState(reason: "alarm-mode")
    }
}
