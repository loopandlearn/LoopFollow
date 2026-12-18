// LoopFollow
// LastLoopTime.swift

import Foundation

/// When the looping app last completed a loop cycle, read from one devicestatus.
///
/// Trio uploads a devicestatus after every determination, also when the
/// determination could not be enacted on the pump, and stamps `pump.clock` with
/// the upload time. For Trio the cycle time is therefore the timestamp of
/// `openaps.enacted`: Trio re-sends its last enacted determination, so that
/// timestamp stays put while the pump cannot be reached. Trio enacts nothing
/// while the pump is suspended, so a suspended pump counts as not looping.
///
/// The enacted timestamp in Nightscout can trail a working loop: Trio's
/// devicestatus upload after an enact does not always reach Nightscout, and
/// cycles that need no pump change often leave the earlier enacted
/// determination in place. A temp basal or automatic bolus that Trio uploads
/// as a treatment shows that the pump was reached at that time, so for Trio
/// the latest such treatment also counts as a loop cycle (`trioPumpDelivery`).
///
/// A determination that keeps the running temp basal and gives no bolus needs
/// nothing from the pump, so it often leaves no newer enacted time or
/// treatment behind. While the newest temp basal that Trio uploaded is within
/// its planned duration, such a determination also counts as a loop cycle
/// (`trioIdleCycle`, `trioCycleDuringTemp`). It does not show that the pump was
/// reached: a pump that cannot be reached shows Not Looping once Trio needs a
/// change from it or the temp basal's planned duration is over. A
/// determination that asks for a change counts only once an enacted time or a
/// treatment shows it. Trio uploads a temp basal set by hand like its own and
/// keeps uploading determinations while it runs, but enacts none, so these
/// determinations count only while Trio set the running temp basal
/// (`trioSetTemp`).
///
/// `pump.clock` remains the cycle time when Trio leaves out `enacted` (open
/// loop), and for every other uploader. Loop records without `pump.clock` use
/// the loop timestamp.
///
/// A time more than `futureTolerance` after now comes from a clock that runs
/// ahead and does not count: taken as the last loop, it would hold off Not
/// Looping until real time caught up with it.
enum LastLoopTime {
    static let futureTolerance: TimeInterval = 60

    static func resolve(
        deviceStatus: [String: AnyObject],
        formatter: ISO8601DateFormatter,
        now: Date = Date()
    ) -> TimeInterval? {
        recordedTime(deviceStatus: deviceStatus, formatter: formatter)
            .flatMap { notAhead($0, now: now) }
    }

    private static func notAhead(_ time: TimeInterval, now: Date) -> TimeInterval? {
        time <= now.timeIntervalSince1970 + futureTolerance ? time : nil
    }

    private static func recordedTime(deviceStatus: [String: AnyObject], formatter: ISO8601DateFormatter) -> TimeInterval? {
        func time(_ value: AnyObject?) -> TimeInterval? {
            (value as? String).flatMap { formatter.date(from: $0) }?.timeIntervalSince1970
        }

        let pump = deviceStatus["pump"] as? [String: AnyObject]

        if deviceStatus["device"] as? String == "Trio",
           let openaps = deviceStatus["openaps"] as? [String: AnyObject],
           let enacted = openaps["enacted"] as? [String: AnyObject]
        {
            if enacted["received"] as? Bool == false {
                return nil
            }
            if let enactedTime = time(enacted["timestamp"]) {
                return enactedTime
            }
        }

        if let clock = pump?["clock"] as? String {
            return time(clock as AnyObject)
        }
        if let loop = deviceStatus["loop"] as? [String: AnyObject] {
            return time(loop["timestamp"])
        }
        return nil
    }

    /// The time of the newest temp basal or automatic bolus that Trio uploaded,
    /// ignoring entries dated more than a minute after `now`.
    static func trioPumpDelivery(treatments: [[String: AnyObject]], now: Date = Date()) -> TimeInterval? {
        let latest = now.timeIntervalSince1970 + futureTolerance
        return treatments
            .filter { entry in
                guard entry["enteredBy"] as? String == "Trio" else { return false }
                switch entry["eventType"] as? String {
                case "Temp Basal", "SMB":
                    return true
                case "Correction Bolus", "Bolus":
                    return entry["automatic"] as? Bool == true
                default:
                    return false
                }
            }
            .compactMap { NightscoutUtils.treatmentDate(from: $0)?.timeIntervalSince1970 }
            .filter { $0 <= latest }
            .max()
    }

    /// The planned span of the newest temp basal that Trio uploaded, ignoring
    /// entries dated more than a minute after `now`. Trio 1.0 uploads a temp
    /// basal with its planned duration and shortens it once the next one starts
    /// or the pump is suspended.
    static func trioRunningTemp(treatments: [[String: AnyObject]], now: Date = Date()) -> ClosedRange<TimeInterval>? {
        let latest = now.timeIntervalSince1970 + futureTolerance
        guard let (start, entry) = treatments
            .filter({ $0["enteredBy"] as? String == "Trio" && $0["eventType"] as? String == "Temp Basal" })
            .compactMap({ entry in NightscoutUtils.treatmentDate(from: entry).map { ($0.timeIntervalSince1970, entry) } })
            .filter({ $0.0 <= latest })
            .max(by: { $0.0 < $1.0 }),
            let minutes = (entry["duration"] as? NSNumber)?.doubleValue,
            minutes > 0
        else { return nil }
        return start ... (start + minutes * 60)
    }

    /// The wordings oref uses for a determination that keeps the running temp basal.
    private static let keepTempReason = try! NSRegularExpression(
        pattern: #"no temp required|temp -?[\d.]+ (~|>~|~<|&gt;~|~&lt;) req"#
    )

    /// The time of the Trio determination in `deviceStatus` when it keeps the
    /// running temp basal and gives no bolus, or nil. Its reason must use one
    /// of the wordings for keeping the temp, since Trio uploads a request to
    /// cancel the temp with the same rate and duration. Times more than a
    /// minute after `now` give nil.
    static func trioIdleCycle(
        deviceStatus: [String: AnyObject],
        formatter: ISO8601DateFormatter,
        now: Date = Date()
    ) -> TimeInterval? {
        guard deviceStatus["device"] as? String == "Trio",
              let openaps = deviceStatus["openaps"] as? [String: AnyObject],
              let suggested = openaps["suggested"] as? [String: AnyObject]
        else { return nil }
        if let enacted = openaps["enacted"] as? [String: AnyObject], enacted["received"] as? Bool == false {
            return nil
        }
        if ((suggested["units"] as? NSNumber)?.doubleValue ?? 0) > 0 {
            return nil
        }
        if ((suggested["duration"] as? NSNumber)?.doubleValue ?? 0) > 0 {
            return nil
        }
        guard let reason = suggested["reason"] as? String,
              keepTempReason.firstMatch(in: reason, range: NSRange(reason.startIndex..., in: reason)) != nil,
              reason.range(of: "cancel", options: .caseInsensitive) == nil,
              let time = (suggested["timestamp"] as? String).flatMap({ formatter.date(from: $0) })?.timeIntervalSince1970,
              time <= now.timeIntervalSince1970 + futureTolerance
        else { return nil }
        return time
    }

    /// The time of the Trio determination in `deviceStatus` when it asks for a
    /// temp basal, or nil.
    static func trioTempRequest(
        deviceStatus: [String: AnyObject],
        formatter: ISO8601DateFormatter,
        now: Date = Date()
    ) -> TimeInterval? {
        guard deviceStatus["device"] as? String == "Trio",
              let openaps = deviceStatus["openaps"] as? [String: AnyObject],
              let suggested = openaps["suggested"] as? [String: AnyObject],
              ((suggested["duration"] as? NSNumber)?.doubleValue ?? 0) > 0
        else { return nil }
        return ((suggested["deliverAt"] ?? suggested["timestamp"]) as? String)
            .flatMap { formatter.date(from: $0) }
            .flatMap { notAhead($0.timeIntervalSince1970, now: now) }
    }

    /// The time of Trio's enacted determination in `deviceStatus`, or nil.
    static func trioEnactedTime(
        deviceStatus: [String: AnyObject],
        formatter: ISO8601DateFormatter,
        now: Date = Date()
    ) -> TimeInterval? {
        guard deviceStatus["device"] as? String == "Trio",
              let openaps = deviceStatus["openaps"] as? [String: AnyObject],
              let enacted = openaps["enacted"] as? [String: AnyObject],
              enacted["received"] as? Bool != false
        else { return nil }
        return (enacted["timestamp"] as? String)
            .flatMap { formatter.date(from: $0) }
            .flatMap { notAhead($0.timeIntervalSince1970, now: now) }
    }

    /// Whether Trio set the temp basal that started at `start`: Trio has
    /// enacted a determination since then, or the temp basal started within 15
    /// seconds after a determination that asked for one.
    static func trioSetTemp(start: TimeInterval, enacted: TimeInterval?, request: TimeInterval?) -> Bool {
        if let enacted, enacted >= start { return true }
        if let request, start >= request, start - request <= 15 { return true }
        return false
    }

    /// `idleCycle` when it ran while `runningTemp` was planned to run and Trio
    /// set that temp basal, otherwise nil.
    static func trioCycleDuringTemp(
        _ idleCycle: TimeInterval?,
        runningTemp: ClosedRange<TimeInterval>?,
        enacted: TimeInterval?,
        request: TimeInterval?
    ) -> TimeInterval? {
        guard let idleCycle, let runningTemp,
              idleCycle >= runningTemp.lowerBound, idleCycle < runningTemp.upperBound,
              trioSetTemp(start: runningTemp.lowerBound, enacted: enacted, request: request)
        else { return nil }
        return idleCycle
    }
}
