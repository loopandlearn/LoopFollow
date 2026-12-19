// LoopFollow
// LoopFollowLiveActivity.swift

import ActivityKit
import SwiftUI
import WidgetKit

/// Builds the shared Dynamic Island content used by the Live Activity widget.
private func makeDynamicIsland(context: ActivityViewContext<GlucoseLiveActivityAttributes>) -> DynamicIsland {
    DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
            Link(destination: URL(string: "\(AppGroupID.urlScheme)://la-tap")!) {
                DynamicIslandLeadingView(snapshot: context.state.snapshot)
                    .overlay(RenewalOverlayView(show: context.state.snapshot.showRenewalOverlay))
            }
            .id(context.state.seq)
        }
        DynamicIslandExpandedRegion(.trailing) {
            Link(destination: URL(string: "\(AppGroupID.urlScheme)://la-tap")!) {
                DynamicIslandTrailingView(snapshot: context.state.snapshot)
                    .overlay(RenewalOverlayView(show: context.state.snapshot.showRenewalOverlay))
            }
            .id(context.state.seq)
        }
        DynamicIslandExpandedRegion(.bottom) {
            Link(destination: URL(string: "\(AppGroupID.urlScheme)://la-tap")!) {
                DynamicIslandBottomView(snapshot: context.state.snapshot)
                    .overlay(RenewalOverlayView(show: context.state.snapshot.showRenewalOverlay, showText: true))
            }
            .id(context.state.seq)
        }
    } compactLeading: {
        DynamicIslandCompactLeadingView(snapshot: context.state.snapshot)
            .id(context.state.seq)
    } compactTrailing: {
        DynamicIslandCompactTrailingView(snapshot: context.state.snapshot)
            .id(context.state.seq)
    } minimal: {
        DynamicIslandMinimalView(snapshot: context.state.snapshot)
            .id(context.state.seq)
    }
    .keylineTint(LAColors.keyline(for: context.state.snapshot).opacity(0.75))
}

// MARK: - Live Activity widget

/// Single widget for the Live Activity. Enables the supplemental `.small` family
/// (CarPlay Dashboard / Watch Smart Stack) and routes the lock screen layout via
/// `LockScreenFamilyAdaptiveView`.
struct LoopFollowLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: GlucoseLiveActivityAttributes.self) { context in
            LockScreenFamilyAdaptiveView(state: context.state,
                                         isStale: context.isStale,
                                         hubStopped: context.isStale && context.state.reason == "hub")
                .id(context.state.seq)
                .background(
                    LALivenessMarker(
                        seq: context.state.seq,
                        producedAt: context.state.producedAt
                    )
                )
                .activitySystemActionForegroundColor(.white)
                .contentMargins(.all, 0)
                .widgetURL(URL(string: "\(AppGroupID.urlScheme)://la-tap")!)
        } dynamicIsland: { context in
            makeDynamicIsland(context: context)
        }
        .supplementalActivityFamilies([.small])
    }
}

// MARK: - Family-adaptive wrapper (Lock Screen / CarPlay / Watch Smart Stack)

/// Reads the activityFamily environment value and routes to the appropriate layout.
/// - `.small` → CarPlay Dashboard & Watch Smart Stack
/// - everything else → full lock screen layout
private struct LockScreenFamilyAdaptiveView: View {
    let state: GlucoseLiveActivityAttributes.ContentState
    let isStale: Bool
    /// The last update came from LF Hub and the activity is past its stale date,
    /// which the hub sets 15 minutes after each update: the hub has stopped sending.
    let hubStopped: Bool

    @Environment(\.activityFamily) private var activityFamily

    var body: some View {
        if activityFamily == .small {
            SmallFamilyView(snapshot: state.snapshot,
                            isStale: isStale || state.snapshot.isStale(),
                            hubStopped: hubStopped)
                .activityBackgroundTint(Color.black.opacity(0.25))
        } else {
            LockScreenLiveActivityView(state: state)
                .overlay(alignment: .bottom) { if hubStopped { NotUpdatingBadge(compact: false).padding(.bottom, 4) } }
                .activityBackgroundTint(LAColors.backgroundTint(for: state.snapshot))
        }
    }
}

// MARK: - Small family view (CarPlay Dashboard + Watch Smart Stack)

/// The status line takes height from the glucose rows, so they only use the
/// smaller sizes while it is showing.
private struct SmallFamilyMetrics {
    let glucose: CGFloat
    let arrow: CGFloat
    let delta: CGFloat
    let slotLabel: CGFloat
    let slotValue: CGFloat
    let slotUnit: CGFloat
    let textSpacing: CGFloat
    let verticalPadding: CGFloat

    static let withStatusLine = SmallFamilyMetrics(
        glucose: 26, arrow: 20, delta: 12,
        slotLabel: 11, slotValue: 18, slotUnit: 10,
        textSpacing: 1, verticalPadding: 6
    )
    static let withoutStatusLine = SmallFamilyMetrics(
        glucose: 28, arrow: 22, delta: 14,
        slotLabel: 12, slotValue: 20, slotUnit: 11,
        textSpacing: 2, verticalPadding: 10
    )
}

private struct SmallFamilyView: View {
    let snapshot: GlucoseSnapshot
    let isStale: Bool
    /// LF Hub has stopped sending. The badge joins the status line when it is
    /// showing, so the red update time stays visible next to it.
    let hubStopped: Bool

    /// Unit label for the right slot — ISF appends "/U", other glucose slots
    /// use the plain glucose unit, non-glucose slots return nil.
    private func rightSlotUnitLabel(for slot: LiveActivitySlotOption) -> String? {
        guard slot.isGlucoseUnit else { return nil }
        if slot == .isf { return snapshot.unit.displayName + "/U" }
        return snapshot.unit.displayName
    }

    /// Stale readings lose their range colour: it no longer describes the
    /// present, and a low's red would hide the red strikethrough.
    private var glucoseColor: Color {
        isStale ? .white.opacity(0.55) : LAColors.keyline(for: snapshot)
    }

    var body: some View {
        let showStatusLine = LAAppGroupSettings.showSmallWidgetStatusLine()
        let metrics: SmallFamilyMetrics = showStatusLine ? .withStatusLine : .withoutStatusLine
        let tightLayoutEnabled = LAAppGroupSettings.smallWidgetTightLayout()

        GeometryReader { geometry in
            let usesTightLayout = SmallWidgetLayout.usesTightLayout(enabled: tightLayoutEnabled, width: geometry.size.width)

            Group {
                if usesTightLayout {
                    tightLayout(metrics: metrics, showStatusLine: showStatusLine, height: geometry.size.height)
                } else {
                    slotLayout(metrics: metrics, showStatusLine: showStatusLine)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            // The stack needs the height whether or not the status line is showing.
            .padding(.vertical, usesTightLayout ? SmallFamilyMetrics.withStatusLine.verticalPadding : metrics.verticalPadding)
        }
        .overlay(alignment: .bottom) {
            if hubStopped, !showStatusLine {
                NotUpdatingBadge(compact: true)
            }
        }
    }

    /// Wide CarPlay with the setting on: the stack takes the full height on the
    /// right, and the bottom row is just the update time, or the warning in its
    /// place while not looping. Once LF Hub stops, it is the update time and the
    /// "Not updating" badge.
    private func tightLayout(metrics: SmallFamilyMetrics, showStatusLine: Bool, height: CGFloat) -> some View {
        HStack(alignment: .center, spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                glucoseColumn(metrics: metrics)

                // Keeps the bottom row's height under the glucose. The row itself
                // is drawn over the full width, so it is centred on the widget
                // rather than on this column; it is short enough to clear the stack.
                if showStatusLine {
                    tightBottomRow.hidden()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            SmallFamilyStack(snapshot: snapshot, fontSize: height >= 90 ? 15 : 12)
                .fixedSize()
        }
        .overlay(alignment: .bottom) {
            if showStatusLine {
                tightBottomRow
            }
        }
    }

    private var tightBottomRow: some View {
        Group {
            if hubStopped {
                SmallFamilyHubStopped(snapshot: snapshot, isStale: isStale)
            } else if snapshot.isNotLooping {
                SmallFamilyNotLooping()
            } else {
                SmallFamilyUpdateTime(snapshot: snapshot, isStale: isStale)
            }
        }
        .font(.system(size: 11, weight: .semibold, design: .rounded))
        .monospacedDigit()
    }

    /// Watch, narrow CarPlay, and wide CarPlay with the tight layout off: the
    /// single configurable right slot.
    private func slotLayout(metrics: SmallFamilyMetrics, showStatusLine: Bool) -> some View {
        // A choice the status line already shows stays stored and comes back
        // when the line is turned off.
        let storedSlot = LAAppGroupSettings.smallWidgetSlot()
        let rightSlot = LiveActivitySlotOption.smallWidgetCases(showStatusLine: showStatusLine).contains(storedSlot) ? storedSlot : .none

        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .center, spacing: 0) {
                glucoseColumn(metrics: metrics)
                    .layoutPriority(1)

                Spacer(minLength: 4)

                if rightSlot != .none {
                    if let unitLabel = rightSlotUnitLabel(for: rightSlot) {
                        // Use ViewThatFits so the unit label appears on surfaces with
                        // enough vertical space (CarPlay) and is omitted where it doesn't
                        // fit (Watch Smart Stack).
                        ViewThatFits(in: .vertical) {
                            VStack(alignment: .trailing, spacing: metrics.textSpacing) {
                                rightSlotValue(rightSlot, metrics: metrics)
                                Text(unitLabel)
                                    .font(.system(size: metrics.slotUnit, weight: .regular, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.55))
                            }
                            VStack(alignment: .trailing, spacing: metrics.textSpacing) {
                                rightSlotValue(rightSlot, metrics: metrics)
                            }
                        }
                    } else {
                        VStack(alignment: .trailing, spacing: metrics.textSpacing) {
                            rightSlotValue(rightSlot, metrics: metrics)
                        }
                    }
                }
            }

            if showStatusLine {
                SmallFamilyStatusLine(snapshot: snapshot, isStale: isStale, hubStopped: hubStopped)
                    .layoutPriority(1)
            }
        }
    }

    private func glucoseColumn(metrics: SmallFamilyMetrics) -> some View {
        VStack(alignment: .leading, spacing: metrics.textSpacing) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(LAFormat.glucose(snapshot))
                    .font(.system(size: metrics.glucose, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(glucoseColor)
                    .strikethrough(isStale, pattern: .solid, color: .red)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Text(LAFormat.trendArrow(snapshot))
                    .font(.system(size: metrics.arrow, weight: .semibold, design: .rounded))
                    .foregroundStyle(glucoseColor)
            }

            Text("\(LAFormat.delta(snapshot)) \(snapshot.unit.displayName)")
                .font(.system(size: metrics.delta, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.85))
        }
    }

    @ViewBuilder
    private func rightSlotValue(_ slot: LiveActivitySlotOption, metrics: SmallFamilyMetrics) -> some View {
        Text(slot.gridLabel)
            .font(.system(size: metrics.slotLabel, weight: .semibold, design: .rounded))
            .foregroundStyle(.white.opacity(0.65))
        Text(slotFormattedValue(option: slot, snapshot: snapshot))
            .font(.system(size: metrics.slotValue, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }
}

/// Projected BG, IOB, COB and the basal rate running now, one per row with an
/// icon instead of a label. Icons and values each line up in their own column.
private struct SmallFamilyStack: View {
    let snapshot: GlucoseSnapshot
    let fontSize: CGFloat

    var body: some View {
        VStack(alignment: .trailing, spacing: 1) {
            row(value: LAFormat.projected(snapshot), label: "Projected glucose") {
                Image(systemName: "target")
            }
            row(value: LAFormat.iob(snapshot), label: "Insulin on board") {
                Image(systemName: "syringe")
            }
            row(value: LAFormat.cob(snapshot), label: "Carbs on board") {
                Image(systemName: "fork.knife")
            }
            row(value: LAFormat.activeBasal(snapshot), label: "Basal rate") {
                BasalStepIcon()
                    .stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    .frame(width: fontSize, height: fontSize * 0.7)
            }
        }
        .font(.system(size: fontSize, weight: .semibold, design: .rounded))
    }

    private func row(value: String, label: String, @ViewBuilder icon: () -> some View) -> some View {
        HStack(spacing: 4) {
            icon()
                .foregroundStyle(.white.opacity(0.65))
                .frame(width: fontSize + 2)
                .accessibilityHidden(true)

            // Wide enough for four digits, so the icons line up across rows.
            Text(value)
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .frame(minWidth: fontSize * 2.6, alignment: .trailing)
                .accessibilityLabel("\(label) \(value)")
        }
    }
}

/// A square step, drawn because SF Symbols has no square wave.
private struct BasalStepIcon: Shape {
    func path(in rect: CGRect) -> Path {
        let step = rect.width / 4
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + step, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + step, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + step * 2, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + step * 2, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + step * 3, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + step * 3, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return path
    }
}

/// The reading's time, red once it is stale.
private struct SmallFamilyUpdateTime: View {
    let snapshot: GlucoseSnapshot
    let isStale: Bool

    var body: some View {
        Text(LAFormat.updated(snapshot))
            .foregroundStyle(isStale ? Color.red : Color.white.opacity(0.7))
            .fixedSize()
            .accessibilityLabel("Updated \(LAFormat.updated(snapshot))")
    }
}

/// "Name · 80% · 140–160 · 1h 20m". When space runs out the name truncates
/// first, then the details shrink, so the percentage, range and time left stay.
private struct SmallFamilyOverride: View {
    let name: String
    let details: [String]

    var body: some View {
        HStack(spacing: 3) {
            Text("\(Image(systemName: "slider.horizontal.3")) \(name)")
                .lineLimit(1)

            if !details.isEmpty {
                Text("· " + details.joined(separator: " · "))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .layoutPriority(1)
            }
        }
        .foregroundStyle(.green)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((["Override \(name)"] + details).joined(separator: ", "))
    }
}

private struct SmallFamilyNotLooping: View {
    var body: some View {
        Text("\(Image(systemName: "exclamationmark.triangle.fill")) Not Looping")
            .foregroundStyle(.red)
            .fixedSize()
    }
}

/// The update time and the "Not updating" badge, shown once LF Hub stops in
/// place of values that are no longer current.
private struct SmallFamilyHubStopped: View {
    let snapshot: GlucoseSnapshot
    let isStale: Bool

    var body: some View {
        HStack(spacing: 5) {
            SmallFamilyUpdateTime(snapshot: snapshot, isStale: isStale)
            NotUpdatingBadge(compact: true, verticalPadding: 0)
                .fixedSize()
        }
    }
}

/// The update time, IOB and COB, or the warning in their place while not
/// looping, then the running override if any. The override shrinks first, so
/// the time and values stay on the narrowest surfaces. Once LF Hub stops, the
/// line is the update time and the "Not updating" badge.
private struct SmallFamilyStatusLine: View {
    let snapshot: GlucoseSnapshot
    let isStale: Bool
    let hubStopped: Bool

    var body: some View {
        HStack(spacing: 5) {
            if hubStopped {
                SmallFamilyHubStopped(snapshot: snapshot, isStale: isStale)
            } else if snapshot.isNotLooping {
                SmallFamilyNotLooping()
            } else {
                SmallFamilyUpdateTime(snapshot: snapshot, isStale: isStale)
                if snapshot.iob != nil {
                    Text("\(Image(systemName: "syringe")) \(LAFormat.iob(snapshot))")
                        .fixedSize()
                        .accessibilityLabel("Insulin on board \(LAFormat.iob(snapshot))")
                }
                if snapshot.cob != nil {
                    Text("\(Image(systemName: "fork.knife")) \(LAFormat.cob(snapshot))")
                        .fixedSize()
                        .accessibilityLabel("Carbs on board \(LAFormat.cob(snapshot))")
                }
            }

            if !hubStopped, let name = LAFormat.activeOverrideName(snapshot) {
                SmallFamilyOverride(name: name, details: snapshot.overrideDetails())
            }
        }
        .font(.system(size: 11, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(.white.opacity(0.85))
        .frame(maxWidth: .infinity, alignment: .center)
    }
}

// MARK: - Lock Screen Contract View

private struct LockScreenLiveActivityView: View {
    let state: GlucoseLiveActivityAttributes.ContentState

    var body: some View {
        let s = state.snapshot
        let slotConfig = LAAppGroupSettings.slots()

        VStack(spacing: 6) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(LAFormat.glucose(s))
                            .font(.system(size: 46, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                            .allowsTightening(true)
                            .layoutPriority(3)

                        Text(LAFormat.trendArrow(s))
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.95))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }

                    Text("Delta: \(LAFormat.delta(s))")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.80))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Rectangle()
                    .fill(Color.white.opacity(0.20))
                    .frame(width: 1)
                    .padding(.vertical, 8)

                VStack(spacing: 8) {
                    HStack(spacing: 12) {
                        SlotView(option: slotConfig[0], snapshot: s)
                        SlotView(option: slotConfig[1], snapshot: s)
                    }
                    HStack(spacing: 12) {
                        SlotView(option: slotConfig[2], snapshot: s)
                        SlotView(option: slotConfig[3], snapshot: s)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }

            ActiveAdjustmentsView(snapshot: s)

            if let sensorState = s.cgmSensorState {
                Text("CGM: \(sensorState)")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, alignment: .center)
            }

            Text(LAAppGroupSettings.showDisplayName()
                ? "\(LAAppGroupSettings.displayName()) — \(LAFormat.updated(s))"
                : "Last Update: \(LAFormat.updated(s))")
                .font(.system(size: 11, weight: .regular, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.65))
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.20), lineWidth: 1)
        )
        .overlay(
            Group {
                if state.snapshot.isNotLooping {
                    ZStack {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color(uiColor: UIColor.systemRed).opacity(0.85))

                        VStack(spacing: 4) {
                            Text("Not Looping")
                                .font(.system(size: 20, weight: .heavy, design: .rounded))
                                .foregroundStyle(.white)
                                .tracking(1.5)

                            if let sensorState = state.snapshot.cgmSensorState {
                                Text("CGM: \(sensorState)")
                                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                                    .minimumScaleFactor(0.8)
                                    .multilineTextAlignment(.center)
                            }
                        }
                        .padding(.horizontal, 12)
                    }
                }
            }
        )
        .overlay(
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.gray.opacity(0.9))

                Text("Tap to update")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .opacity(state.snapshot.showRenewalOverlay ? 1 : 0)
        )
    }
}

/// Shown once an activity LF Hub updates is past its stale date: no update arrived in time.
private struct NotUpdatingBadge: View {
    let compact: Bool
    /// 0 inside the small view's status line, so the line keeps its height.
    var verticalPadding: CGFloat = 2

    var body: some View {
        Text(compact ? "Not updating" : "Not updating — open LoopFollow")
            .font(.system(size: compact ? 10 : 12, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, verticalPadding)
            .background(Capsule().fill(Color(uiColor: UIColor.systemRed).opacity(0.9)))
    }
}

/// Full-size gray overlay shown 30 minutes before the LA renewal deadline.
/// Applied to both the lock screen view and each expanded Dynamic Island region.
private struct RenewalOverlayView: View {
    let show: Bool
    var showText: Bool = false

    var body: some View {
        ZStack {
            Color.gray.opacity(0.9)
            if showText {
                Text("Tap to update")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
        .opacity(show ? 1 : 0)
    }
}

private struct MetricBlock: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.78))
                .lineLimit(1)
                .minimumScaleFactor(0.80)

            Text(value)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .allowsTightening(true)
                .layoutPriority(1)
        }
        .frame(maxWidth: 72, alignment: .leading)
    }
}

private func slotFormattedValue(option: LiveActivitySlotOption, snapshot: GlucoseSnapshot) -> String {
    switch option {
    case .none: ""
    case .delta: LAFormat.delta(snapshot)
    case .projectedBG: LAFormat.projected(snapshot)
    case .minMax: LAFormat.minMax(snapshot)
    case .iob: LAFormat.iob(snapshot)
    case .cob: LAFormat.cob(snapshot)
    case .recBolus: LAFormat.recBolus(snapshot)
    case .autosens: LAFormat.autosens(snapshot)
    case .tdd: LAFormat.tdd(snapshot)
    case .basal: LAFormat.basal(snapshot)
    case .pump: LAFormat.pump(snapshot)
    case .pumpBattery: LAFormat.pumpBattery(snapshot)
    case .battery: LAFormat.battery(snapshot)
    case .target: LAFormat.target(snapshot)
    case .isf: LAFormat.isf(snapshot)
    case .carbRatio: LAFormat.carbRatio(snapshot)
    case .sage: LAFormat.age(insertTime: snapshot.sageInsertTime)
    case .cage: LAFormat.age(insertTime: snapshot.cageInsertTime)
    case .iage: LAFormat.age(insertTime: snapshot.iageInsertTime)
    case .carbsToday: LAFormat.carbsToday(snapshot)
    case .override: LAFormat.override(snapshot)
    case .profile: LAFormat.profileName(snapshot)
    }
}

private struct SlotView: View {
    let option: LiveActivitySlotOption
    let snapshot: GlucoseSnapshot

    var body: some View {
        if option == .none {
            Color.clear
                .frame(maxWidth: 72, minHeight: 36, maxHeight: 36)
        } else {
            MetricBlock(label: option.gridLabel, value: slotFormattedValue(option: option, snapshot: snapshot))
        }
    }
}

/// Conditional row showing the active override and/or temp target with a
/// self-ticking countdown. Shared by the lock screen card and the expanded
/// Dynamic Island bottom region; renders nothing when neither is active.
private struct ActiveAdjustmentsView: View {
    let snapshot: GlucoseSnapshot

    /// Above this remaining time the ticker is skipped (name/value only) —
    /// a multi-hour or multi-day countdown reads poorly in the compact row.
    private static let tickerMaxRemaining: TimeInterval = 2 * 3600

    // Ends already in the past are stale data waiting for the next refresh —
    // drop them rather than render a dead 0:00 timer.
    private var overrideEnd: Date? {
        guard let t = snapshot.overrideEndAt, t > Date().timeIntervalSince1970 else { return nil }
        return Date(timeIntervalSince1970: t)
    }

    private var tempTargetEnd: Date? {
        guard let t = snapshot.tempTargetEndAt, t > Date().timeIntervalSince1970 else { return nil }
        return Date(timeIntervalSince1970: t)
    }

    private var overrideName: String? {
        LAFormat.activeOverrideName(snapshot)
    }

    private var tempTargetText: String? {
        guard tempTargetEnd != nil else { return nil }
        return LAFormat.tempTargetValue(snapshot)
    }

    var body: some View {
        if overrideName != nil || tempTargetText != nil {
            HStack(spacing: 5) {
                Text("⏱")
                    .font(.system(size: 11))
                if let name = overrideName {
                    Text(name)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .layoutPriority(1)
                    if let end = overrideEnd, end.timeIntervalSinceNow <= Self.tickerMaxRemaining {
                        countdown(to: end)
                    }
                }
                if overrideName != nil, tempTargetText != nil {
                    Text("·")
                        .foregroundStyle(.white.opacity(0.5))
                }
                if let tt = tempTargetText, let end = tempTargetEnd {
                    Text("TT \(tt)")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if end.timeIntervalSinceNow <= Self.tickerMaxRemaining {
                        countdown(to: end)
                    }
                }
            }
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.85))
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    @ViewBuilder
    private func countdown(to end: Date) -> some View {
        // Text(timerInterval:) claims flexible width; cap it so the row stays centered.
        Text(timerInterval: Date() ... end, countsDown: true)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: end.timeIntervalSinceNow >= 3600 ? 62 : 46, alignment: .leading)
    }
}

// MARK: - Dynamic Island

private struct DynamicIslandLeadingView: View {
    let snapshot: GlucoseSnapshot

    var body: some View {
        if snapshot.isNotLooping {
            Text("⚠️ Not Looping")
                .font(.system(size: 20, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .tracking(1.0)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(LAFormat.glucose(snapshot))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(LAColors.keyline(for: snapshot))
                    Text(LAFormat.trendArrow(snapshot))
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                        .foregroundStyle(LAColors.keyline(for: snapshot))
                }
                Text("\(LAFormat.delta(snapshot)) \(snapshot.unit.displayName)")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
    }
}

private struct DynamicIslandTrailingView: View {
    let snapshot: GlucoseSnapshot

    var body: some View {
        if snapshot.isNotLooping {
            EmptyView()
        } else {
            let slot = LAAppGroupSettings.smallWidgetSlot()
            if slot != .none {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(slot.gridLabel)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.65))
                    Text(slotFormattedValue(option: slot, snapshot: snapshot))
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .padding(.trailing, 6)
            }
        }
    }
}

private struct DynamicIslandBottomView: View {
    let snapshot: GlucoseSnapshot

    @ViewBuilder
    private var sensorStateText: some View {
        if let sensorState = snapshot.cgmSensorState {
            Text("CGM: \(sensorState)")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }

    var body: some View {
        if snapshot.isNotLooping {
            VStack(spacing: 2) {
                Text("Loop has not reported in 15+ minutes")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                sensorStateText
            }
        } else {
            VStack(spacing: 2) {
                ActiveAdjustmentsView(snapshot: snapshot)
                sensorStateText
                Text("Updated at: \(LAFormat.updated(snapshot))")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
    }
}

private struct DynamicIslandCompactTrailingView: View {
    let snapshot: GlucoseSnapshot

    var body: some View {
        if snapshot.isNotLooping {
            Text("Not Looping")
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        } else {
            Text(LAFormat.delta(snapshot))
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.95))
        }
    }
}

private struct DynamicIslandCompactLeadingView: View {
    let snapshot: GlucoseSnapshot

    var body: some View {
        if snapshot.isNotLooping {
            Text("⚠️")
                .font(.system(size: 14))
        } else {
            Text(LAFormat.glucose(snapshot))
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
        }
    }
}

private struct DynamicIslandMinimalView: View {
    let snapshot: GlucoseSnapshot

    var body: some View {
        if snapshot.isNotLooping {
            Text("⚠️")
                .font(.system(size: 12))
        } else {
            Text(LAFormat.glucose(snapshot))
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
        }
    }
}

// MARK: - Formatting

private enum LAFormat {
    private static let mgdlFormatter: NumberFormatter = {
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        nf.maximumFractionDigits = 0
        nf.locale = .current
        return nf
    }()

    private static let mmolFormatter: NumberFormatter = {
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        nf.minimumFractionDigits = 1
        nf.maximumFractionDigits = 1
        nf.locale = .current
        return nf
    }()

    private static func formatGlucoseValue(_ mgdl: Double, unit: GlucoseSnapshot.Unit) -> String {
        switch unit {
        case .mgdl:
            return mgdlFormatter.string(from: NSNumber(value: round(mgdl))) ?? "\(Int(round(mgdl)))"
        case .mmol:
            let mmol = GlucoseConversion.toMmol(mgdl)
            return mmolFormatter.string(from: NSNumber(value: mmol)) ?? String(format: "%.1f", mmol)
        }
    }

    static func glucose(_ s: GlucoseSnapshot) -> String {
        formatGlucoseValue(s.glucose, unit: s.unit)
    }

    static func delta(_ s: GlucoseSnapshot) -> String {
        switch s.unit {
        case .mgdl:
            let v = Int(round(s.delta))
            if v == 0 { return "0" }
            return v > 0 ? "+\(v)" : "\(v)"
        case .mmol:
            let mmol = GlucoseConversion.toMmol(s.delta)
            let d = (abs(mmol) < 0.05) ? 0.0 : mmol
            if d == 0 { return mmolFormatter.string(from: 0) ?? "0.0" }
            let formatted = mmolFormatter.string(from: NSNumber(value: abs(d))) ?? String(format: "%.1f", abs(d))
            return d > 0 ? "+\(formatted)" : "-\(formatted)"
        }
    }

    static func trendArrow(_ s: GlucoseSnapshot) -> String {
        switch s.trend {
        case .upFast: "↑↑"
        case .up: "↑"
        case .upSlight: "↗"
        case .flat: "→"
        case .downSlight: "↘︎"
        case .down: "↓"
        case .downFast: "↓↓"
        case .unknown: "–"
        }
    }

    static func iob(_ s: GlucoseSnapshot) -> String {
        guard let v = s.iob else { return "—" }
        return String(format: "%.1f", v)
    }

    static func cob(_ s: GlucoseSnapshot) -> String {
        guard let v = s.cob else { return "—" }
        return String(Int(round(v)))
    }

    static func projected(_ s: GlucoseSnapshot) -> String {
        guard let v = s.projected else { return "—" }
        return formatGlucoseValue(v, unit: s.unit)
    }

    private static let ageFormatter: DateComponentsFormatter = {
        let f = DateComponentsFormatter()
        f.unitsStyle = .positional
        f.allowedUnits = [.day, .hour]
        f.zeroFormattingBehavior = [.pad]
        return f
    }()

    static func age(insertTime: TimeInterval) -> String {
        guard insertTime > 0 else { return "—" }
        let secondsAgo = Date().timeIntervalSince1970 - insertTime
        return ageFormatter.string(from: secondsAgo) ?? "—"
    }

    static func recBolus(_ s: GlucoseSnapshot) -> String {
        guard let v = s.recBolus else { return "—" }
        return String(format: "%.2fU", v)
    }

    static func autosens(_ s: GlucoseSnapshot) -> String {
        guard let v = s.autosens else { return "—" }
        return String(format: "%.0f%%", v * 100)
    }

    static func tdd(_ s: GlucoseSnapshot) -> String {
        guard let v = s.tdd else { return "—" }
        return String(format: "%.1fU", v)
    }

    static func basal(_ s: GlucoseSnapshot) -> String {
        s.basalRate.isEmpty ? "—" : s.basalRate
    }

    static func activeBasal(_ s: GlucoseSnapshot) -> String {
        s.activeBasalRate.isEmpty ? "—" : s.activeBasalRate
    }

    static func pump(_ s: GlucoseSnapshot) -> String {
        guard let v = s.pumpReservoirU else { return "50+U" }
        return "\(Int(round(v)))U"
    }

    static func pumpBattery(_ s: GlucoseSnapshot) -> String {
        guard let v = s.pumpBattery else { return "—" }
        return String(format: "%.0f%%", v)
    }

    static func battery(_ s: GlucoseSnapshot) -> String {
        guard let v = s.battery else { return "—" }
        return String(format: "%.0f%%", v)
    }

    static func target(_ s: GlucoseSnapshot) -> String {
        guard let low = s.targetLowMgdl, low > 0 else { return "—" }
        let lowStr = formatGlucoseValue(low, unit: s.unit)
        if let high = s.targetHighMgdl, high > 0, abs(high - low) > 0.5 {
            return "\(lowStr)-\(formatGlucoseValue(high, unit: s.unit))"
        }
        return lowStr
    }

    static func isf(_ s: GlucoseSnapshot) -> String {
        guard let v = s.isfMgdlPerU, v > 0 else { return "—" }
        return formatGlucoseValue(v, unit: s.unit)
    }

    static func carbRatio(_ s: GlucoseSnapshot) -> String {
        guard let v = s.carbRatio, v > 0 else { return "—" }
        return String(format: "%.0fg", v)
    }

    static func carbsToday(_ s: GlucoseSnapshot) -> String {
        guard let v = s.carbsToday else { return "—" }
        return "\(Int(round(v)))g"
    }

    static func minMax(_ s: GlucoseSnapshot) -> String {
        guard let mn = s.minBgMgdl, let mx = s.maxBgMgdl else { return "—" }
        return "\(formatGlucoseValue(mn, unit: s.unit))/\(formatGlucoseValue(mx, unit: s.unit))"
    }

    static func override(_ s: GlucoseSnapshot) -> String {
        s.override ?? "—"
    }

    /// nil end with a non-nil name means indefinite — keep showing the name;
    /// a timed override whose end has passed is hidden entirely.
    static func activeOverrideName(_ s: GlucoseSnapshot) -> String? {
        guard let name = s.override else { return nil }
        if let end = s.overrideEndAt, end <= Date().timeIntervalSince1970 { return nil }
        return name
    }

    static func tempTargetValue(_ s: GlucoseSnapshot) -> String? {
        guard let tt = s.tempTargetMgdl, tt > 0 else { return nil }
        return formatGlucoseValue(tt, unit: s.unit)
    }

    static func profileName(_ s: GlucoseSnapshot) -> String {
        s.profileName ?? "—"
    }

    private static let hhmmFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = .current
        df.timeZone = .current
        df.dateFormat = "HH:mm"
        return df
    }()

    private static let hhmmssFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = .current
        df.timeZone = .current
        df.dateFormat = "HH:mm:ss"
        return df
    }()

    static func hhmmss(_ date: Date) -> String {
        hhmmssFormatter.string(from: date)
    }

    static func updated(_ s: GlucoseSnapshot) -> String {
        hhmmFormatter.string(from: s.updatedAt)
    }
}

// MARK: - Threshold-driven colors

private enum LAColors {
    private static func band(for snapshot: GlucoseSnapshot, low: Double, high: Double) -> GlucoseBand {
        GlucoseBand.of(snapshot.glucose, low: low, high: high, mmol: snapshot.unit == .mmol)
    }

    static func backgroundTint(for snapshot: GlucoseSnapshot) -> Color {
        let mgdl = snapshot.glucose
        let t = LAAppGroupSettings.thresholdsMgdl()
        let low = t.low
        let high = t.high

        switch band(for: snapshot, low: low, high: high) {
        case .low:
            let raw = 0.48 + (0.85 - 0.48) * ((low - mgdl) / max(low - GlucoseThresholds.veryLow, 1))
            let opacity = min(max(raw, 0.48), 0.85)
            return Color(uiColor: UIColor.systemRed).opacity(opacity)
        case .high:
            let raw = 0.44 + (0.85 - 0.44) * ((mgdl - high) / max(324.0 - high, 1))
            let opacity = min(max(raw, 0.44), 0.85)
            return Color(uiColor: UIColor.systemOrange).opacity(opacity)
        case .inRange:
            return Color(uiColor: UIColor.systemGreen).opacity(0.36)
        }
    }

    static func keyline(for snapshot: GlucoseSnapshot) -> Color {
        let t = LAAppGroupSettings.thresholdsMgdl()

        switch band(for: snapshot, low: t.low, high: t.high) {
        case .low:
            return Color(uiColor: UIColor.systemRed)
        case .high:
            return Color(uiColor: UIColor.systemOrange)
        case .inRange:
            return Color(uiColor: UIColor.systemGreen)
        }
    }
}
