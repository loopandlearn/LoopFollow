// LoopFollow
// CGMSensorStateText.swift

import SwiftUI

/// The CGM state in words. A warmup counts down to its end, e.g.
/// "CGM: Warmup, 24:10 left"; every other state, and a warmup that ran past
/// its time, shows when it was reported.
struct CGMSensorStateText: View {
    let state: CGMSensorState

    @ObservedObject private var warmupMinutes = Storage.shared.sensorWarmupMinutes
    @ObservedObject private var sageInsertTime = Storage.shared.sageInsertTime
    @ObservedObject private var cgmDeviceName = Storage.shared.cgmDeviceName

    var body: some View {
        if let end = state.warmupEnd {
            // The schedule only redraws the view just after the warmup ends, to
            // drop the countdown; its date is that moment, not the time now.
            TimelineView(.explicit([end.addingTimeInterval(1)])) { _ in
                let now = Date()
                if end > now {
                    Text("CGM: \(state.displayName), ")
                        + Text(timerInterval: now ... end, countsDown: true)
                        + Text(" left")
                } else {
                    Text("CGM: \(state.summary)")
                }
            }
        } else {
            Text("CGM: \(state.summary)")
        }
    }
}
