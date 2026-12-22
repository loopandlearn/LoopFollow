// LoopFollow
// LoopFollowWatchWidgets.swift

import SwiftUI
import WidgetKit

@main
struct LoopFollowWatchWidgets: WidgetBundle {
    var body: some Widget {
        GlucoseComplication()
    }
}

struct GlucoseComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GlucoseComplication", provider: GlucoseTimelineProvider()) { entry in
            GlucoseComplicationView(entry: entry)
                .containerBackground(.black, for: .widget)
        }
        .configurationDisplayName("BG")
        .description("Latest BG from LoopFollow on your iPhone.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}

struct GlucoseEntry: TimelineEntry {
    let date: Date
    let state: WatchState?
    /// Sample values drawn for the redacted placeholder and the face gallery.
    var isPlaceholder = false
}

/// Reads the state the watch app stored, and fetches from Nightscout or Dexcom
/// itself when the shown reading is stale, so each reload watchOS allows can
/// bring a new reading even when the watch app does not run. One entry per
/// minute keeps the "minutes ago" text and the stale marking current until the
/// next reload.
struct GlucoseTimelineProvider: TimelineProvider {
    /// Longest wait for each request of the complication's own fetch, and for the whole fetch:
    /// reloads get little time, and the timeline's completion must always be called.
    private static let fetchTimeout: TimeInterval = 8
    private static let fetchDeadline: TimeInterval = 12
    /// Minimum time between two fetches by the complication, however often it is reloaded.
    private static let fetchInterval: TimeInterval = 2 * 60
    private static let lastFetchKey = "complicationFetchAt"
    /// How soon to read again when the stored state could not be read (from #821).
    private static let retryAfter: TimeInterval = 10 * 60

    func placeholder(in _: Context) -> GlucoseEntry {
        GlucoseEntry(date: Date(), state: nil, isPlaceholder: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (GlucoseEntry) -> Void) {
        let state = WatchStateStore.load()
        completion(GlucoseEntry(date: Date(), state: state, isPlaceholder: state == nil && context.isPreview))
    }

    func getTimeline(in _: Context, completion: @escaping (Timeline<GlucoseEntry>) -> Void) {
        Task {
            let now = Date()
            guard let state = await Self.currentState(now: now) else {
                // Nothing readable yet (e.g. right after a restart): try again soon instead of
                // showing "--" until the next reload watchOS happens to grant.
                completion(Timeline(entries: [GlucoseEntry(date: now, state: nil)], policy: .after(now.addingTimeInterval(Self.retryAfter))))
                return
            }
            let entries = (0 ..< 30).map { minute in
                GlucoseEntry(date: now.addingTimeInterval(Double(minute) * 60), state: state)
            }
            completion(Timeline(entries: entries, policy: .after(Self.nextReload(for: state, now: now))))
        }
    }

    /// Asks for the next reload when a new reading is due, 6 minutes after the shown one, but no
    /// sooner than 5 minutes from now. While no reading comes (a sensor gap, an upload stopped),
    /// it backs off to 15 minutes, so a long gap doesn't use up the reload budget.
    /// watchOS decides when the reload comes.
    static func nextReload(for state: WatchState?, now: Date) -> Date {
        let shown = state?.snapshot?.updatedAt ?? now
        if now.timeIntervalSince(shown) >= 15 * 60 {
            return now.addingTimeInterval(15 * 60)
        }
        let due = shown.addingTimeInterval(StandaloneFetcher.readingStaleAfter)
        return min(max(due, now.addingTimeInterval(5 * 60)), now.addingTimeInterval(15 * 60))
    }

    /// The stored state, or that state with a newer reading fetched by the complication itself.
    /// The stored state is read again after the fetch, since the watch app may have stored a newer
    /// one from the phone meanwhile; `WatchStateMerge` decides what the result keeps.
    private static func currentState(now: Date) async -> WatchState? {
        let stored = WatchStateStore.load()
        guard StandaloneFetcher.isReadingStale(stored, now: now) else { return stored }
        guard mayFetch(now: now) else {
            // Another LoopFollow complication on the face may be fetching right now (one fetch
            // serves all): wait for its result instead of showing the old reading until the next reload.
            return await awaitOtherFetch(stored: stored)
        }
        guard let credentials = WatchKeychain.load(), credentials.hasDataSource,
              let fetched = try? await StandaloneFetcher.fetch(
                  credentials: credentials, base: stored, now: now, timeout: fetchTimeout, deadline: fetchDeadline
              )
        else { return stored }
        let current = WatchStateStore.load() ?? stored
        guard let merged = WatchStateMerge.adoptFetched(fetched, into: current, now: Date()) else { return current }
        if let data = merged.encoded() {
            WatchStateStore.save(data)
        }
        return merged
    }

    /// The stored state once a fetch started moments ago by another complication has stored a
    /// newer reading, or the stored state as it is when that fetch's deadline has passed.
    private static func awaitOtherFetch(stored: WatchState?) async -> WatchState? {
        let defaults = UserDefaults(suiteName: AppGroupID.current())
        guard let started = defaults?.object(forKey: lastFetchKey) as? Date else { return stored }
        let until = started.addingTimeInterval(fetchDeadline + 1)
        while Date() < until {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if let current = WatchStateStore.load(), WatchStateMerge.hasNewerReading(current, than: stored) {
                return current
            }
        }
        return WatchStateStore.load() ?? stored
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
