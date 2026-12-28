// LoopFollow
// StandaloneFetcher.swift

import Foundation

/// Builds the watch state straight from Nightscout or Dexcom while the phone is
/// out of reach. What only the phone knows (info rows, presets, guardrails,
/// thresholds) is kept from the last state the phone sent.
enum StandaloneFetcher {
    enum FetchError: LocalizedError {
        case noDataSource
        case badResponse
        case timedOut

        var errorDescription: String? {
            switch self {
            case .noDataSource: "No Nightscout or Dexcom account on the watch yet."
            case .badResponse: "Unexpected response from the data source."
            case .timedOut: "The data source did not answer in time."
            }
        }
    }

    private static let history: TimeInterval = 24 * 3600

    /// A shown reading older than this is worth a fetch: Nightscout or Dexcom may have a newer one.
    static let readingStaleAfter: TimeInterval = 6 * 60

    static func isReadingStale(_ state: WatchState?, now: Date = Date()) -> Bool {
        guard let updatedAt = state?.snapshot?.updatedAt else { return true }
        return now.timeIntervalSince(updatedAt) >= readingStaleAfter
    }

    /// `timeout` applies to each Nightscout request, `deadline` to the whole fetch, Nightscout
    /// (whose devicestatus fallback is a second round) or Dexcom (three requests in a row), so the
    /// caller always gets an answer in time.
    static func fetch(
        credentials: WatchCredentials,
        base: WatchState?,
        now: Date = Date(),
        timeout: TimeInterval = 20,
        deadline: TimeInterval = 30
    ) async throws -> WatchState {
        if !credentials.nightscoutURL.isEmpty {
            return try await withDeadline(deadline) {
                try await fetchNightscout(credentials: credentials, base: base, now: now, timeout: timeout)
            }
        }
        if !credentials.dexcomUsername.isEmpty, !credentials.dexcomPassword.isEmpty {
            return try await withDeadline(deadline) {
                try await fetchDexcom(credentials: credentials, base: base, now: now)
            }
        }
        throw FetchError.noDataSource
    }

    /// The operation's result, or `FetchError.timedOut` once `seconds` have passed. Doesn't wait for
    /// an operation that ignores cancellation (the Dexcom client): its late answer is dropped.
    private static func withDeadline<T>(_ seconds: TimeInterval, _ operation: @escaping () async throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            let once = ResumeOnce(continuation)
            let work = Task {
                do {
                    let value = try await operation()
                    once.resume(.success(value))
                } catch {
                    once.resume(.failure(error))
                }
            }
            Task {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                once.resume(.failure(FetchError.timedOut))
                work.cancel()
            }
        }
    }

    private final class ResumeOnce<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<T, Error>?

        init(_ continuation: CheckedContinuation<T, Error>) {
            self.continuation = continuation
        }

        func resume(_ result: Result<T, Error>) {
            lock.lock()
            let pending = continuation
            continuation = nil
            lock.unlock()
            pending?.resume(with: result)
        }
    }

    // MARK: - Nightscout

    private static func fetchNightscout(credentials: WatchCredentials, base: WatchState?, now: Date, timeout: TimeInterval) async throws -> WatchState {
        let since = now.addingTimeInterval(-history)
        async let entries = get(credentials, timeout, "/api/v1/entries.json", [
            "find[date][$gte]": String(Int64(since.timeIntervalSince1970 * 1000)),
            "find[type][$ne]": "cal",
            "count": "400",
        ])
        async let deviceStatus = get(credentials, timeout, "/api/v1/devicestatus.json", DeviceStatusSummary.loopRecordQuery(now: now))
        async let treatments = get(credentials, timeout, "/api/v1/treatments.json", [
            "find[created_at][$gte]": DeviceStatusSummary.iso.string(from: since),
            "count": "500",
        ])

        // Nightscout dates are milliseconds; the rest of the app works in whole seconds, rounded as on
        // the phone, so the same reading from both compares equal.
        let glucose = try JSONDecoder().decode([ShareGlucoseData].self, from: await entries)
            .filter { $0.sgv > 0 }
            .map { ShareGlucoseData(sgv: $0.sgv, date: ($0.date / 1000).rounded(), direction: $0.direction) }
            .sorted { $0.date < $1.date }

        // A failed request is not an empty answer: nil here, and what depends on it comes from the
        // last state instead (or, for the recommended bolus, is left out).
        var records = try? JSONSerialization.jsonObject(with: await deviceStatus) as? [[String: Any]]
        if records?.isEmpty == true, let latest = try? await get(credentials, timeout, "/api/v1/devicestatus.json", DeviceStatusSummary.latestRecordQuery) {
            records = try? JSONSerialization.jsonObject(with: latest) as? [[String: Any]]
        }
        let status: StatusResult = if let records {
            .fetched(records.first.map { DeviceStatusSummary.parse($0, showsCone: base?.cone.isEmpty == false) })
        } else {
            .failed
        }
        let treatmentList = try? JSONSerialization.jsonObject(with: await treatments) as? [[String: Any]]

        return build(glucose: glucose, status: status, treatments: treatmentList, base: base, now: now)
    }

    /// The device status request's outcome: a record (nil when Nightscout has none, a CGM-only
    /// setup), or a failed request.
    private enum StatusResult {
        case fetched(DeviceStatusSummary?)
        case failed
    }

    private static func get(_ credentials: WatchCredentials, _ timeout: TimeInterval, _ path: String, _ parameters: [String: String]) async throws -> Data {
        var components = URLComponents(string: credentials.nightscoutURL)
        components?.path = path
        var items = parameters.map { URLQueryItem(name: $0.key, value: $0.value) }
        if !credentials.nightscoutToken.isEmpty {
            items.append(URLQueryItem(name: "token", value: credentials.nightscoutToken))
        }
        components?.queryItems = items
        guard let url = components?.url else { throw FetchError.badResponse }
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw FetchError.badResponse }
        return data
    }

    // MARK: - Dexcom

    private static func fetchDexcom(credentials: WatchCredentials, base: WatchState?, now: Date) async throws -> WatchState {
        let server = credentials.dexcomServer == "US" ? KnownShareServers.US.rawValue : KnownShareServers.NON_US.rawValue
        let client = ShareClient(username: credentials.dexcomUsername, password: credentials.dexcomPassword, shareServer: server)
        let glucose: [ShareGlucoseData] = try await withCheckedThrowingContinuation { continuation in
            client.fetchData(288) { error, data in
                if let data {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(throwing: error ?? FetchError.badResponse)
                }
            }
        }
        return build(glucose: glucose.sorted { $0.date < $1.date }, status: .fetched(nil), treatments: [], base: base, now: now)
    }

    // MARK: - Building

    private static func build(glucose: [ShareGlucoseData], status statusResult: StatusResult, treatments: [[String: Any]]?, base: WatchState?, now: Date) -> WatchState {
        let cutoff = now.timeIntervalSince1970 - history
        let readings = glucose.filter { $0.date >= cutoff }.map { WatchReading(t: $0.date, v: Double($0.sgv)) }
        let latest = glucose.last
        let previous = glucose.dropLast().last
        let last = base?.snapshot

        var status: DeviceStatusSummary?
        var statusFailed = false
        switch statusResult {
        case let .fetched(summary): status = summary
        case .failed: statusFailed = true
        }

        // As on the phone (RecommendedBolus), a recommendation from a loop cycle
        // that ran before the latest manual bolus leaves that bolus out, and
        // offering it could double it. Insulin sent from the watch is left out
        // on the bolus screen. Without the treatments (a failed or timed-out
        // request) that check can't be made, so there is no recommendation.
        var recommendedBolus = status?.recommendedBolus
        if let loopAt = status?.loopAt, let lastBolus = lastManualBolus(treatments ?? []), lastBolus >= loopAt {
            recommendedBolus = nil
        }
        if treatments == nil || statusFailed {
            recommendedBolus = nil
        }

        let active = treatments.map { activeAdjustments($0, now: now) }
            ?? (override: last?.override, tempTargetMgdl: last?.tempTargetMgdl)
        var snapshot: GlucoseSnapshot?
        if let latest {
            let loopAge = status?.loopAt.map { now.timeIntervalSince($0) }
            snapshot = GlucoseSnapshot(
                glucose: Double(latest.sgv),
                delta: previous.map { Double(latest.sgv - $0.sgv) } ?? 0,
                trend: GlucoseSnapshot.Trend(code: latest.direction),
                updatedAt: Date(timeIntervalSince1970: latest.date),
                // A failed device status request keeps the last values instead of clearing them.
                iob: statusFailed ? last?.iob : status?.iob,
                cob: statusFailed ? last?.cob : status?.cob,
                projected: nil,
                override: active.override,
                tempTargetMgdl: active.tempTargetMgdl,
                recBolus: recommendedBolus,
                unit: base?.snapshot?.unit ?? .mgdl,
                isNotLooping: statusFailed ? (last?.isNotLooping ?? false) : (loopAge.map { $0 >= 15 * 60 } ?? false)
            )
        }

        var remote = base?.remote
        if remote != nil {
            remote?.recommendedBolus = recommendedBolus
            remote?.recommendedBolusAt = status?.loopAt
        }

        return WatchState(
            builtAt: now,
            source: .watch,
            phoneBuiltAt: base?.phoneBuiltAt ?? .distantPast,
            snapshot: snapshot,
            readings: readings,
            predictions: statusFailed ? (base?.predictions ?? []) : (status?.predictions ?? []),
            cone: statusFailed ? (base?.cone ?? []) : (status?.cone ?? []),
            boluses: treatments.map { $0.compactMap { reading($0, key: "insulin", cutoff: cutoff) }.sorted { $0.t < $1.t } } ?? (base?.boluses ?? []),
            carbs: treatments.map { $0.compactMap { reading($0, key: "carbs", cutoff: cutoff) }.sorted { $0.t < $1.t } } ?? (base?.carbs ?? []),
            lowMgdl: base?.lowMgdl ?? 70,
            highMgdl: base?.highMgdl ?? 180,
            colorBGText: base?.colorBGText ?? true,
            infoRows: base?.infoRows ?? [],
            stats: base?.stats,
            device: base?.device ?? "",
            alarm: nil,
            // The phone's snooze, as last heard, so the snooze page keeps it while the phone is away.
            snoozeAllUntil: base?.snoozeAllUntil,
            remote: remote
        )
    }

    private static func reading(_ treatment: [String: Any], key: String, cutoff: TimeInterval) -> WatchReading? {
        guard let value = treatment[key] as? Double, value > 0,
              let at = DeviceStatusSummary.date(treatment["timestamp"] ?? treatment["created_at"]),
              at.timeIntervalSince1970 >= cutoff
        else { return nil }
        return WatchReading(t: at.timeIntervalSince1970, v: value)
    }

    /// The latest manual bolus, classified as the phone does (Treatments.swift):
    /// automatic boluses and SMBs are left out, since the cycle that recommends
    /// a bolus can also give one.
    private static func lastManualBolus(_ treatments: [[String: Any]]) -> Date? {
        treatments.compactMap { entry -> Date? in
            guard let insulin = entry["insulin"] as? Double, insulin > 0 else { return nil }
            switch entry["eventType"] as? String {
            case "Correction Bolus", "Bolus", "External Insulin":
                if entry["automatic"] as? Bool == true { return nil }
            case "Meal Bolus":
                break
            default:
                return nil
            }
            return DeviceStatusSummary.date(entry["timestamp"] ?? entry["created_at"])
        }.max()
    }

    /// The override and temp target that are running now, from the latest of each in the treatments.
    private static func activeAdjustments(_ treatments: [[String: Any]], now: Date) -> (override: String?, tempTargetMgdl: Double?) {
        func latest(_ eventType: String) -> (start: Date, entry: [String: Any])? {
            treatments
                .filter { $0["eventType"] as? String == eventType }
                .compactMap { entry in DeviceStatusSummary.date(entry["timestamp"] ?? entry["created_at"]).map { ($0, entry) } }
                .max { $0.0 < $1.0 }
        }

        var override: String?
        if let (start, entry) = latest("Temporary Override") {
            let minutes = entry["duration"] as? Double ?? 0
            let indefinite = minutes == 0 || (entry["durationType"] as? String) == "indefinite"
            if start <= now, indefinite || now < start.addingTimeInterval(minutes * 60) {
                // Same order as the phone: Trio keeps the name in "notes", Loop in "reason".
                override = entry["notes"] as? String ?? entry["reason"] as? String ?? "Override"
            }
        }

        var tempTarget: Double?
        if let (start, entry) = latest("Temporary Target") {
            let minutes = entry["duration"] as? Double ?? 0
            if minutes > 0, start <= now, now < start.addingTimeInterval(minutes * 60) {
                tempTarget = entry["targetTop"] as? Double ?? entry["targetBottom"] as? Double
            }
        }
        return (override, tempTarget)
    }
}
