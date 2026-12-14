// LoopFollow
// LoopFollowStats.swift

import AIDReportKit
import AIDReportNightscout
import Foundation

enum LoopFollowStatsError: LocalizedError {
    case nightscoutNotConfigured

    var errorDescription: String? {
        "Statistics reports read from Nightscout. Add your Nightscout URL in Settings first."
    }
}

/// AIDReportKit entry points. Reports read Nightscout: the full history, with the site's basal
/// profile filling the time no temp basal covers.
enum LoopFollowStats {
    static var displayUnit: GlucoseUnit {
        UnitSettingsStore.shared.glucoseUnit == .mmolL ? .mmolL : .mgdL
    }

    static var info: DataSourceInfo {
        DataSourceInfo(
            app: .loopFollow,
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
            displayUnit: displayUnit
        )
    }

    /// Full-history source backed by the Nightscout site LoopFollow follows; `nil` when
    /// only Dexcom Share is configured (no treatments are available then).
    static func nightscoutSource() -> NightscoutTherapyDataSource? {
        let urlString = Storage.shared.url.value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !urlString.isEmpty, let url = URL(string: urlString) else { return nil }
        let token = Storage.shared.token.value
        return NightscoutTherapyDataSource(
            configuration: NightscoutConfiguration(baseURL: url, token: token.isEmpty ? nil : token),
            info: info
        )
    }

    /// The clock a report keeps. Days, times of day and midnight have to be those of the person
    /// followed, and a follower is often somewhere else:
    /// - LoopFollow's Time Zone Override when it is on, as everywhere else in the app;
    /// - otherwise the looping phone's time zone from the Nightscout profile, when that is a
    ///   different clock from this device's right now;
    /// - otherwise this device's. It is preferred over an equal profile zone because Loop uploads
    ///   a fixed offset ("ETC/GMT-1") that knows nothing of daylight saving time.
    static func reportTimeZone(profile: TimeZone?) -> TimeZone {
        let display = dateTimeUtils.displayTimeZone()
        guard !Storage.shared.graphTimeZoneEnabled.value,
              let profile,
              profile.secondsFromGMT() != display.secondsFromGMT()
        else { return display }
        return profile
    }

    /// Report from Nightscout, in the looper's time zone, with the site's basal profile filling
    /// gaps between temp basals and its carb ratios, ISF and targets on the Insulin and Settings pages.
    static func report(_ definition: ReportDefinition = .standard) async throws -> TherapyReport? {
        guard let site = nightscoutSource() else { return nil }
        // The report is still worth having without the profile: it then keeps this device's
        // clock and counts recorded basal only.
        var profile: NightscoutProfile?
        do {
            profile = try await site.profile()
        } catch {
            LogManager.shared.log(category: .nightscout, message: "Statistics report, error fetching profile data: \(error.localizedDescription)")
        }
        let source = site.usingTimeZone(reportTimeZone(profile: profile?.timeZone))
        // Every basal schedule the site has had over the period, so days before a settings change
        // are counted with the schedule in force then. Without it the report uses today's
        // schedule for the whole period, and says so.
        let now = Date()
        var history: BasalScheduleHistory?
        do {
            history = try await site.basalScheduleHistory(in: definition.range.resolve(now: now))
        } catch {
            LogManager.shared.log(category: .nightscout, message: "Statistics report, error fetching basal schedule history: \(error.localizedDescription)")
        }
        // The header names the looping app, its pump and CGM and its loop mode, as far as the
        // site has them; without them it names LoopFollow.
        var device: NightscoutDeviceInfo?
        do {
            device = try await site.deviceInfo(now: now)
        } catch {
            LogManager.shared.log(category: .nightscout, message: "Statistics report, error fetching device status: \(error.localizedDescription)")
        }
        let options = ReportOptions(
            basalSchedule: profile?.basalSchedule,
            basalScheduleHistory: history,
            therapySettings: profile?.therapySettings,
            metadata: (device ?? NightscoutDeviceInfo()).metadata(follower: "LoopFollow", followerVersion: info.appVersion),
            // Dates and times as everywhere else on this phone, 12- or 24-hour clock included.
            locale: .current
        )
        return try await AIDReport.generate(definition, from: source, options: options, now: now)
    }

    /// Like `report(_:)`, but throws a readable error when no Nightscout site is configured.
    static func makeReport(_ definition: ReportDefinition) async throws -> TherapyReport {
        guard let report = try await report(definition) else {
            throw LoopFollowStatsError.nightscoutNotConfigured
        }
        return report
    }
}
