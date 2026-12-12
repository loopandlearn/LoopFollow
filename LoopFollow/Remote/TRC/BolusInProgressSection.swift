// LoopFollow
// BolusInProgressSection.swift

import SwiftUI

/// Shows the bolus the pump is probably still delivering, with a countdown to
/// its estimated end, and disappears once that end has passed.
struct BolusInProgressSection: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            if let estimate = BolusInProgress.current(now: context.date) {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("A \(InsulinFormatter.shared.string(estimate.units)) U bolus started at \(estimate.start.formatted(date: .omitted, time: .shortened)) is probably still being delivered.")
                            .font(.callout)
                            .foregroundColor(.orange)
                        HStack(spacing: 4) {
                            Text("Estimated time left:")
                            RemainingTimeText(endAt: estimate.estimatedEnd.timeIntervalSince1970)
                        }
                        .font(.callout)
                        .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }
}

extension BolusInProgress {
    static func alertMessage(_ estimate: Estimate, now: Date = Date()) -> String {
        "The pump is probably still delivering the \(InsulinFormatter.shared.string(estimate.units)) U bolus that started at \(estimate.start.formatted(date: .omitted, time: .shortened)) (about \(formatRemaining(estimate.remaining(now: now))) left) and will refuse a new bolus until it is done. Send anyway?"
    }
}
