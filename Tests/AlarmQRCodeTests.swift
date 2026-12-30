// LoopFollow
// AlarmQRCodeTests.swift

import CoreImage
import Foundation
@testable import LoopFollow
import Testing
import UIKit

struct AlarmQRCodeTests {
    private func export(_ count: Int) -> AlarmSettingsExport {
        let types = AlarmType.allCases
        let alarms = (0 ..< count).map { index in
            var alarm = Alarm(type: types[index % types.count])
            alarm.name = "\(alarm.type.rawValue) \(index) é"
            if index % 3 == 0 {
                alarm.isEnabled = false
                alarm.suppressIfRising = true
                alarm.snoozeDuration = 15
                alarm.playSoundOption = .day
                alarm.repeatSoundOption = .never
                alarm.soundDelay = 10
                alarm.activeOption = .night
            }
            return alarm
        }
        return AlarmSettingsExport(version: "1.0", alarms: alarms, alarmConfiguration: .default)
    }

    private func decode(_ text: String) throws -> AlarmSettingsExport {
        let json = try #require(AlarmQRCode.json(from: text))
        return try JSONDecoder().decode(AlarmSettingsExport.self, from: json)
    }

    @Test("five alarms fit as plain JSON", arguments: [1, 5])
    func plain(count: Int) throws {
        let export = export(count)
        let code = try #require(AlarmQRCode(export))
        #expect(code.fits)
        #expect(!code.isCompressed)
        #expect(try decode(code.text).alarms == export.alarms)
    }

    @Test("one alarm of every type fits in a code that scans")
    func everyType() throws {
        let export = export(AlarmType.allCases.count)
        let code = try #require(AlarmQRCode(export))
        #expect(code.fits, "\(code.text.utf8.count) characters")
        #expect(code.isCompressed)

        let image = try #require(QRCodeGenerator.generateQRCode(
            from: code.text,
            size: CGSize(width: 300, height: 300),
            foregroundColor: .black,
            backgroundColor: .white,
            correctionLevel: AlarmQRCode.correctionLevel
        )?.cgImage)
        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                                  options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        let scanned = detector?.features(in: CIImage(cgImage: image)).first as? CIQRCodeFeature
        #expect(scanned?.messageString == code.text)
        #expect(try decode(code.text).alarms == export.alarms)
        #expect(try decode(code.text).alarmConfiguration == export.alarmConfiguration)
    }

    @Test("too many alarms do not fit")
    func tooMany() throws {
        #expect(try #require(AlarmQRCode(export(200))).fits == false)
    }

    @Test("the regular encoding keeps every default field")
    func fullEncoding() throws {
        let json = try #require(export(2).encodeToJSON())
        #expect(json.contains("\"suppressIfRising\":false"))
        #expect(json.contains("\"soundDelay\":0"))
    }

    @Test("a damaged compressed code is rejected")
    func damaged() {
        #expect(AlarmQRCode.json(from: "LFZ1:###") == nil)
    }
}
