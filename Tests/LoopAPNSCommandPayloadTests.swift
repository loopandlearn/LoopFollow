// LoopFollow
// LoopAPNSCommandPayloadTests.swift

import Foundation
@testable import LoopFollow
import Testing

struct LoopAPNSCommandPayloadTests {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)
    private let headerKeys: Set<String> = ["otp", "remote-address", "notes", "entered-by", "sent-at", "expiration", "alert"]

    @Test("carbs payload carries the loop.js keys")
    func carbsKeys() {
        let payload = LoopAPNSPayload(type: .carbs, carbsAmount: 30, absorptionTime: 3, consumedDate: now.addingTimeInterval(-600), otp: "123456")
        let json = LoopAPNSCommands.carbsCommandPayload(payload, now: now)
        #expect(Set(json.keys) == headerKeys.union(["carbs-entry", "absorption-time", "start-time"]))
        #expect(json["carbs-entry"] as? Double == 30)
        #expect(json["absorption-time"] as? Double == 3)
        #expect(json["otp"] as? String == "123456")
        #expect(json["remote-address"] as? String == "LoopFollow")
        #expect(json["entered-by"] as? String == "LoopFollow")
        #expect(json["notes"] as? String == "Sent via LoopFollow APNS")
        #expect(json["sent-at"] as? String == "2023-11-14T22:13:20.000Z")
        #expect(json["expiration"] as? String == "2023-11-14T22:25:20.000Z")
        #expect(json["start-time"] as? String == "2023-11-14T22:03:20.000Z")
        #expect(json["alert"] as? String == "Remote Carbs Entry: 30.0 grams\nAbsorption Time: 3.0 hours")
    }

    @Test("bolus payload carries the loop.js keys")
    func bolusKeys() {
        let json = LoopAPNSCommands.bolusCommandPayload(LoopAPNSPayload(type: .bolus, bolusAmount: 1.25, otp: "123456"), now: now)
        #expect(Set(json.keys) == headerKeys.union(["bolus-entry"]))
        #expect(json["bolus-entry"] as? Double == 1.25)
        #expect(json["alert"] as? String == "Remote Bolus Entry: 1.25 U")
        #expect(json["expiration"] as? String == "2023-11-14T22:25:20.000Z")
    }

    @Test("bolus and carbs carry the known-through id when set")
    func knownThroughID() {
        let marker = "6566a3c0a1b2c3d4e5f60718"
        let bolus = LoopAPNSCommands.bolusCommandPayload(LoopAPNSPayload(type: .bolus, bolusAmount: 1, otp: "123456"), knownThroughID: marker, now: now)
        let carbs = LoopAPNSCommands.carbsCommandPayload(LoopAPNSPayload(type: .carbs, carbsAmount: 20, otp: "123456"), knownThroughID: marker, now: now)
        #expect(bolus["known-through-id"] as? String == marker)
        #expect(carbs["known-through-id"] as? String == marker)

        let body = try? JSONSerialization.jsonObject(with: LoopAPNSCommands.apnsBody(bolus)) as? [String: Any]
        #expect(body?["known-through-id"] as? String == marker)
    }

    @Test("other commands keep the five minute expiration")
    func otherCommandsExpiration() {
        let json = LoopAPNSCommands.carbsDeleteCommandPayload(syncIdentifier: "SYNC-1", otp: "123456", now: now)
        #expect(json["expiration"] as? String == "2023-11-14T22:18:20.000Z")
    }

    @Test("carbs delete addresses the entry by sync identifier")
    func deleteKeys() {
        let json = LoopAPNSCommands.carbsDeleteCommandPayload(syncIdentifier: "SYNC-1", otp: "123456", now: now)
        #expect(Set(json.keys) == headerKeys.union(["carbs-delete"]))
        #expect(json["carbs-delete"] as? String == "SYNC-1")
        #expect(json["carbs-entry"] == nil)
    }

    @Test("carbs edit always sends amount, absorption and start time; food type only when set")
    func editKeys() {
        let json = LoopAPNSCommands.carbsEditCommandPayload(
            syncIdentifier: "SYNC-1",
            carbsAmount: 45,
            absorptionTimeHours: 2.5,
            foodType: nil,
            consumedDate: now.addingTimeInterval(-3600),
            otp: "123456",
            now: now
        )
        #expect(Set(json.keys) == headerKeys.union(["carbs-edit", "carbs-edit-entry", "carbs-edit-absorption-time", "carbs-edit-start-time"]))
        #expect(json["carbs-edit"] as? String == "SYNC-1")
        #expect(json["carbs-edit-entry"] as? Double == 45)
        #expect(json["carbs-edit-absorption-time"] as? Double == 2.5)
        #expect(json["carbs-edit-start-time"] as? String == "2023-11-14T21:13:20.000Z")
        #expect(json["carbs-entry"] == nil)
        #expect(json["start-time"] == nil)

        let withFood = LoopAPNSCommands.carbsEditCommandPayload(
            syncIdentifier: "SYNC-1", carbsAmount: 45, absorptionTimeHours: 2.5, foodType: "🍕", consumedDate: now, otp: "123456", now: now
        )
        #expect(withFood["carbs-edit-food-type"] as? String == "🍕")
    }

    @Test("carbs with recommended bolus uses its own keys, so Loop never reads it as plain carbs")
    func carbsBolusKeys() {
        let json = LoopAPNSCommands.carbsBolusCommandPayload(
            carbsAmount: 40,
            absorptionTimeHours: 3,
            foodType: nil,
            consumedDate: now.addingTimeInterval(-600),
            maxBolus: 4.5,
            otp: "123456",
            now: now
        )
        #expect(Set(json.keys) == headerKeys.union(["carbs-bolus-entry", "carbs-bolus-absorption-time", "carbs-bolus-start-time", "carbs-bolus-max-units"]))
        #expect(json["carbs-bolus-entry"] as? Double == 40)
        #expect(json["carbs-bolus-absorption-time"] as? Double == 3)
        #expect(json["carbs-bolus-start-time"] as? String == "2023-11-14T22:03:20.000Z")
        #expect(json["carbs-bolus-max-units"] as? Double == 4.5)
        #expect(json["expiration"] as? String == "2023-11-14T22:18:20.000Z")
        #expect(json["alert"] as? String == "Remote Carbs and Bolus: 40.0 grams\nAbsorption Time: 3.0 hours\nBolus: recommended, at most 4.50 U")
        #expect(json["carbs-entry"] == nil)
        #expect(json["bolus-entry"] == nil)

        let withFood = LoopAPNSCommands.carbsBolusCommandPayload(
            carbsAmount: 40, absorptionTimeHours: 3, foodType: "🌮", consumedDate: now, maxBolus: 4.5, otp: "123456", knownThroughID: "6566a3c0a1b2c3d4e5f60718", now: now
        )
        #expect(withFood["carbs-bolus-food-type"] as? String == "🌮")
        #expect(withFood["known-through-id"] as? String == "6566a3c0a1b2c3d4e5f60718")
    }

    @Test("profile switch names the profile and carries its fingerprint")
    func profileSwitchKeys() {
        let json = LoopAPNSCommands.profileSwitchCommandPayload(name: "Sport", fingerprint: "fec4f066b5a54ecd", otp: "123456", now: now)
        #expect(Set(json.keys) == headerKeys.union(["profile-switch", "profile-switch-fingerprint"]))
        #expect(json["profile-switch"] as? String == "Sport")
        #expect(json["profile-switch-fingerprint"] as? String == "fec4f066b5a54ecd")
        #expect(json["alert"] as? String == "Remote Profile Switch: Sport")
    }
}
