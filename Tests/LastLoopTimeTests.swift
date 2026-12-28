// LoopFollow
// LastLoopTimeTests.swift

import Foundation
@testable import LoopFollow
import Testing

struct LastLoopTimeTests {
    private let formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate, .withTime, .withDashSeparatorInDate, .withColonSeparatorInTime]
        return formatter
    }()

    private let enactedAt = "2026-12-03T10:00:04.512Z"
    private let suggestedAt = "2026-12-03T10:30:01.208Z"
    private let uploadedAt = "2026-12-03T10:30:05.871Z"

    private func seconds(_ iso: String) -> TimeInterval {
        formatter.date(from: iso)!.timeIntervalSince1970
    }

    private func trioStatus(
        enacted: [String: Any]? = nil,
        suspended: Bool = false,
        clock: String? = nil,
        device: String = "Trio"
    ) -> [String: AnyObject] {
        var openaps: [String: Any] = [
            "suggested": ["deliverAt": suggestedAt, "timestamp": suggestedAt, "bg": 110, "rate": 0.8, "duration": 30],
        ]
        openaps["enacted"] = enacted
        var pump: [String: Any] = [
            "status": ["status": suspended ? "suspended" : "normal", "suspended": suspended, "bolusing": false],
        ]
        pump["clock"] = clock ?? uploadedAt
        return ["device": device, "openaps": openaps, "pump": pump] as [String: Any] as [String: AnyObject]
    }

    private func enacted(_ timestamp: String, received: Bool? = true) -> [String: Any] {
        var enacted: [String: Any] = ["deliverAt": "2026-12-03T10:00:00.950Z", "timestamp": timestamp, "rate": 0.8, "duration": 30]
        enacted["received"] = received
        return enacted
    }

    private func resolve(_ status: [String: AnyObject]) -> TimeInterval? {
        LastLoopTime.resolve(deviceStatus: status, formatter: formatter)
    }

    // MARK: - Trio

    @Test("Trio uses the time the last determination was enacted")
    func trioEnactedTime() {
        #expect(resolve(trioStatus(enacted: enacted(enactedAt))) == seconds(enactedAt))
    }

    @Test("Trio uploads after a cycle that missed the pump keep the old enacted time")
    func trioPumpUnreachable() {
        let status = trioStatus(enacted: enacted(enactedAt), clock: "2026-12-03T11:30:05.000Z")
        #expect(resolve(status) == seconds(enactedAt))
    }

    @Test("Trio without enacted (open loop) uses the pump clock")
    func trioOpenLoop() {
        #expect(resolve(trioStatus()) == seconds(uploadedAt))
    }

    @Test("Trio with a suspended pump keeps the old enacted time")
    func trioSuspended() {
        #expect(resolve(trioStatus(enacted: enacted(enactedAt), suspended: true)) == seconds(enactedAt))
    }

    @Test("Trio enacted that was not received gives no loop time")
    func trioNotReceived() {
        #expect(resolve(trioStatus(enacted: enacted(enactedAt, received: false))) == nil)
    }

    @Test("Trio enacted without received uses its timestamp")
    func trioReceivedMissing() {
        #expect(resolve(trioStatus(enacted: enacted(enactedAt, received: nil))) == seconds(enactedAt))
    }

    @Test("Trio enacted without a readable timestamp uses the pump clock")
    func trioEnactedWithoutTimestamp() {
        #expect(resolve(trioStatus(enacted: ["rate": 0.8, "received": true])) == seconds(uploadedAt))
    }

    // MARK: - Other uploaders

    @Test("Other OpenAPS uploaders use the pump clock")
    func otherOpenAPSUploader() {
        let status = trioStatus(enacted: enacted(enactedAt), device: "openaps://AndroidAPS")
        #expect(resolve(status) == seconds(uploadedAt))
    }

    @Test("Loop uses the pump clock")
    func loopPumpClock() {
        let status = [
            "device": "loop://iPhone",
            "loop": ["timestamp": "2026-12-03T10:29:00Z"],
            "pump": ["clock": "2026-12-03T10:30:00Z"],
        ] as [String: Any] as [String: AnyObject]
        #expect(resolve(status) == seconds("2026-12-03T10:30:00Z"))
    }

    @Test("Loop without a pump clock uses the loop timestamp")
    func loopWithoutPumpClock() {
        let status = [
            "device": "loop://iPhone",
            "loop": ["timestamp": "2026-12-03T10:29:00Z"],
            "pump": ["reservoir": 120],
        ] as [String: Any] as [String: AnyObject]
        #expect(resolve(status) == seconds("2026-12-03T10:29:00Z"))
    }

    @Test("A devicestatus with neither pump clock nor loop gives no loop time")
    func nothingToRead() {
        let status = ["device": "Trio", "openaps": ["suggested": ["deliverAt": suggestedAt]]] as [String: Any] as [String: AnyObject]
        #expect(resolve(status) == nil)
    }

    // MARK: - Trio pump deliveries

    private let now = ISO8601DateFormatter().date(from: "2026-12-03T10:40:00Z")!

    private func treatment(_ eventType: String, at createdAt: String, enteredBy: String = "Trio", automatic: Bool? = nil) -> [String: AnyObject] {
        var entry: [String: Any] = ["eventType": eventType, "created_at": createdAt, "enteredBy": enteredBy]
        entry["automatic"] = automatic
        return entry as [String: Any] as [String: AnyObject]
    }

    private func delivery(_ treatments: [[String: AnyObject]]) -> TimeInterval? {
        LastLoopTime.trioPumpDelivery(treatments: treatments, now: now)
    }

    @Test("The newest Trio temp basal or SMB is the pump delivery time")
    func trioNewestDelivery() {
        let treatments = [
            treatment("Temp Basal", at: "2026-12-03T10:20:00.000Z"),
            treatment("SMB", at: "2026-12-03T10:35:00.000Z"),
            treatment("Temp Basal", at: "2026-12-03T10:30:00.000Z"),
        ]
        #expect(delivery(treatments) == seconds("2026-12-03T10:35:00.000Z"))
    }

    @Test("Automatic boluses count, manual boluses do not")
    func trioAutomaticBolus() {
        #expect(delivery([treatment("Correction Bolus", at: "2026-12-03T10:35:00.000Z", automatic: true)]) == seconds("2026-12-03T10:35:00.000Z"))
        #expect(delivery([treatment("Bolus", at: "2026-12-03T10:35:00.000Z")]) == nil)
    }

    @Test("Treatments from other uploaders and other event types do not count")
    func trioOtherTreatments() {
        let treatments = [
            treatment("Temp Basal", at: "2026-12-03T10:35:00.000Z", enteredBy: "loop://iPhone"),
            treatment("Profile Switch", at: "2026-12-03T10:36:00.000Z"),
            treatment("Carb Correction", at: "2026-12-03T10:37:00.000Z"),
        ]
        #expect(delivery(treatments) == nil)
    }

    @Test("Treatments dated in the future do not count")
    func trioFutureTreatment() {
        let treatments = [
            treatment("Temp Basal", at: "2026-12-03T10:30:00.000Z"),
            treatment("Temp Basal", at: "2161-05-04T23:10:26.570Z"),
        ]
        #expect(delivery(treatments) == seconds("2026-12-03T10:30:00.000Z"))
    }

    // MARK: - Trio cycles during a running temp basal

    private func tempBasal(at createdAt: String, minutes: Double?) -> [String: AnyObject] {
        var entry: [String: Any] = ["eventType": "Temp Basal", "created_at": createdAt, "enteredBy": "Trio", "rate": 0.0]
        entry["duration"] = minutes
        return entry as [String: Any] as [String: AnyObject]
    }

    @Test("The newest Trio temp basal gives the running temp span")
    func trioRunningTempSpan() {
        let treatments = [
            tempBasal(at: "2026-12-03T09:50:00.000Z", minutes: 5),
            tempBasal(at: "2026-12-03T09:55:00.000Z", minutes: 90),
            treatment("SMB", at: "2026-12-03T10:00:00.000Z"),
        ]
        let span = LastLoopTime.trioRunningTemp(treatments: treatments, now: now)
        #expect(span?.lowerBound == seconds("2026-12-03T09:55:00.000Z"))
        #expect(span?.upperBound == seconds("2026-12-03T11:25:00.000Z"))
    }

    @Test("A temp basal without duration gives no running temp")
    func trioRunningTempWithoutDuration() {
        #expect(LastLoopTime.trioRunningTemp(treatments: [tempBasal(at: "2026-12-03T09:55:00.000Z", minutes: 0)], now: now) == nil)
        #expect(LastLoopTime.trioRunningTemp(treatments: [tempBasal(at: "2026-12-03T09:55:00.000Z", minutes: nil)], now: now) == nil)
    }

    private func idleStatus(
        reason: String = "minGuardBG 34<70 75m left and 0 ~ req 0U/hr: no temp required",
        duration: Double = 0,
        units: Double? = nil,
        received: Bool = true,
        device: String = "Trio"
    ) -> [String: AnyObject] {
        var suggested: [String: Any] = ["timestamp": suggestedAt, "rate": 0.0, "duration": duration, "reason": reason]
        suggested["units"] = units
        let openaps: [String: Any] = ["suggested": suggested, "enacted": enacted(enactedAt, received: received)]
        return ["device": device, "openaps": openaps] as [String: Any] as [String: AnyObject]
    }

    private func idleCycle(_ status: [String: AnyObject], at: Date? = nil) -> TimeInterval? {
        LastLoopTime.trioIdleCycle(deviceStatus: status, formatter: formatter, now: at ?? now)
    }

    @Test("A Trio determination that keeps the temp is an idle cycle")
    func trioIdleCycle() {
        #expect(idleCycle(idleStatus()) == seconds(suggestedAt))
    }

    @Test("Determinations that ask for a change are no idle cycle")
    func trioChangeIsNoIdleCycle() {
        #expect(idleCycle(idleStatus(duration: 30)) == nil)
        #expect(idleCycle(idleStatus(units: 0.6)) == nil)
        #expect(idleCycle(idleStatus(reason: "Eventual BG 180 > 120; canceling temp")) == nil)
        #expect(idleCycle(idleStatus(reason: "Eventual BG 110 in range, a temp basal is active, canceling current temp")) == nil)
        #expect(idleCycle(idleStatus(reason: "Eventual BG 110 in range, no temp basal is active, doing nothing")) == nil)
        #expect(idleCycle(idleStatus(reason: "")) == nil)
    }

    @Test("Every keep-the-temp wording is an idle cycle", arguments: [
        "minGuardBG 34<70 75m left and 0 ~ req 0U/hr: no temp required",
        "Eventual BG 92 < 120, temp 0 ~< req 0U/hr. ",
        "Eventual BG 92 &lt; 120, temp 0 ~&lt; req 0U/hr. ",
        "Eventual BG 232 >= 135,  insulinReq 0.4 temp 1.2 >~ req 1.1U/hr. ",
        "Eventual BG 232 &gt;= 135, temp 1.2 &gt;~ req 1.1U/hr. ",
        "100 in range: no temp required, temp 1 ~ req 1U/hr. ",
    ])
    func trioKeepTempWording(reason: String) {
        #expect(idleCycle(idleStatus(reason: reason)) == seconds(suggestedAt))
    }

    @Test("An idle cycle dated in the future does not count")
    func trioFutureIdleCycle() {
        #expect(idleCycle(idleStatus(), at: Date(timeIntervalSince1970: seconds(suggestedAt) - 120)) == nil)
    }

    @Test("An idle cycle after an enact the pump missed does not count")
    func trioIdleCycleAfterMissedEnact() {
        #expect(idleCycle(idleStatus(received: false)) == nil)
    }

    @Test("Other uploaders have no idle cycle")
    func otherUploaderIdleCycle() {
        #expect(idleCycle(idleStatus(device: "openaps://iPhone")) == nil)
    }

    @Test("An idle cycle counts only while the temp is planned to run")
    func trioIdleCycleDuringTemp() {
        let temp = seconds("2026-12-03T10:00:00.000Z") ... seconds("2026-12-03T10:30:00.000Z")
        let during = seconds("2026-12-03T10:20:00.000Z")
        let enacted = seconds("2026-12-03T10:00:04.000Z")
        func cycle(_ idle: TimeInterval?, _ span: ClosedRange<TimeInterval>?) -> TimeInterval? {
            LastLoopTime.trioCycleDuringTemp(idle, runningTemp: span, enacted: enacted, request: nil)
        }
        #expect(cycle(during, temp) == during)
        #expect(cycle(seconds("2026-12-03T10:30:00.000Z"), temp) == nil)
        #expect(cycle(seconds("2026-12-03T09:59:00.000Z"), temp) == nil)
        #expect(cycle(during, nil) == nil)
        #expect(cycle(nil, temp) == nil)
    }

    @Test("A Trio determination that asks for a temp basal gives its time")
    func trioTempRequest() {
        func status(_ suggested: [String: Any], device: String = "Trio") -> [String: AnyObject] {
            ["device": device, "openaps": ["suggested": suggested]] as [String: Any] as [String: AnyObject]
        }
        #expect(LastLoopTime.trioTempRequest(deviceStatus: status(["deliverAt": suggestedAt, "timestamp": uploadedAt, "duration": 30]), formatter: formatter) == seconds(suggestedAt))
        #expect(LastLoopTime.trioTempRequest(deviceStatus: status(["timestamp": suggestedAt, "duration": 30]), formatter: formatter) == seconds(suggestedAt))
        #expect(LastLoopTime.trioTempRequest(deviceStatus: status(["deliverAt": suggestedAt, "duration": 0]), formatter: formatter) == nil)
        #expect(LastLoopTime.trioTempRequest(deviceStatus: status(["deliverAt": suggestedAt, "duration": 30], device: "openaps://iPhone"), formatter: formatter) == nil)
    }

    @Test("Trio's enacted time, unless the pump missed the enact")
    func trioEnactedTimeOfStatus() {
        #expect(LastLoopTime.trioEnactedTime(deviceStatus: idleStatus(), formatter: formatter) == seconds(enactedAt))
        #expect(LastLoopTime.trioEnactedTime(deviceStatus: idleStatus(received: false), formatter: formatter) == nil)
        #expect(LastLoopTime.trioEnactedTime(deviceStatus: trioStatus(), formatter: formatter) == nil)
    }

    @Test("Trio set the temp when it enacted since its start or the temp followed a request")
    func trioSetTemp() {
        let start = seconds("2026-12-03T10:00:00.000Z")
        #expect(LastLoopTime.trioSetTemp(start: start, enacted: start, request: nil))
        #expect(!LastLoopTime.trioSetTemp(start: start, enacted: start - 1, request: nil))
        #expect(LastLoopTime.trioSetTemp(start: start, enacted: start - 600, request: start - 2))
        #expect(LastLoopTime.trioSetTemp(start: start, enacted: nil, request: start - 15))
        #expect(!LastLoopTime.trioSetTemp(start: start, enacted: nil, request: start - 16))
        #expect(!LastLoopTime.trioSetTemp(start: start, enacted: nil, request: start + 1))
        #expect(!LastLoopTime.trioSetTemp(start: start, enacted: nil, request: nil))
    }

    @Test("Idle cycles during a temp basal set by hand do not count")
    func trioIdleCycleDuringManualTemp() {
        let temp = seconds("2026-12-03T10:00:00.000Z") ... seconds("2026-12-03T11:00:00.000Z")
        let during = seconds("2026-12-03T10:20:00.000Z")
        let enactedBefore = seconds("2026-12-03T09:55:03.000Z")
        #expect(LastLoopTime.trioCycleDuringTemp(during, runningTemp: temp, enacted: enactedBefore, request: nil) == nil)
        #expect(LastLoopTime.trioCycleDuringTemp(during, runningTemp: temp, enacted: enactedBefore, request: enactedBefore) == nil)
    }

    @Test("Idle cycles count after a temp that followed a request whose enact never reached Nightscout")
    func trioIdleCycleAfterUnseenEnact() {
        let start = seconds("2026-12-03T10:00:00.000Z")
        let temp = start ... start + 3600
        for minutes in stride(from: 5.0, through: 30, by: 5) {
            let idle = start + minutes * 60
            #expect(LastLoopTime.trioCycleDuringTemp(idle, runningTemp: temp, enacted: start - 600, request: start - 1) == idle)
        }
    }

    // MARK: - Clocks running ahead

    @Test("A loop time up to a minute after now counts, a later one does not", arguments: [
        ("2026-12-03T10:00:59Z", true), ("2026-12-03T10:01:01Z", false), ("2037-01-01T00:00:00Z", false),
    ])
    func futureLoopTime(time: String, counts: Bool) {
        let now = seconds("2026-12-03T10:00:00Z")
        let at = Date(timeIntervalSince1970: now)
        let trio = trioStatus(enacted: enacted(time), clock: "2026-12-03T09:59:00Z")
        let loop = ["device": "loop://iPhone", "pump": ["clock": time]] as [String: Any] as [String: AnyObject]
        let loopTimestamp = ["device": "loop://iPhone", "loop": ["timestamp": time]] as [String: Any] as [String: AnyObject]
        let openAPS = trioStatus(clock: time, device: "openaps://AndroidAPS")
        for status in [trio, loop, loopTimestamp, openAPS] {
            #expect(LastLoopTime.resolve(deviceStatus: status, formatter: formatter, now: at) == (counts ? seconds(time) : nil))
        }
        #expect(LastLoopTime.trioEnactedTime(deviceStatus: trio, formatter: formatter, now: at) == (counts ? seconds(time) : nil))
        let request = ["device": "Trio", "openaps": ["suggested": ["deliverAt": time, "duration": 30]]] as [String: Any] as [String: AnyObject]
        #expect(LastLoopTime.trioTempRequest(deviceStatus: request, formatter: formatter, now: at) == (counts ? seconds(time) : nil))
    }
}
