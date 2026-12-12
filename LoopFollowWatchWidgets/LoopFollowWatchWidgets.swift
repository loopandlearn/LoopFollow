// LoopFollow
// LoopFollowWatchWidgets.swift

import SwiftUI
import WidgetKit

@main
struct LoopFollowWatchWidgets: WidgetBundle {
    var body: some Widget {
        // The same BG complication (same kind); on watchOS 26 and later LF Hub's pushes reload it too.
        // Two `if`s, since the bundle's builder takes no `else`.
        if #available(watchOS 26.0, *) {
            PushedGlucoseComplication()
        }
        if #unavailable(watchOS 26.0) {
            GlucoseComplication()
        }
    }
}

struct GlucoseComplication: Widget {
    static let kind = "GlucoseComplication"

    static func configuration() -> some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: GlucoseTimelineProvider()) { entry in
            GlucoseComplicationView(entry: entry)
                .containerBackground(.black, for: .widget)
        }
        .configurationDisplayName("BG")
        .description("Latest BG from LoopFollow on your iPhone.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }

    var body: some WidgetConfiguration {
        Self.configuration()
    }
}

/// LF Hub sends a widget push with each new reading; the reload it brings fetches the reading
/// (`GlucoseTimelineProvider`). Pushes are budgeted by watchOS like reloads.
@available(watchOS 26.0, *)
struct PushedGlucoseComplication: Widget {
    var body: some WidgetConfiguration {
        GlucoseComplication.configuration()
            .pushHandler(ComplicationPushHandler.self)
    }
}

struct GlucoseEntry: TimelineEntry {
    let date: Date
    let state: WatchState?
}

/// Reads the state the watch app stored, and fetches from Nightscout or Dexcom
/// itself when the shown reading is stale, so each reload watchOS allows can
/// bring a new reading even when the watch app does not run. One entry per
/// minute keeps the "minutes ago" text and the stale marking current until the
/// next reload.
struct GlucoseTimelineProvider: TimelineProvider {
    /// Longest wait for each request of the complication's own fetch; reloads get little time.
    private static let fetchTimeout: TimeInterval = 8
    /// Minimum time between two fetches by the complication, however often it is reloaded.
    private static let fetchInterval: TimeInterval = 2 * 60
    private static let lastFetchKey = "complicationFetchAt"
    /// The phone's last state counts as recent this long, as in the watch app.
    private static let phoneStaleAfter: TimeInterval = 10 * 60

    func placeholder(in _: Context) -> GlucoseEntry {
        GlucoseEntry(date: Date(), state: nil)
    }

    func getSnapshot(in _: Context, completion: @escaping (GlucoseEntry) -> Void) {
        completion(GlucoseEntry(date: Date(), state: WatchStateStore.load()))
    }

    func getTimeline(in _: Context, completion: @escaping (Timeline<GlucoseEntry>) -> Void) {
        Task {
            let now = Date()
            let state = await Self.currentState(now: now)
            let entries = (0 ..< 30).map { minute in
                GlucoseEntry(date: now.addingTimeInterval(Double(minute) * 60), state: state)
            }
            completion(Timeline(entries: entries, policy: .after(Self.nextReload(for: state, now: now))))
        }
    }

    /// Asks for the next reload when a new reading is due, 6 minutes after the shown one,
    /// but no sooner than 5 minutes from now and no later than 15. watchOS decides when it comes.
    static func nextReload(for state: WatchState?, now: Date) -> Date {
        let due = (state?.snapshot?.updatedAt ?? now).addingTimeInterval(StandaloneFetcher.readingStaleAfter)
        return min(max(due, now.addingTimeInterval(5 * 60)), now.addingTimeInterval(15 * 60))
    }

    /// The stored state, or a newer reading fetched by the complication itself. A newer one
    /// is stored for the watch app too; while the phone's last state is recent, its alarm stays.
    private static func currentState(now: Date) async -> WatchState? {
        let stored = WatchStateStore.load()
        guard StandaloneFetcher.isReadingStale(stored, now: now),
              mayFetch(now: now),
              let credentials = WatchKeychain.load(), credentials.hasDataSource,
              var fetched = try? await StandaloneFetcher.fetch(credentials: credentials, base: stored, now: now, timeout: fetchTimeout),
              let newest = fetched.snapshot?.updatedAt,
              newest > (stored?.snapshot?.updatedAt ?? .distantPast)
        else { return stored }
        if let stored, now.timeIntervalSince(stored.phoneBuiltAt) < phoneStaleAfter {
            fetched.alarm = stored.alarm
        }
        if let data = fetched.encoded() {
            WatchStateStore.save(data)
        }
        return fetched
    }

    /// Spaces the complication's fetches, and records this one.
    private static func mayFetch(now: Date) -> Bool {
        let defaults = UserDefaults(suiteName: AppGroupID.current())
        if let last = defaults?.object(forKey: lastFetchKey) as? Date, now.timeIntervalSince(last) < fetchInterval {
            return false
        }
        defaults?.set(now, forKey: lastFetchKey)
        return true
    }
}
