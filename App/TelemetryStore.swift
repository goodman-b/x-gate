import Foundation
import Combine
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
#if canImport(UIKit)
import UIKit
#endif

struct TelemetryEvent: Codable, Identifiable, Sendable {
    var id: String = UUID().uuidString
    var ts: String
    var device: String
    var app_version: String
    var surface: String
    var tweet_id: String
    var handle: String
    var is_blue: Int
    var is_reply: Int
    var is_repost: Int
    var has_media: Int
    var snippet: String
    var decision: String
    var engine: String
    var score: Double
    var reason: String
    var latency_ms: Double
    var user_action: String = ""

    // ClickHouse rows deliberately contain only these seventeen columns.
    enum CodingKeys: String, CodingKey {
        case ts, device, app_version, surface, tweet_id, handle
        case is_blue, is_reply, is_repost, has_media, snippet
        case decision, engine, score, reason, latency_ms, user_action
    }
}

struct TelemetrySummary: Codable, Sendable {
    var totalEvents: Int
    var unsyncedCount: Int
    var byDecision: [String: Int]
    var byEngine: [String: Int]
    var bySurface: [String: Int]
    var falsePositives: Int
    var falseNegatives: Int
    var avgLatencyMs: Double
    var p50LatencyMs: Double
    var appleAIAvgLatencyMs: Double
    var searchSlopRate: Double
}

@MainActor
final class TelemetryStore: ObservableObject {
    @Published var totalStoredCount: Int = 0
    @Published var unsyncedCount: Int = 0
    @Published var lastSyncStatus: String = "Local only"
    @Published var lastSyncAt: Date? = nil
    @Published var isSyncing: Bool = false
    @Published var summary: TelemetrySummary = TelemetrySummary(
        totalEvents: 0, unsyncedCount: 0,
        byDecision: [:], byEngine: [:], bySurface: [:],
        falsePositives: 0, falseNegatives: 0,
        avgLatencyMs: 0, p50LatencyMs: 0,
        appleAIAvgLatencyMs: 0, searchSlopRate: 0
    )

    private static let maximumEventCount = 5_000
    private static let trimThreshold = 5_500
    private static let syncedLineCountKey = "xgate.telemetry.syncedLineCount"
    private static let lastSyncedTsKey = "xgate.telemetry.lastSyncedTs"

    private let defaults = UserDefaults.standard
    private let fileManager = FileManager.default
    private var events: [TelemetryEvent] = []
    private var syncedLineCount: Int = 0
    private var lastSyncedTs: Date?
    private var generation: Int = 0
    private var syncScheduled: Bool = false

    private var directoryURL: URL? {
        fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?.appendingPathComponent("XGateTelemetry", isDirectory: true)
    }

    private var fileURL: URL? {
        directoryURL?.appendingPathComponent("events.jsonl")
    }

    init() {
        syncedLineCount = max(0, defaults.integer(forKey: Self.syncedLineCountKey))
        let syncedTimestamp = defaults.double(forKey: Self.lastSyncedTsKey)
        if syncedTimestamp > 0 {
            lastSyncedTs = Date(timeIntervalSince1970: syncedTimestamp)
            lastSyncAt = lastSyncedTs
        }
        ensureDirectoryExists()
        loadEvents()
        if events.count > Self.trimThreshold {
            trimOldestHalf()
        }
        syncedLineCount = min(syncedLineCount, events.count)
        refreshCounts()
    }

    func log(_ event: TelemetryEvent, settings: FilterSettings) {
        guard settings.telemetryEnabled, let fileURL else { return }
        ensureDirectoryExists()
        if !fileManager.fileExists(atPath: fileURL.path) {
            fileManager.createFile(atPath: fileURL.path, contents: nil)
        }

        var storedEvent = event
        if !settings.telemetryIncludeSnippets {
            storedEvent.snippet = ""
        } else {
            storedEvent.snippet = String(storedEvent.snippet.prefix(240))
        }
        guard let line = encodedLine(storedEvent) else { return }

        events.append(storedEvent)
        if events.count > Self.trimThreshold {
            trimOldestHalf()
        } else if let handle = try? FileHandle(forWritingTo: fileURL) {
            defer { try? handle.close() }
            do {
                try handle.seekToEnd()
                try handle.write(contentsOf: line)
            } catch {
                events.removeLast()
                return
            }
        } else if (try? line.write(to: fileURL, options: .atomic)) != nil {
            // Fallback when FileHandle(forWritingTo:) fails (e.g. file did not exist yet).
        } else {
            events.removeLast()
            return
        }

        refreshCounts()
        if settings.telemetryAutoSync,
           !settings.telemetryEndpointURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           unsyncedCount >= 15,
           !syncScheduled {
            syncScheduled = true
            Task { @MainActor in
                _ = await syncNow(settings: settings)
                syncScheduled = false
            }
        }
    }

    func exportJSONLFile() -> URL? {
        let url = fileManager.temporaryDirectory.appendingPathComponent("XGate-telemetry.jsonl")
        let data = events.reduce(into: Data()) { partial, event in
            guard let line = encodedLine(event) else { return }
            partial.append(line)
        }
        guard (try? data.write(to: url, options: .atomic)) != nil else { return nil }
        return url
    }

    func exportPortableJSONFile() -> URL? {
        struct PortableDump: Encodable {
            let exported_at: String
            let device: String
            let app_version: String
            let summary: TelemetrySummary
            let events: [TelemetryEvent]
        }

        let dump = PortableDump(
            exported_at: Self.timestamp(Date()),
            device: Self.deviceModelIdentifier(),
            app_version: Self.appVersion(),
            summary: summary,
            events: events
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(dump) else { return nil }
        let url = fileManager.temporaryDirectory.appendingPathComponent("XGate-telemetry-dump.json")
        guard (try? data.write(to: url, options: .atomic)) != nil else { return nil }
        return url
    }

    func syncNow(settings: FilterSettings) async -> String {
        guard !isSyncing else {
            lastSyncStatus = "Sync already in progress"
            return lastSyncStatus
        }
        let endpoint = settings.telemetryEndpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let baseURL = xgateTelemetryHTTPURL(endpoint) else {
            lastSyncStatus = "Sync failed · invalid endpoint"
            return lastSyncStatus
        }
        let start = min(syncedLineCount, events.count)
        let pending = Array(events.dropFirst(start))
        guard !pending.isEmpty else {
            lastSyncStatus = "No unsynced events"
            return lastSyncStatus
        }

        isSyncing = true
        defer { isSyncing = false }
        let capturedGeneration = generation
        let started = Date()
        let clickHouse = Self.isClickHouseEndpoint(endpoint)
        let requestURL: URL?
        let body: Data?
        if clickHouse {
            requestURL = Self.clickHouseInsertURL(baseURL)
            body = pending.reduce(into: Data()) { partial, event in
                guard let line = encodedLine(event) else { return }
                partial.append(line)
            }
        } else {
            requestURL = baseURL
            struct WebhookPayload: Encodable {
                let events: [TelemetryEvent]
            }
            body = try? JSONEncoder().encode(WebhookPayload(events: pending))
        }
        guard let requestURL, let body else {
            lastSyncStatus = "Sync failed · could not encode events"
            return lastSyncStatus
        }

        var request = URLRequest(url: requestURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.httpBody = body
        request.setValue(clickHouse ? "application/x-ndjson" : "application/json",
                         forHTTPHeaderField: "Content-Type")
        if clickHouse {
            if !settings.telemetryUser.isEmpty {
                request.setValue(settings.telemetryUser, forHTTPHeaderField: "X-ClickHouse-User")
            }
            if !settings.telemetrySecret.isEmpty {
                request.setValue(settings.telemetrySecret, forHTTPHeaderField: "X-ClickHouse-Key")
            }
        } else if !settings.telemetrySecret.isEmpty {
            request.setValue("Bearer \(settings.telemetrySecret)", forHTTPHeaderField: "Authorization")
        }

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            let latency = Int(Date().timeIntervalSince(started) * 1_000)
            guard let http = response as? HTTPURLResponse else {
                lastSyncStatus = "Sync failed · invalid response"
                return lastSyncStatus
            }
            guard (200..<300).contains(http.statusCode) else {
                lastSyncStatus = "Sync failed · HTTP \(http.statusCode)"
                return lastSyncStatus
            }
            if generation == capturedGeneration {
                syncedLineCount = min(events.count, start + pending.count)
                persistWatermark()
                lastSyncedTs = Date()
                lastSyncAt = lastSyncedTs
                defaults.set(lastSyncedTs?.timeIntervalSince1970 ?? 0,
                             forKey: Self.lastSyncedTsKey)
                refreshCounts()
                lastSyncStatus = "Synced \(pending.count) rows · \(latency) ms"
            }
            return "Synced \(pending.count) rows · \(latency) ms"
        } catch {
            if generation == capturedGeneration {
                lastSyncStatus = "Sync failed · \(xgateTelemetryConciseError(error))"
            }
            return lastSyncStatus
        }
    }

    func testEndpoint(settings: FilterSettings) async -> String {
        let endpoint = settings.telemetryEndpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let baseURL = xgateTelemetryHTTPURL(endpoint) else {
            return "Invalid endpoint URL"
        }
        let clickHouse = Self.isClickHouseEndpoint(endpoint)
        let url: URL?
        if clickHouse {
            var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
            components?.path = "/ping"
            components?.query = nil
            components?.fragment = nil
            url = components?.url
        } else {
            url = baseURL
        }
        guard let url else { return "Invalid endpoint URL" }

        var request = URLRequest(url: url)
        request.httpMethod = clickHouse ? "GET" : "HEAD"
        request.timeoutInterval = 8
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if clickHouse {
            if !settings.telemetryUser.isEmpty {
                request.setValue(settings.telemetryUser, forHTTPHeaderField: "X-ClickHouse-User")
            }
            if !settings.telemetrySecret.isEmpty {
                request.setValue(settings.telemetrySecret, forHTTPHeaderField: "X-ClickHouse-Key")
            }
        } else if !settings.telemetrySecret.isEmpty {
            request.setValue("Bearer \(settings.telemetrySecret)", forHTTPHeaderField: "Authorization")
        }

        let started = Date()
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            let latency = Int(Date().timeIntervalSince(started) * 1_000)
            guard let http = response as? HTTPURLResponse else {
                return "Invalid response · \(latency) ms"
            }
            return "HTTP \(http.statusCode) · \(latency) ms"
        } catch {
            let latency = Int(Date().timeIntervalSince(started) * 1_000)
            return "Request failed · \(latency) ms"
        }
    }

    func clearLocalLog() {
        generation += 1
        events.removeAll()
        syncedLineCount = 0
        lastSyncedTs = nil
        defaults.removeObject(forKey: Self.syncedLineCountKey)
        defaults.removeObject(forKey: Self.lastSyncedTsKey)
        if let fileURL {
            try? fileManager.removeItem(at: fileURL)
            if !fileManager.fileExists(atPath: fileURL.path) {
                fileManager.createFile(atPath: fileURL.path, contents: nil)
            }
        }
        ensureDirectoryExists()
        lastSyncAt = nil
        lastSyncStatus = "Local only"
        refreshCounts()
    }

    nonisolated static func deviceModelIdentifier() -> String {
        #if canImport(Darwin)
        var size = 0
        if sysctlbyname("hw.machine", nil, &size, nil, 0) == 0 && size > 0 {
            var buffer = [CChar](repeating: 0, count: size)
            if sysctlbyname("hw.machine", &buffer, &size, nil, 0) == 0 {
                let value = String(cString: buffer)
                if !value.isEmpty { return value }
            }
        }
        #endif
        var systemInfo = utsname()
        let value = withUnsafePointer(to: &systemInfo.machine) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: Int(_SYS_NAMELEN)) { String(cString: $0) }
        }
        if !value.isEmpty { return value }
        #if canImport(UIKit)
        return UIDevice.current.model
        #else
        return "unknown"
        #endif
    }

    private static func isClickHouseEndpoint(_ urlString: String) -> Bool {
        let value = urlString.lowercased()
        return value.contains(":8123") || value.contains("clickhouse")
            || value.contains("format%20jsoneachrow") || value.contains("jsoneachrow")
    }

    private static func clickHouseInsertURL(_ baseURL: URL) -> URL? {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            return nil
        }
        let hasQuery = components.queryItems?.contains { $0.name == "query" } ?? false
        if !hasQuery {
            if components.path.isEmpty { components.path = "/" }
            var items = components.queryItems ?? []
            items.append(URLQueryItem(name: "query", value: "INSERT INTO xgate.events FORMAT JSONEachRow"))
            items.append(URLQueryItem(name: "input_format_skip_unknown_fields", value: "1"))
            components.queryItems = items
        }
        return components.url
    }

    private static func timestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return formatter.string(from: date)
    }

    private static func appVersion() -> String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
        return build.map { "\(version) (\($0))" } ?? version
    }

    private func ensureDirectoryExists() {
        guard let directoryURL else { return }
        try? fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        if let fileURL, !fileManager.fileExists(atPath: fileURL.path) {
            fileManager.createFile(atPath: fileURL.path, contents: nil)
        }
    }

    private func loadEvents() {
        guard let fileURL, let data = try? Data(contentsOf: fileURL),
              let contents = String(data: data, encoding: .utf8) else { return }
        let decoder = JSONDecoder()
        events = contents.split(separator: "\n", omittingEmptySubsequences: true).compactMap { line in
            guard let lineData = line.data(using: .utf8) else { return nil }
            return try? decoder.decode(TelemetryEvent.self, from: lineData)
        }
    }

    private func encodedLine(_ event: TelemetryEvent) -> Data? {
        guard var data = try? JSONEncoder().encode(event) else { return nil }
        data.append(0x0A)
        return data
    }

    private func trimOldestHalf() {
        let retainedCount = Self.maximumEventCount / 2
        let removedCount = max(0, events.count - retainedCount)
        guard removedCount > 0 else { return }
        events.removeFirst(removedCount)
        syncedLineCount = max(0, syncedLineCount - removedCount)
        persistWatermark()
        generation += 1
        writeAllEvents()
    }

    private func writeAllEvents() {
        guard let fileURL else { return }
        let data = events.reduce(into: Data()) { partial, event in
            guard let line = encodedLine(event) else { return }
            partial.append(line)
        }
        try? data.write(to: fileURL, options: .atomic)
    }

    private func persistWatermark() {
        defaults.set(syncedLineCount, forKey: Self.syncedLineCountKey)
    }

    private func refreshCounts() {
        totalStoredCount = events.count
        unsyncedCount = max(0, events.count - min(syncedLineCount, events.count))
        summary = makeSummary()
    }

    private func makeSummary() -> TelemetrySummary {
        var byDecision: [String: Int] = [:]
        var byEngine: [String: Int] = [:]
        var bySurface: [String: Int] = [:]
        var falsePositives = 0
        var falseNegatives = 0
        for event in events {
            byDecision[event.decision, default: 0] += 1
            byEngine[event.engine, default: 0] += 1
            bySurface[event.surface, default: 0] += 1
            let action = event.user_action.lowercased()
                .replacingOccurrences(of: "-", with: "_")
                .replacingOccurrences(of: " ", with: "_")
            if action == "revealed_fp" || action == "allowed_fp"
                || action == "false_positive" || action == "falsepositive" {
                falsePositives += 1
            } else if action == "manual_fn" || action == "false_negative" || action == "falsenegative" {
                falseNegatives += 1
            }
        }

        let latencies = events.map(\.latency_ms).sorted()
        let average = latencies.isEmpty ? 0 : latencies.reduce(0, +) / Double(latencies.count)
        let p50: Double
        if latencies.isEmpty {
            p50 = 0
        } else {
            let rank = Int(ceil(Double(latencies.count) * 0.5)) - 1
            p50 = latencies[max(0, min(rank, latencies.count - 1))]
        }
        let appleLatencies = events.filter { $0.engine == "apple_ai" }.map(\.latency_ms)
        let appleAverage = appleLatencies.isEmpty
            ? 0
            : appleLatencies.reduce(0, +) / Double(appleLatencies.count)
        let searchEvents = events.filter {
            $0.surface.lowercased() == "search" && $0.decision != "user_feedback"
        }
        let searchSlop = searchEvents.filter {
            ["ai_slop", "slop", "heuristic_slop"].contains($0.decision.lowercased())
        }.count
        let searchRate = searchEvents.isEmpty ? 0 : Double(searchSlop) / Double(searchEvents.count)

        return TelemetrySummary(
            totalEvents: events.count,
            unsyncedCount: max(0, events.count - min(syncedLineCount, events.count)),
            byDecision: byDecision,
            byEngine: byEngine,
            bySurface: bySurface,
            falsePositives: falsePositives,
            falseNegatives: falseNegatives,
            avgLatencyMs: average,
            p50LatencyMs: p50,
            appleAIAvgLatencyMs: appleAverage,
            searchSlopRate: searchRate
        )
    }
}

private func xgateTelemetryHTTPURL(_ string: String) -> URL? {
    let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let components = URLComponents(string: trimmed),
          let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
          let host = components.host, !host.isEmpty else { return nil }
    return components.url
}

private func xgateTelemetryConciseError(_ error: Error) -> String {
    let message = error.localizedDescription
        .replacingOccurrences(of: "\n", with: " ")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    return String(message.prefix(160))
}
