// LoopFollow
// JointAlarmTests.swift

import Foundation
@testable import LoopFollow
import Testing

struct JointAlarmTests {
    private func json(_ alarm: Alarm) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: JSONEncoder().encode(alarm)) as! [String: Any]
    }

    @Test("only a joint alarm carries the joint key, and an alarm without it is not joint")
    func jointKey() throws {
        var alarm = Alarm(type: .low)
        #expect(try json(alarm)["joint"] == nil)
        #expect(try JSONDecoder().decode(Alarm.self, from: JSONEncoder().encode(alarm)).joint == false)

        alarm.joint = true
        #expect(try json(alarm)["joint"] as? Bool == true)
        #expect(try JSONDecoder().decode(Alarm.self, from: JSONEncoder().encode(alarm)).joint == true)
    }
}

struct JointSnoozeTests {
    private let now = ISO8601DateFormatter().date(from: "2026-01-01T12:00:00Z")!

    private func snooze(_ type: AlarmType, minutes: Double) -> HubClient.JointSnooze {
        HubClient.JointSnooze(type: type.rawValue, until: now.addingTimeInterval(minutes * 60), by: "Phone A")
    }

    private func alarm(_ type: AlarmType = .low, joint: Bool, ownMinutes: Double? = nil) -> Alarm {
        var alarm = Alarm(type: type)
        alarm.joint = joint
        alarm.snoozedUntil = ownMinutes.map { now.addingTimeInterval($0 * 60) }
        return alarm
    }

    private func status(patient: [String: Any]) throws -> HubClient.Status {
        let json: [String: Any] = [
            "device": ["name": "Phone", "apnsConfigured": true,
                       "liveActivity": ["registered": false, "pushToStartRegistered": false, "renewalFailed": false]],
            "patient": patient,
            "live": ["connected": true, "staleAfterSeconds": 600],
        ]
        return try HubClient.decoder.decode(HubClient.Status.self, from: JSONSerialization.data(withJSONObject: json))
    }

    @Test("the status carries the joint snoozes, and a hub without them none")
    func statusDecodes() throws {
        let decoded = try status(patient: ["name": "Patient", "jointSnoozes": [
            ["type": "Low BG Alert", "until": "2026-01-01T12:30:00Z", "by": "Phone A", "at": "2026-01-01T12:00:00Z"],
        ]])
        #expect(decoded.patient.jointSnoozes == [snooze(.low, minutes: 30)])
        #expect(try status(patient: ["name": "Patient"]).patient.jointSnoozes == nil)
    }

    @Test("a joint snooze is found by its type while it has not ended")
    func findsByType() {
        let snoozes = [snooze(.high, minutes: 10), snooze(.low, minutes: 30)]
        #expect(HubClient.jointSnooze(for: .low, in: snoozes, now: now) == snoozes[1])
        #expect(HubClient.jointSnooze(for: .fastDrop, in: snoozes, now: now) == nil)
        #expect(HubClient.jointSnooze(for: .high, in: snoozes, now: now.addingTimeInterval(600)) == nil)
    }

    @Test("a joint alarm is snoozed until the later of its own snooze and the joint one")
    func laterSnoozeHolds() {
        let joint = snooze(.low, minutes: 30)
        #expect(HubClient.snoozedUntil(alarm(joint: true), joint: joint, now: now) == joint.until)
        #expect(HubClient.snoozedUntil(alarm(joint: true, ownMinutes: 60), joint: joint, now: now)
            == now.addingTimeInterval(3600))
        #expect(HubClient.snoozedUntil(alarm(joint: true, ownMinutes: 10), joint: joint, now: now) == joint.until)
        #expect(HubClient.snoozedUntil(alarm(joint: true), joint: joint, now: joint.until) == nil)
    }

    @Test("an alarm that is not joint keeps only its own snooze")
    func notJoint() {
        let joint = snooze(.low, minutes: 30)
        #expect(HubClient.snoozedUntil(alarm(joint: false), joint: joint, now: now) == nil)
        #expect(HubClient.snoozedUntil(alarm(joint: false, ownMinutes: 10), joint: joint, now: now)
            == now.addingTimeInterval(600))
        #expect(HubClient.snoozedUntil(alarm(joint: false, ownMinutes: -1), joint: nil, now: now) == nil)
    }
}
