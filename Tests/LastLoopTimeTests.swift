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
}
