// LoopFollow
// LastLoopTime.swift

import Foundation

/// When the looping app last completed a loop cycle, read from one devicestatus.
///
/// Trio uploads a devicestatus after every determination, also when the
/// determination could not be enacted on the pump, and stamps `pump.clock` with
/// the upload time. For Trio the cycle time is therefore the timestamp of
/// `openaps.enacted`: Trio re-sends its last enacted determination, so that
/// timestamp stays put while the pump cannot be reached. Trio marks a
/// determination enacted after every cycle that reached the pump, including
/// cycles where no new temp basal or SMB was needed.
///
/// `pump.clock` remains the cycle time when Trio leaves out `enacted` (open
/// loop) or reports the pump suspended (Trio does not enact on a suspended pump
/// and counts the cycle as done), and for every other uploader. Loop records
/// without `pump.clock` use the loop timestamp.
enum LastLoopTime {
    static func resolve(deviceStatus: [String: AnyObject], formatter: ISO8601DateFormatter) -> TimeInterval? {
        func time(_ value: AnyObject?) -> TimeInterval? {
            (value as? String).flatMap { formatter.date(from: $0) }?.timeIntervalSince1970
        }

        let pump = deviceStatus["pump"] as? [String: AnyObject]

        if deviceStatus["device"] as? String == "Trio",
           let openaps = deviceStatus["openaps"] as? [String: AnyObject],
           let enacted = openaps["enacted"] as? [String: AnyObject],
           (pump?["status"] as? [String: AnyObject])?["suspended"] as? Bool != true
        {
            if enacted["received"] as? Bool == false { return nil }
            if let enactedTime = time(enacted["timestamp"]) { return enactedTime }
        }

        if let clock = pump?["clock"] as? String {
            return time(clock as AnyObject)
        }
        if let loop = deviceStatus["loop"] as? [String: AnyObject] {
            return time(loop["timestamp"])
        }
        return nil
    }
}
