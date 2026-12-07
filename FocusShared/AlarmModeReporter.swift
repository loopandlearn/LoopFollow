// LoopFollow
// AlarmModeReporter.swift

import Foundation

/// Reports the Focus filter's alarm mode to LF Hub with the mode token the app keeps
/// in the App Group. The token is good only for setting this device's mode.
enum AlarmModeReporter {
    static let modeTokenKey = "lfhubModeToken"
    /// The hub's problem detail for a mode token it does not know.
    static let unknownTokenDetail = "unknown mode token"

    static var modeToken: String? {
        AlarmModeStore.defaults?.string(forKey: modeTokenKey).flatMap { $0.isEmpty ? nil : $0 }
    }

    enum Outcome: Equatable, CustomStringConvertible {
        /// The hub took the mode.
        case applied
        /// The hub holds a newer report and kept it.
        case notApplied
        /// The hub does not know the token; it is dropped, and the app fetches a new one.
        case tokenUnknown
        case noToken
        case failed(String, retryable: Bool)

        var needsResend: Bool {
            switch self {
            case .noToken, .tokenUnknown: return true
            case let .failed(_, retryable): return retryable
            case .applied, .notApplied: return false
            }
        }

        var description: String {
            switch self {
            case .applied: return "reported"
            case .notApplied: return "not taken: LF Hub holds a newer mode report"
            case .tokenUnknown: return "not reported: LF Hub does not know the mode token"
            case .noToken: return "not reported: no mode token"
            case let .failed(reason, _): return "report failed: \(reason)"
            }
        }
    }

    /// Reads the hub's answer to a mode report.
    static func outcome(status: Int, data: Data) -> Outcome {
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        switch status {
        case 200 ..< 300:
            return (object?["applied"] as? Bool) == false ? .notApplied : .applied
        case 404 where object?["detail"] as? String == unknownTokenDetail:
            return .tokenUnknown
        case 408, 429, 500...:
            return .failed("HTTP \(status)", retryable: true)
        default:
            return .failed("HTTP \(status)", retryable: false)
        }
    }

    /// Sends the mode (nil is Default) once.
    static func report(modeID: String?, reportedAt: Date = Date()) async -> Outcome {
        guard let hubURL = AlarmModeStore.hubURL, let base = URL(string: hubURL) else {
            return .failed("no hub", retryable: false)
        }
        guard let token = modeToken else { return .noToken }
        let url = base.appendingPathComponent("v1/mode").appendingPathComponent(token)
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.httpMethod = "PUT"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let body: [String: Any] = ["modeId": modeID.map { $0 as Any } ?? NSNull(), "reportedAt": formatter.string(from: reportedAt)]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let result = outcome(status: (response as? HTTPURLResponse)?.statusCode ?? 0, data: data)
            if result == .tokenUnknown {
                AlarmModeStore.defaults?.removeObject(forKey: modeTokenKey)
            }
            return result
        } catch {
            return .failed(error.localizedDescription, retryable: true)
        }
    }

    /// Sends the mode up to `attempts` times, waiting 1 s and then 2 s between tries,
    /// while the failure is one a later try can overcome.
    static func reportWithRetries(modeID: String?, reportedAt: Date, attempts: Int = 3) async -> Outcome {
        var result = Outcome.noToken
        for attempt in 1 ... max(attempts, 1) {
            result = await report(modeID: modeID, reportedAt: reportedAt)
            guard case .failed(_, retryable: true) = result, attempt < attempts else { return result }
            try? await Task.sleep(nanoseconds: UInt64(attempt) * 1_000_000_000)
        }
        return result
    }
}
