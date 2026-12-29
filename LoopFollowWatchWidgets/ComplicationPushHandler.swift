// LoopFollow
// ComplicationPushHandler.swift

import Foundation
import WidgetKit

/// Keeps the complication's push token for the watch app to send on (`ComplicationPushToken`).
@available(watchOS 26.0, *)
struct ComplicationPushHandler: WidgetPushHandler {
    func pushTokenDidChange(_ pushInfo: WidgetPushInfo, widgets _: [WidgetInfo]) {
        ComplicationPushToken.save(pushInfo.token.map { String(format: "%02x", $0) }.joined())
    }
}
