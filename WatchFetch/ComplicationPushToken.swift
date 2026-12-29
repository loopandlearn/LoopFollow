// LoopFollow
// ComplicationPushToken.swift

import Foundation

/// The BG complication's WidgetKit push token (watchOS 26 and later), kept in the App
/// Group: the complication stores it, the watch app sends it to the phone, and the phone
/// hands it to LF Hub, which pushes the complication with each new reading.
enum ComplicationPushToken {
    private static let key = "complicationPushToken"

    private static var defaults: UserDefaults? {
        UserDefaults(suiteName: AppGroupID.current())
    }

    static func save(_ token: String) {
        defaults?.set(token, forKey: key)
    }

    static func load() -> String? {
        guard let token = defaults?.string(forKey: key), !token.isEmpty else { return nil }
        return token
    }
}
