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
