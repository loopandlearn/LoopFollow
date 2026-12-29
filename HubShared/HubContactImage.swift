// LoopFollow
// HubContactImage.swift

import Contacts
import Foundation
import UIKit

/// The contact trick in LF Hub mode. The app sleeps there, so the notification service
/// extension redraws the contact images from the hub's "Latest BG" push (`lfhubContact`),
/// with the contact settings the app shares through the App Group (`Config`).
enum HubContactImage {
    /// What the app's contact settings say, as the extension needs them.
    struct Config: Codable, Equatable {
        /// The contacts are named "<displayName> - BG" and so on, as the app names them.
        var displayName: String
        var backgroundColor: String
        var textColor: String
        /// The BG contact's text in range colors (ContactColorMode.dynamic).
        var dynamicColor: Bool
        var lowMgdl: Double
        var highMgdl: Double
        var mmol: Bool
        var trend: ContactIncludeOption
        var trendTarget: ContactType
        var delta: ContactIncludeOption
        var deltaTarget: ContactType
        var iob: ContactIncludeOption
        var iobTarget: ContactType
        /// The reading's time under the BG value, so the watch face shows how old it is.
        var showTime: Bool = false
    }

    /// The values the hub sends: the newest reading and the one before it in mg/dL, the
    /// reading's direction and the IOB.
    struct Reading: Equatable {
        let mgdl: Int
        let previousMgdl: Int?
        let direction: String?
        let iob: Double?
        /// When the reading was taken; the push's arrival without it.
        let at: Date

        init?(_ payload: [String: Any]) {
            guard let mgdl = (payload["mgdl"] as? NSNumber)?.intValue else { return nil }
            self.mgdl = mgdl
            previousMgdl = (payload["previous"] as? NSNumber)?.intValue
            direction = payload["direction"] as? String
            iob = (payload["iob"] as? NSNumber)?.doubleValue
            at = (payload["at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) } ?? Date()
        }
    }

    static let configKey = "lfhubContactConfig"

    private static var defaults: UserDefaults? {
        UserDefaults(suiteName: AppGroupID.current())
    }

    /// The app shares its contact settings while the hub draws the contacts; nil stops it.
    static func share(_ config: Config?) {
        guard let config, let data = try? JSONEncoder().encode(config) else {
            defaults?.removeObject(forKey: configKey)
            return
        }
        if defaults?.data(forKey: configKey) != data {
            defaults?.set(data, forKey: configKey)
        }
    }

    static var sharedConfig: Config? {
        guard let data = defaults?.data(forKey: configKey) else { return nil }
        return try? JSONDecoder().decode(Config.self, from: data)
    }

    // MARK: - Texts, as the app shows them

    struct Texts: Equatable {
        let bg: String
        let trend: String
        let delta: String
        let iob: String
        /// The reading's time, as the phone shows times (12 or 24 hours).
        let time: String
    }

    /// BGData's bgText, directionText and deltaText and InsulinMetric's IOB, from the hub's values.
    static func texts(_ reading: Reading, mmol: Bool, locale: Locale = .current) -> Texts {
        let bg: String
        if reading.mgdl <= 39 {
            bg = "LOW"
        } else if reading.mgdl >= 400 {
            bg = "HIGH"
        } else {
            bg = displayUnits(reading.mgdl, mmol: mmol, locale: locale)
        }
        var delta = ""
        if let previous = reading.previousMgdl {
            let change = reading.mgdl - previous
            delta = change < 0 ? displayUnits(change, mmol: mmol, locale: locale) : "+" + displayUnits(change, mmol: mmol, locale: locale)
        }
        let iob = reading.iob.map { value in
            number(value, maxFractionDigits: abs(value) >= 10 ? 0 : 1, minFractionDigits: 0, locale: locale)
        } ?? "--"
        let timeFormatter = DateFormatter()
        timeFormatter.locale = locale
        timeFormatter.dateStyle = .none
        timeFormatter.timeStyle = .short
        return Texts(bg: bg, trend: arrow(reading.direction), delta: delta, iob: iob, time: timeFormatter.string(from: reading.at))
    }

    /// Localizer.toDisplayUnits.
    private static func displayUnits(_ mgdl: Int, mmol: Bool, locale: Locale) -> String {
        let digits = mmol ? 1 : 0
        let value = mmol ? Double(mgdl) * GlucoseConversion.mgDlToMmolL : Double(mgdl)
        return number(value, maxFractionDigits: digits, minFractionDigits: digits, locale: locale)
    }

    private static func number(_ value: Double, maxFractionDigits: Int, minFractionDigits: Int, locale: Locale) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = maxFractionDigits
        formatter.minimumFractionDigits = minFractionDigits
        formatter.locale = locale
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    /// MainViewController.bgDirectionGraphic; no direction shows nothing.
    private static func arrow(_ direction: String?) -> String {
        guard let direction else { return "" }
        let graphics = ["Flat": "→", "DoubleUp": "↑↑", "SingleUp": "↑", "FortyFiveUp": "↗", "FortyFiveDown": "↘︎",
                        "SingleDown": "↓", "DoubleDown": "↓↓"]
        return graphics[direction] ?? "-"
    }

    // MARK: - Drawing and saving, as ContactImageUpdater does

    /// Redraws and saves each contact the settings ask for. Returns what happened, for the log.
    static func update(_ reading: Reading, config: Config) -> String {
        guard CNContactStore.authorizationStatus(for: .contacts) == .authorized else {
            return "no access to contacts"
        }
        let values = texts(reading, mmol: config.mmol)
        let store = CNContactStore()
        var done: [String] = []
        for type in ContactType.allCases {
            if type == .Delta, config.delta != .separate { continue }
            if type == .Trend, config.trend != .separate { continue }
            if type == .IOB, config.iob != .separate { continue }
            let name = "\(config.displayName) - \(type.rawValue)"
            guard let png = image(values, type: type, config: config, mgdl: reading.mgdl)?.pngData() else {
                done.append("\(type.rawValue) not drawn")
                continue
            }
            do {
                try save(png, name: name, store: store)
                done.append(type.rawValue)
            } catch {
                done.append("\(type.rawValue) failed: \(error.localizedDescription)")
            }
        }
        return done.joined(separator: ", ")
    }

    private static func save(_ image: Data, name: String, store: CNContactStore) throws {
        let keys = [CNContactIdentifierKey, CNContactGivenNameKey, CNContactImageDataKey] as [CNKeyDescriptor]
        var matches = try store.unifiedContacts(matching: CNContact.predicateForContacts(matchingName: name), keysToFetch: keys)
            .filter { $0.givenName == name }
        if matches.isEmpty {
            for container in try store.containers(matching: nil) {
                let inContainer = try store.unifiedContacts(
                    matching: CNContact.predicateForContactsInContainer(withIdentifier: container.identifier),
                    keysToFetch: keys
                )
                matches += inContainer.filter { $0.givenName == name }
            }
        }
        let request = CNSaveRequest()
        if let existing = matches.first?.mutableCopy() as? CNMutableContact {
            existing.imageData = image
            request.update(existing)
        } else {
            let contact = CNMutableContact()
            contact.givenName = name
            contact.imageData = image
            request.add(contact, toContainerWithIdentifier: store.defaultContainerIdentifier())
        }
        try store.execute(request)
    }

    private static func image(_ texts: Texts, type: ContactType, config: Config, mgdl: Int) -> UIImage? {
        let size = CGSize(width: 300, height: 300)
        let background = ContactColorOption(rawValue: config.backgroundColor)?.uiColor ?? .black
        let staticText = ContactColorOption(rawValue: config.textColor)?.uiColor ?? .white
        var textColor = staticText
        if type == .BG, config.dynamicColor {
            switch GlucoseBand.of(Double(mgdl), low: config.lowMgdl, high: config.highMgdl, mmol: config.mmol) {
            case .high: textColor = .systemYellow
            case .low: textColor = .systemRed
            case .inRange: textColor = .systemGreen
            }
        }

        let primary: String
        switch type {
        case .BG: primary = texts.bg
        case .Trend: primary = texts.trend
        case .Delta: primary = texts.delta
        case .IOB: primary = texts.iob
        }
        var extras: [String] = []
        if config.trend == .include, config.trendTarget == type { extras.append(texts.trend) }
        if config.delta == .include, config.deltaTarget == type { extras.append(texts.delta) }
        if config.iob == .include, config.iobTarget == type { extras.append(texts.iob) }

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        // With the reading's time: the BG, the included values and the time each on a line of their own
        if config.showTime, type == .BG {
            var lines = [(text: primary, size: CGFloat(extras.isEmpty ? 128 : 102), bold: true)]
            if !extras.isEmpty { lines.append((extras.joined(separator: " "), 72, false)) }
            lines.append((texts.time, extras.isEmpty ? 70 : 58, false))
            return stacked(lines, size: size, background: background, color: textColor, paragraph: paragraph)
        }
        // the BG a little smaller than ContactImageUpdater draws it (140, 200, 160)
        let maxFontSize: CGFloat = extras.count >= 2 ? 120 : (extras.isEmpty ? 170 : 136)
        let extraFontSize: CGFloat = extras.count >= 2 ? 60 : 90
        let fontSize = max(40, maxFontSize - CGFloat(primary.count * 15))
        let yOffset: CGFloat = 48

        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            background.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let primaryRect = extras.isEmpty
                ? CGRect(x: 0, y: yOffset, width: size.width, height: size.height - 80)
                : CGRect(x: 0, y: yOffset - 20, width: size.width, height: size.height / 2)
            primary.draw(in: primaryRect, withAttributes: [
                .font: UIFont.boldSystemFont(ofSize: fontSize),
                .foregroundColor: textColor,
                .paragraphStyle: paragraph,
            ])
            if !extras.isEmpty {
                let extraRect = CGRect(x: 0, y: size.height / 2 + 6, width: size.width, height: size.height / 2 - 20)
                let line = extras.joined(separator: " ")
                // narrower when the line would not fit, e.g. with the time in 12-hour form
                var font = UIFont.systemFont(ofSize: extraFontSize)
                let width = (line as NSString).size(withAttributes: [.font: font]).width
                if width > size.width - 20 {
                    font = UIFont.systemFont(ofSize: max(24, extraFontSize * (size.width - 20) / width))
                }
                line.draw(in: extraRect, withAttributes: [
                    .font: font,
                    .foregroundColor: textColor,
                    .paragraphStyle: paragraph,
                ])
            }
        }
    }

    /// Lines centered one above the other, each drawn smaller when it would not fit the width.
    private static func stacked(
        _ lines: [(text: String, size: CGFloat, bold: Bool)],
        size: CGSize,
        background: UIColor,
        color: UIColor,
        paragraph: NSParagraphStyle
    ) -> UIImage {
        let maxWidth = size.width - 24
        let fonts: [UIFont] = lines.map { line in
            var font = line.bold ? UIFont.boldSystemFont(ofSize: line.size) : UIFont.systemFont(ofSize: line.size)
            let width = (line.text as NSString).size(withAttributes: [.font: font]).width
            if width > maxWidth {
                let fitted = max(20, line.size * maxWidth / width)
                font = line.bold ? UIFont.boldSystemFont(ofSize: fitted) : UIFont.systemFont(ofSize: fitted)
            }
            return font
        }
        let total = fonts.reduce(0) { $0 + $1.lineHeight }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            background.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            var y = max(0, (size.height - total) / 2)
            for (line, font) in zip(lines, fonts) {
                line.text.draw(in: CGRect(x: 0, y: y, width: size.width, height: font.lineHeight), withAttributes: [
                    .font: font,
                    .foregroundColor: color,
                    .paragraphStyle: paragraph,
                ])
                y += font.lineHeight
            }
        }
    }
}
