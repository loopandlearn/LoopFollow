// LoopFollow
// AlarmQRCodeTests.swift

import CoreImage
import Foundation
@testable import LoopFollow
import Testing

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

    private func render(_ text: String) throws -> CGImage {
        try #require(QRCodeGenerator.generateQRCode(
            from: text,
            size: CGSize(width: 300, height: 300),
            correctionLevel: AlarmQRCode.correctionLevel
        )?.cgImage)
    }

    private func scan(_ image: CGImage) -> String? {
        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                                  options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        return (detector?.features(in: CIImage(cgImage: image)).first as? CIQRCodeFeature)?.messageString
    }

    @Test("a code of the maximum length scans and has sharp modules and a quiet zone")
    func maxLength() throws {
        let characters = Array("ABCDEFGHabcdefgh0123456")
        let text = String((0 ..< AlarmQRCode.maxLength).map { characters[$0 * $0 % characters.count] })
        let image = try render(text)
        #expect(scan(image) == text)

        let side = image.width
        var gray = [UInt8](repeating: 0, count: side * side)
        let context = try #require(CGContext(data: &gray, width: side, height: side, bitsPerComponent: 8,
                                             bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(),
                                             bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        #expect(gray.allSatisfy { $0 < 8 || $0 > 247 })

        let dark = gray.indices.filter { gray[$0] < 128 }
        let modulePixels = side / (165 + 8)
        #expect(try #require(dark.map { $0 % side }.min()) >= 4 * modulePixels)
        #expect(try #require(dark.map { $0 % side }.max()) < side - 4 * modulePixels)
        #expect(try #require(dark.first) / side >= 4 * modulePixels)
        #expect(try #require(dark.last) / side < side - 4 * modulePixels)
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

        #expect(try scan(render(code.text)) == code.text)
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
