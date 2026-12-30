import XCTest
@testable import XGate

private func makeTelemetryEvent(
    tweetID: String = "1",
    surface: String = "home_for_you",
    decision: String = "organic_pass",
    engine: String = "local",
    latencyMs: Double = 100,
    score: Double = 0.1,
    userAction: String = ""
) -> TelemetryEvent {
    TelemetryEvent(
        ts: "2026-01-01 00:00:00.000",
        device: "test-device",
        app_version: "1.0",
        surface: surface,
        tweet_id: tweetID,
        handle: "example",
        is_blue: 0,
        is_reply: 0,
        is_repost: 0,
        has_media: 0,
        snippet: "sample",
        decision: decision,
        engine: engine,
        score: score,
        reason: "test",
        latency_ms: latencyMs,
        user_action: userAction
    )
}

private func makeOrganicTweet(
    id: String,
    handle: String,
    text: String,
    isRepost: Bool = false,
    isQuote: Bool = false,
    hasCommunityNote: Bool = false,
    likes: Int = 10,
    views: Int = 100
) -> OrganicTweet {
    OrganicTweet(
        id: id,
        handle: handle,
        displayName: handle,
        bio: "",
        text: text,
        isBlue: false,
        isReply: false,
        isRepost: isRepost,
        isQuote: isQuote,
        hasMedia: false,
        hasCommunityNote: hasCommunityNote,
        likes: likes,
        views: views,
        createdAt: "2026-01-01",
        url: "https://x.com/\(handle)/status/\(id)"
    )
}

/// Isolates `UserDefaults.standard` per test.
///
/// `FilterSettings` and `TopicListsManager` persist via `didSet`/init on
/// `UserDefaults.standard` (the simulator host app's domain). Snapshot the
/// app's whole persistent domain in `setUp()` and restore it exactly in
/// `tearDown()`, so a test run leaves zero leftover keys (e.g. a test's
/// `aiSlopThreshold = 0`, `example.invalid` URLs, or Draft/Local/NewX
/// lists) in the live host app. Restoring the domain (rather than only
/// known keys) also covers keys added by future `FilterSettings` /
/// `TopicListsManager` / `TelemetryStore` properties.
@MainActor
class BaseIsolatedTestCase: XCTestCase {
    private var savedPersistentDomain: [String: Any]?
    private var savedDomainExisted = false
    private var didCaptureSnapshot = false

    override func setUp() {
        super.setUp()
        let bundleID = Bundle.main.bundleIdentifier ?? ""
        guard !bundleID.isEmpty else { return }
        let defaults = UserDefaults.standard
        savedDomainExisted = defaults.persistentDomain(forName: bundleID) != nil
        savedPersistentDomain = defaults.persistentDomain(forName: bundleID)
        didCaptureSnapshot = true
    }

    override func tearDown() {
        let defaults = UserDefaults.standard
        let bundleID = Bundle.main.bundleIdentifier ?? ""
        if didCaptureSnapshot && !bundleID.isEmpty {
            defaults.removePersistentDomain(forName: bundleID)
            if savedDomainExisted, let saved = savedPersistentDomain {
                defaults.setPersistentDomain(saved, forName: bundleID)
            }
        }
        defaults.synchronize()
        savedPersistentDomain = nil
        savedDomainExisted = false
        didCaptureSnapshot = false
        super.tearDown()
    }
}

@MainActor
final class TelemetryAndSettingsTests: BaseIsolatedTestCase {
    private func loggingSettings() -> FilterSettings {
        let settings = FilterSettings()
        settings.telemetryEnabled = true
        settings.telemetryIncludeSnippets = true
        settings.telemetryAutoSync = false
        settings.telemetryEndpointURL = ""
        return settings
    }

    func testClickHouseDetectionByPort() {
        XCTAssertTrue(TelemetryStore.isClickHouseEndpoint("http://localhost:8123"))
        XCTAssertTrue(TelemetryStore.isClickHouseEndpoint("https://example.test:8123/?query=SELECT%201"))
        XCTAssertFalse(TelemetryStore.isClickHouseEndpoint("https://example.test:8443/hook"))
    }

    func testClickHouseDetectionByQueryAndHost() {
        XCTAssertTrue(TelemetryStore.isClickHouseEndpoint("https://example.test/?query=SELECT%201"))
        XCTAssertTrue(TelemetryStore.isClickHouseEndpoint("https://example.test/?Query=SELECT%201"))
        XCTAssertTrue(TelemetryStore.isClickHouseEndpoint("https://clickhouse.example.test/"))
        XCTAssertTrue(TelemetryStore.isClickHouseEndpoint("https://my-clickhouse.internal/"))
        XCTAssertFalse(TelemetryStore.isClickHouseEndpoint("https://example.test/webhook"))
        XCTAssertFalse(TelemetryStore.isClickHouseEndpoint("https://example.test/?other=1"))
    }

    func testSearchSlopRateExcludesAdAndClutter() {
        let store = TelemetryStore()
        store.clearLocalLog()
        let settings = loggingSettings()
        store.log(makeTelemetryEvent(tweetID: "s1", surface: "search", decision: "ai_slop"), settings: settings)
        store.log(makeTelemetryEvent(tweetID: "s2", surface: "search", decision: "organic_pass"), settings: settings)
        store.log(makeTelemetryEvent(tweetID: "s3", surface: "search", decision: "ad"), settings: settings)
        store.log(makeTelemetryEvent(tweetID: "s4", surface: "search", decision: "clutter"), settings: settings)
        store.log(makeTelemetryEvent(tweetID: "h1", surface: "home_for_you", decision: "ai_slop"), settings: settings)
        XCTAssertEqual(store.summary.searchSlopRate, 0.5, accuracy: 0.0001)
    }

    func testFilteredMutedAndAppleAITimeoutDecisionsStayDistinct() {
        let store = TelemetryStore()
        store.clearLocalLog()
        let settings = loggingSettings()
        store.log(makeTelemetryEvent(tweetID: "f1", surface: "search", decision: "filtered_repost", engine: "js_filter"), settings: settings)
        store.log(makeTelemetryEvent(tweetID: "f2", surface: "search", decision: "filtered_quote", engine: "js_filter"), settings: settings)
        store.log(makeTelemetryEvent(tweetID: "f3", surface: "search", decision: "muted", engine: "js_filter"), settings: settings)
        store.log(makeTelemetryEvent(tweetID: "f4", surface: "search", decision: "apple_ai_timeout", engine: "apple_ai"), settings: settings)
        store.log(makeTelemetryEvent(tweetID: "f5", surface: "search", decision: "slop", engine: "heuristic"), settings: settings)
        store.log(makeTelemetryEvent(tweetID: "f6", surface: "search", decision: "organic_pass"), settings: settings)
        XCTAssertEqual(store.summary.totalEvents, 6)
        XCTAssertEqual(store.summary.byDecision["filtered_repost"], 1)
        XCTAssertEqual(store.summary.byDecision["filtered_quote"], 1)
        XCTAssertEqual(store.summary.byDecision["muted"], 1)
        XCTAssertEqual(store.summary.byDecision["apple_ai_timeout"], 1)
        XCTAssertEqual(store.summary.byEngine["js_filter"], 3)
        XCTAssertEqual(store.summary.byEngine["heuristic"], 1)
        // Only slop vs organic_pass are classified: filters/muted/timeouts
        // must not inflate or dilute the search slop rate.
        XCTAssertEqual(store.summary.searchSlopRate, 0.5, accuracy: 0.0001)
    }

    func testTimelineAuditorNeverCountsFilteredOrMutedDecisionsAsSlop() {
        let settings = FilterSettings()
        settings.heuristicSlopThreshold = 60
        func event(handle: String, decision: String, reason: String, tweetID: String) -> TelemetryEvent {
            var e = makeTelemetryEvent(tweetID: tweetID, decision: decision, engine: "js_filter")
            e.handle = handle
            e.reason = reason
            return e
        }
        let events = [
            event(handle: "prefvoice", decision: "filtered_repost", reason: "repost", tweetID: "p1"),
            event(handle: "prefvoice", decision: "filtered_quote", reason: "quote", tweetID: "p2"),
            event(handle: "prefvoice", decision: "filtered_reply", reason: "reply", tweetID: "p3"),
            event(handle: "prefvoice", decision: "muted", reason: "muted", tweetID: "p4"),
            event(handle: "prefvoice", decision: "slop", reason: "slop", tweetID: "p5"),
        ]
        let audited = TimelineAuditor.audit(events: events, feedBuffer: [], lists: [], settings: settings)
        let account = audited.first(where: { $0.handle == "prefvoice" })
        XCTAssertEqual(account?.postsSeen, 5)
        XCTAssertEqual(account?.slopCount, 1)
        XCTAssertEqual(account?.slopRate ?? -1, 0.2, accuracy: 0.0001)
        XCTAssertEqual(account?.verdict, .watch)
    }

    func testAvgLatencyExcludesZeroMilliseconds() {
        let store = TelemetryStore()
        store.clearLocalLog()
        let settings = loggingSettings()
        store.log(makeTelemetryEvent(tweetID: "l1", latencyMs: 100), settings: settings)
        store.log(makeTelemetryEvent(tweetID: "l2", latencyMs: 0), settings: settings)
        store.log(makeTelemetryEvent(tweetID: "l3", latencyMs: 300), settings: settings)
        XCTAssertEqual(store.summary.avgLatencyMs, 200, accuracy: 0.0001)
        XCTAssertEqual(store.summary.p50LatencyMs, 100, accuracy: 0.0001)
    }

    func testFalsePositivesAndNegativesDeduplicateByTweetID() {
        let store = TelemetryStore()
        store.clearLocalLog()
        let settings = loggingSettings()
        // Same tweet_id reported twice as FP: counted once.
        store.log(makeTelemetryEvent(tweetID: "dup", userAction: "revealed_fp"), settings: settings)
        store.log(makeTelemetryEvent(tweetID: "dup", userAction: "allowed_fp"), settings: settings)
        // Last action wins: an FN followed by a neutral action is not an FN.
        store.log(makeTelemetryEvent(tweetID: "last-wins", userAction: "manual_fn"), settings: settings)
        store.log(makeTelemetryEvent(tweetID: "last-wins", userAction: ""), settings: settings)
        store.log(makeTelemetryEvent(tweetID: "real-fn", userAction: "false_negative"), settings: settings)
        XCTAssertEqual(store.summary.falsePositives, 1)
        XCTAssertEqual(store.summary.falseNegatives, 1)
    }

    func testNonFiniteValuesAreSanitized() {
        let store = TelemetryStore()
        store.clearLocalLog()
        let settings = loggingSettings()
        store.log(makeTelemetryEvent(tweetID: "nonfinite1", latencyMs: .nan, score: .nan), settings: settings)
        store.log(makeTelemetryEvent(tweetID: "ok", latencyMs: 120), settings: settings)
        XCTAssertTrue(store.summary.avgLatencyMs.isFinite)
        XCTAssertEqual(store.summary.avgLatencyMs, 120, accuracy: 0.0001)
        if let url = store.exportJSONLFile(),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            XCTAssertFalse(text.contains("NaN"))
            XCTAssertFalse(text.contains("nan"))
        }
    }

    func testImportConfigJSONClampsThresholds() {
        let settings = FilterSettings()
        let json = #"{"version":2,"heuristicSlopThreshold":-5,"aiSlopThreshold":999}"#
        XCTAssertTrue(settings.importConfigJSON(json))
        XCTAssertEqual(settings.heuristicSlopThreshold, 0, accuracy: 0.0001)
        XCTAssertEqual(settings.aiSlopThreshold, 1, accuracy: 0.0001)

        let high = FilterSettings()
        XCTAssertTrue(high.importConfigJSON(#"{"heuristicSlopThreshold":999,"aiSlopThreshold":-5}"#))
        XCTAssertEqual(high.heuristicSlopThreshold, 100, accuracy: 0.0001)
        XCTAssertEqual(high.aiSlopThreshold, 0, accuracy: 0.0001)
    }

    func testImportConfigJSONRejectsNonHTTPURLs() {
        let settings = FilterSettings()
        settings.fleetJudgeURL = "https://example.test/previous"
        XCTAssertFalse(settings.importConfigJSON(#"{"fleetJudgeURL":"ftp://example.test/judge"}"#))
        XCTAssertFalse(settings.importConfigJSON(#"{"byoBaseURL":"file:///etc/passwd"}"#))
        XCTAssertFalse(settings.importConfigJSON(#"{"telemetryEndpointURL":"javascript:alert(1)"}"#))
        XCTAssertEqual(settings.fleetJudgeURL, "https://example.test/previous")
        XCTAssertFalse(settings.importConfigJSON("not json"))
    }

    func testExportConfigJSONNeverExportsSecrets() {
        let settings = FilterSettings()
        settings.byoAPIKey = "unit-test-byo-secret-value"
        settings.telemetrySecret = "unit-test-telemetry-secret-value"
        defer {
            settings.byoAPIKey = ""
            settings.telemetrySecret = ""
        }
        let exported = settings.exportConfigJSON()
        XCTAssertFalse(exported.contains("unit-test-byo-secret-value"))
        XCTAssertFalse(exported.contains("unit-test-telemetry-secret-value"))
        XCTAssertFalse(exported.contains("byoAPIKey"))
        XCTAssertFalse(exported.contains("telemetrySecret"))
    }

    func testJudgeProviderPresetsAndURLNormalization() {
        let settings = FilterSettings()
        settings.applyJudgePreset(.jevCloud)
        XCTAssertEqual(settings.judgeProvider, .jevCloud)
        XCTAssertEqual(settings.fleetJudgeURL, "https://api.typesafe.ai/v1/systemone")
        XCTAssertEqual(settings.judgeModel, "jev-latest")

        settings.applyJudgePreset(.custom)
        XCTAssertEqual(settings.judgeProvider, .custom)
        XCTAssertEqual(settings.fleetJudgeURL, "")
        XCTAssertEqual(settings.judgeModel, "judge")

        settings.judgeProvider = .custom
        settings.judgeModel = ""
        settings.fleetJudgeURL = "http://host:8611"
        XCTAssertEqual(settings.effectiveJudgeURL, "http://host:8611/v1/systemone")
        XCTAssertEqual(settings.effectiveJudgeModel, "judge")

        settings.fleetJudgeURL = "https://api.typesafe.ai"
        XCTAssertEqual(settings.effectiveJudgeURL, "https://api.typesafe.ai/v1/systemone")
        XCTAssertEqual(settings.effectiveJudgeModel, "jev-latest")

        settings.fleetJudgeURL = "http://host:8611/v1"
        XCTAssertEqual(settings.effectiveJudgeURL, "http://host:8611/v1/systemone")
        settings.fleetJudgeURL = "http://host:8611/v1/"
        XCTAssertEqual(settings.effectiveJudgeURL, "http://host:8611/v1/systemone")
        settings.fleetJudgeURL = "http://host:8611/v1/systemone/"
        XCTAssertEqual(settings.effectiveJudgeURL, "http://host:8611/v1/systemone")
        settings.judgeModel = "explicit-model"
        XCTAssertEqual(settings.effectiveJudgeModel, "explicit-model")
        settings.judgeModel = ""

        settings.judgeProvider = .jevCloud
        settings.fleetJudgeURL = "https://api.typesafe.ai/v1/systemone"
        settings.judgeAPIKey = ""
        XCTAssertFalse(settings.isJudgeConfigured)
        settings.judgeAPIKey = "jev-test-key"
        XCTAssertTrue(settings.isJudgeConfigured)

        settings.judgeProvider = .custom
        settings.judgeAPIKey = ""
        settings.fleetJudgeURL = "http://host:8611"
        XCTAssertTrue(settings.isJudgeConfigured)
        settings.fleetJudgeURL = ""
        XCTAssertFalse(settings.isJudgeConfigured)
        defer { settings.judgeAPIKey = "" }
    }

    func testExportConfigJSONNeverExportsJudgeAPIKey() {
        let settings = FilterSettings()
        settings.applyJudgePreset(.jevCloud)
        settings.judgeAPIKey = "unit-test-judge-secret-value"
        settings.byoAPIKey = "unit-test-byo-secret-value-2"
        settings.telemetrySecret = "unit-test-clickhouse-password-value"
        defer {
            settings.judgeAPIKey = ""
            settings.byoAPIKey = ""
            settings.telemetrySecret = ""
        }
        let exported = settings.exportConfigJSON()
        XCTAssertFalse(exported.contains("unit-test-judge-secret-value"))
        XCTAssertFalse(exported.contains("unit-test-byo-secret-value-2"))
        XCTAssertFalse(exported.contains("unit-test-clickhouse-password-value"))
        XCTAssertFalse(exported.contains("judgeAPIKey"))
        XCTAssertFalse(exported.contains("byoAPIKey"))
        XCTAssertFalse(exported.contains("telemetrySecret"))
        XCTAssertTrue(exported.contains("jev_cloud"))
        XCTAssertTrue(exported.contains("jev-latest"))

        let restored = FilterSettings()
        XCTAssertTrue(restored.importConfigJSON(exported))
        XCTAssertEqual(restored.judgeProvider, .jevCloud)
        XCTAssertEqual(restored.judgeModel, "jev-latest")
        XCTAssertEqual(restored.fleetJudgeURL, "https://api.typesafe.ai/v1/systemone")
    }

    func testFreshSettingsDefaultsToAdaptiveVideoQuality() {
        UserDefaults.standard.removeObject(forKey: "videoQuality")
        XCTAssertEqual(FilterSettings().videoQuality, .auto)
    }

    func testTelemetryStoreBufferedLogFlushesCleanly() {
        let store = TelemetryStore()
        store.clearLocalLog()
        let settings = loggingSettings()
        store.log(makeTelemetryEvent(tweetID: "flush-1", decision: "organic_pass"), settings: settings)
        XCTAssertEqual(store.summary.totalEvents, 1)
        store.flushPendingWrites()
        let fresh = TelemetryStore()
        XCTAssertEqual(fresh.summary.totalEvents, 1)
        XCTAssertTrue(fresh.allEventsSnapshot().contains(where: { $0.tweet_id == "flush-1" }))
    }

    func testOrganicTweetFollowersDecoding() throws {
        let base = #"{"id":"ft1","handle":"gpuvoice","displayName":"GPU Voice","bio":"GPU engineering","text":"RDNA benchmarks in detail","isBlue":false,"isReply":false,"isRepost":false,"isQuote":false,"hasMedia":false,"hasCommunityNote":false,"likes":12,"views":300,"createdAt":"2026-01-01","url":"https://x.com/gpuvoice/status/ft1"}"#
        let withFollowers = base.replacingOccurrences(of: "\"url\":", with: "\"followers\":12500,\"url\":" )
        let decodedWith = try JSONDecoder().decode(OrganicTweet.self, from: Data(withFollowers.utf8))
        XCTAssertEqual(decodedWith.followers, 12500)
        XCTAssertEqual(decodedWith.handle, "gpuvoice")
        let decodedWithout = try JSONDecoder().decode(OrganicTweet.self, from: Data(base.utf8))
        XCTAssertNil(decodedWithout.followers)
        XCTAssertEqual(decodedWithout.id, "ft1")
        XCTAssertEqual(decodedWithout.surface, "unknown")
    }
}

@MainActor
final class AIBrainAndCuratorTests: BaseIsolatedTestCase {
    private func curatorSettings(engine: AIEngineMode) -> FilterSettings {
        let settings = FilterSettings()
        settings.aiEngine = engine
        settings.byoBaseURL = "https://example.invalid/v1"
        settings.byoModel = "unit-test-model"
        settings.byoAPIKey = ""
        settings.fleetJudgeURL = "https://example.invalid/judge"
        settings.curatorTopicsText = "AI & Infra"
        settings.hideReposts = false
        settings.hideQuotes = false
        settings.hideReplies = false
        settings.hideBlueCheckReplies = false
        settings.hideParodyAccounts = false
        settings.mutedHandlesText = ""
        return settings
    }

    private func curatorTweets() -> [OrganicTweet] {
        [
            makeOrganicTweet(id: "c1", handle: "engineer", text: "A detailed look at GPU inference, training throughput, and model serving on real clusters.", likes: 42, views: 900),
            makeOrganicTweet(id: "c2", handle: "researcher", text: "Machine learning systems need careful evaluation before any claim about model quality.", likes: 12, views: 200)
        ]
    }

    func testPrefilterRejectsShortTcoEmojiOnlyAndSingleWord() {
        XCTAssertFalse(SlopBrain.meaningfulTextQualifies("short text"))
        XCTAssertFalse(SlopBrain.meaningfulTextQualifies("https://t.co/abc123"))
        XCTAssertFalse(SlopBrain.meaningfulTextQualifies("🔥🔥🔥🔥🔥🔥🔥🔥🔥🔥"))
        XCTAssertFalse(SlopBrain.meaningfulTextQualifies("supercalifragilisticexpialidocious"))
        XCTAssertEqual(SlopBrain.meaningfulTextLength("https://t.co/abc123"), 0)
    }

    func testPrefilterAcceptsRealSentence() {
        XCTAssertTrue(SlopBrain.meaningfulTextQualifies("The quick brown fox jumps over the lazy dog today."))
        XCTAssertTrue(SlopBrain.meaningfulTextQualifies("A detailed post about GPU inference, model training, and serving real clusters."))
    }

    func testAIEngineModeNamesAndAutoDescription() {
        XCTAssertEqual(AIEngineMode.appleIntelligence.displayName, "Apple Intelligence")
        XCTAssertTrue(AIEngineMode.auto.detail.contains("Apple Intelligence"))
        XCTAssertEqual(AIEngineMode.allCases, [.auto, .fleetJudge, .appleIntelligence, .byoOpenAI, .off])
        XCTAssertEqual(AIEngineMode.auto.displayName, "Auto")
        XCTAssertEqual(AIEngineMode.off.displayName, "Heuristic Only")
    }

    func testSystemOneWireRequestAndResponseSchema() throws {
        let body = FleetJudgeClient.buildSystemOneBody(model: "jev-latest", text: "Comment AI for a free prompt pack", instruction: "Flag engagement bait.")
        XCTAssertEqual(body["model"] as? String, "jev-latest")
        XCTAssertEqual(body["state"] as? String, "Comment AI for a free prompt pack")
        XCTAssertNil(body["input"])
        XCTAssertNil(body["instruction"])
        XCTAssertNil(body["mode"])
        XCTAssertNil(body["context"])
        let questions = try XCTUnwrap(body["questions"] as? [String: Any])
        let slop = try XCTUnwrap(questions["slop"] as? [String: Any])
        XCTAssertEqual(slop["type"] as? String, "noul")
        XCTAssertEqual(slop["instructions"] as? String, "Flag engagement bait.")
        XCTAssertNil(slop["instruction"])
        XCTAssertNil(slop["input"])

        let cloudJSON = #"{"model":"jev-1.14.0","answers":{"slop":{"type":"noul","noul":0.98}},"usage":{"input_tokens":322,"output_tokens":21}}"#
        let cloud = try JSONDecoder().decode(SystemOneResponse.self, from: Data(cloudJSON.utf8))
        XCTAssertEqual(cloud.model, "jev-1.14.0")
        XCTAssertEqual(cloud.answers?["slop"]?.type, "noul")
        XCTAssertEqual(cloud.answers?["slop"]?.noul ?? -1, 0.98, accuracy: 0.0001)
        XCTAssertNil(cloud.answers?["slop"]?.confidence)
        XCTAssertNil(cloud.usage?.upstream)
        XCTAssertNil(cloud.usage?.latency_ms)

        let selfHostedJSON = #"{"model":"basal-omni-1.14.0","answers":{"slop":{"type":"noul","noul":0.06,"confidence":0.94}},"usage":{"upstream":"basal","latency_ms":24}}"#
        let local = try JSONDecoder().decode(SystemOneResponse.self, from: Data(selfHostedJSON.utf8))
        XCTAssertEqual(local.model, "basal-omni-1.14.0")
        XCTAssertEqual(local.answers?["slop"]?.noul ?? -1, 0.06, accuracy: 0.0001)
        XCTAssertEqual(local.answers?["slop"]?.confidence ?? -1, 0.94, accuracy: 0.0001)
        XCTAssertEqual(local.usage?.upstream, "basal")
        XCTAssertEqual(local.usage?.latency_ms ?? -1, 24, accuracy: 0.0001)
    }

    func testAppleAICandidatePreGateSkipsThreadRepliesAndCalmPosts() {
        func tweet(id: String, text: String, surface: String = "home", isReply: Bool = false) -> OrganicTweet {
            OrganicTweet(id: id, handle: "example", displayName: "Example", bio: "", text: text, isBlue: false, isReply: isReply, isRepost: false, isQuote: false, hasMedia: false, hasCommunityNote: false, likes: 10, views: 100, createdAt: "2026-01-01", url: "https://x.com/example/status/\(id)", surface: surface)
        }
        XCTAssertFalse(SlopBrain.shouldRunAppleAI(on: tweet(id: "r1", text: "Adding detail to the thread above about the measurement.", surface: "tweet_detail", isReply: true)))
        XCTAssertFalse(SlopBrain.shouldRunAppleAI(on: tweet(id: "c1", text: "A detailed look at GPU inference, training throughput, and model serving on real clusters.")))
        XCTAssertTrue(SlopBrain.shouldRunAppleAI(on: tweet(id: "g1", text: "FREE GIVEAWAY! Reply to win a free prize, DM me for details https://t.co/abc123")))
    }

    func testCuratorOffAndFleetJudgeUseLocalEngine() async {
        for engine in [AIEngineMode.off, .fleetJudge] {
            let curator = FeedCurator()
            await curator.curate(tweets: curatorTweets(), settings: curatorSettings(engine: engine))
            XCTAssertEqual(curator.activeEngineLabel, "Local On-Device Curator", "engine \(engine) must stay local")
            XCTAssertFalse(curator.sections.isEmpty)
        }
    }

    func testCuratorAppleIntelligenceNeverHitsBYO() async {
        let curator = FeedCurator()
        await curator.curate(tweets: curatorTweets(), settings: curatorSettings(engine: .appleIntelligence))
        XCTAssertNotEqual(curator.activeEngineLabel, "BYO Model")
        XCTAssertFalse(curator.sections.isEmpty)
    }

    func testCuratorBYOWithEmptyModelFallsBackToLocal() async {
        let settings = curatorSettings(engine: .byoOpenAI)
        settings.byoModel = ""
        let curator = FeedCurator()
        await curator.curate(tweets: curatorTweets(), settings: settings)
        XCTAssertEqual(curator.activeEngineLabel, "Local On-Device Curator")
        XCTAssertFalse(curator.sections.isEmpty)
        XCTAssertTrue(curator.statusMessage.contains("BYO curation failed"))
    }
}

@MainActor
final class TopicListsAndFilterListsTests: BaseIsolatedTestCase {
    func testIsValidHandle() {
        XCTAssertTrue(TopicFollowList.isValidHandle("karpathy"))
        XCTAssertTrue(TopicFollowList.isValidHandle("user_123"))
        XCTAssertFalse(TopicFollowList.isValidHandle("bad handle"))
        XCTAssertFalse(TopicFollowList.isValidHandle("a/b?x"))
        XCTAssertFalse(TopicFollowList.isValidHandle("too_long_handle_123456"))
        XCTAssertFalse(TopicFollowList.isValidHandle(""))
    }

    func testDiscoverAccountsExcludesSlopAdMutedRepostsAndQuotesAndDeduplicates() {
        let manager = TopicListsManager()
        let goodText = "A substantive robotics post about navigation, sensors, and control systems in the field."
        let tweets = [
            makeOrganicTweet(id: "g1", handle: "roboticslab", text: goodText, likes: 50, views: 1000),
            makeOrganicTweet(id: "g1", handle: "roboticslab", text: goodText, likes: 50, views: 1000), // duplicate tweet id
            makeOrganicTweet(id: "g2", handle: "roboticslab", text: "Another robotics engineering update on motor control and safety testing.", likes: 30, views: 400),
            makeOrganicTweet(id: "s1", handle: "sloppyspam", text: "robotics giveaway, reply to win a free prize now!", likes: 99, views: 9999),
            makeOrganicTweet(id: "a1", handle: "adaccount", text: "robotics ad, buy this product today!", likes: 99, views: 9999),
            makeOrganicTweet(id: "m1", handle: "mutedperson", text: "robotics research on sensors and navigation.", likes: 99, views: 9999),
            makeOrganicTweet(id: "r1", handle: "reposter", text: "robotics repost about sensors and navigation.", isRepost: true, likes: 99, views: 9999),
            makeOrganicTweet(id: "q1", handle: "quoter", text: "robotics quote about sensors and navigation.", isQuote: true, likes: 99, views: 9999)
        ]
        let blocked = [
            BlockedEvent(tweetId: "s1", category: "slop", reason: "slop", handle: "sloppyspam", snippet: "", score: nil),
            BlockedEvent(tweetId: "a1", category: "ad", reason: "ad", handle: "adaccount", snippet: "", score: nil)
        ]
        manager.discoverAccounts(for: "robotics", from: tweets, blockedEvents: blocked, mutedHandles: ["mutedperson"])
        let handles = manager.suggestions.map(\.handle)
        XCTAssertEqual(handles, ["roboticslab"])
        XCTAssertEqual(manager.suggestions.first?.organicCount, 2)
        XCTAssertFalse(manager.suggestions.first?.matchedTerms.isEmpty ?? true)
    }

    func testDiscoverAccountsRanksHighSignalAuthorFirst() {
        let manager = TopicListsManager()
        let tweets = [
            makeOrganicTweet(id: "low1", handle: "lowvoice", text: "robotics mention", likes: 1, views: 10),
            makeOrganicTweet(id: "high1", handle: "highvoice", text: "A substantive robotics post about navigation, sensors, control, and field testing results.", likes: 500, views: 50000),
            makeOrganicTweet(id: "high2", handle: "highvoice", text: "More robotics engineering detail on sensors, navigation, and reliability testing.", likes: 400, views: 40000)
        ]
        manager.discoverAccounts(for: "robotics", from: tweets, blockedEvents: [], mutedHandles: [])
        XCTAssertEqual(manager.suggestions.first?.handle, "highvoice")
        XCTAssertTrue((manager.suggestions.first?.signalScore ?? 0) > (manager.suggestions.last?.signalScore ?? 0))
    }

    func testLiveFeedURLProducesEncodedFromQuery() {
        let manager = TopicListsManager()
        let list = TopicFollowList(name: "Test", topic: "robotics", handles: ["karpathy", "user_123"])
        let url = manager.liveFeedURL(for: list)
        XCTAssertNotNil(url)
        let items = URLComponents(url: url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.first(where: { $0.name == "q" })?.value, "(from:karpathy OR from:user_123)")
        XCTAssertEqual(items.first(where: { $0.name == "f" })?.value, "live")
    }

    func testDiscoverTopicLiveCreatesSearchRequestAndFiltersUnmatched() {
        let settings = FilterSettings()
        settings.byoBaseURL = ""
        settings.byoModel = ""
        let manager = TopicListsManager()
        manager.discoverTopicLive(query: "RDNA R9700", settings: settings)
        let request = try? XCTUnwrap(manager.pendingSearchRequest)
        XCTAssertNotNil(request)
        XCTAssertEqual(request?.query, "RDNA R9700")
        XCTAssertEqual(request?.products, ["Top", "People"])
        XCTAssertEqual(request?.count, 25)
        XCTAssertFalse(request?.isNativeFeed ?? true)
        XCTAssertTrue(manager.isSearchingTopic)
        guard let request else { return }

        manager.handleSearchResult(["requestId": "stale-id", "ok": true, "status": 200, "users": []])
        XCTAssertEqual(manager.pendingSearchRequest?.id, request.id)
        XCTAssertTrue(manager.discoveredAccounts.isEmpty)

        let matching: [String: Any] = ["handle": "gpuvoice", "name": "GPU Voice", "bio": "RDNA R9700 benchmarks and GPU engineering", "followers": 12500, "verified": true, "source": "top", "sampleTweets": []]
        // X's own People candidate: no literal query token in bio, must be
        // preserved but ranked below the exact keyword match.
        let peopleCandidate: [String: Any] = ["handle": "gfxinsider", "name": "GFX Insider", "bio": "Graphics hardware news", "followers": 5000, "verified": false, "source": "people", "sampleTweets": []]
        let filler: [String: Any] = ["handle": "cookingdaily", "name": "Cooking Daily", "bio": "Recipes and kitchen tips", "followers": 999999, "verified": false, "sampleTweets": []]
        manager.handleSearchResult(["requestId": request.id, "ok": true, "status": 200, "users": [matching, peopleCandidate, filler], "tweets": []])
        XCTAssertNil(manager.pendingSearchRequest)
        XCTAssertFalse(manager.isSearchingTopic)
        XCTAssertEqual(manager.discoveredAccounts.map(\.handle), ["gpuvoice", "gfxinsider"])
        XCTAssertEqual(manager.discoveredAccounts.first?.bio, "RDNA R9700 benchmarks and GPU engineering")
        XCTAssertEqual(manager.discoveredAccounts.first?.followers, 12500)
        XCTAssertTrue(manager.discoveredAccounts.first?.verified ?? false)
        XCTAssertFalse(manager.discoveredAccounts.first?.whyFollow.isEmpty ?? true)

        manager.handleSearchResult(["requestId": request.id, "ok": true, "status": 200, "users": [filler], "tweets": []])
        XCTAssertEqual(manager.discoveredAccounts.map(\.handle), ["gpuvoice", "gfxinsider"])
    }

    func testLoadNativeFeedRequestAndResultHandling() {
        let manager = TopicListsManager()
        let emptyList = TopicFollowList(name: "Empty", topic: "test", handles: [])
        manager.loadNativeFeed(for: emptyList)
        XCTAssertNotNil(manager.nativeFeedError)
        XCTAssertNil(manager.pendingSearchRequest)

        let list = TopicFollowList(name: "GPU", topic: "GPU", handles: ["gpuvoice", "chipnews"])
        manager.loadNativeFeed(for: list)
        let request = manager.pendingSearchRequest
        XCTAssertNotNil(request)
        XCTAssertEqual(request?.query, "(from:gpuvoice OR from:chipnews)")
        XCTAssertEqual(request?.products, ["Latest"])
        XCTAssertEqual(request?.count, 30)
        XCTAssertTrue(request?.isNativeFeed ?? false)
        XCTAssertEqual(request?.listId, list.id)
        XCTAssertTrue(manager.isLoadingNativeFeed)
        XCTAssertNil(manager.nativeFeedError)
        guard let request else { return }

        let tweet: [String: Any] = ["id": "nf1", "handle": "gpuvoice", "name": "GPU Voice", "bio": "GPU engineering", "text": "R9700 thermal test results", "likes": 42, "retweets": 7, "views": 9000, "createdAt": "2026-01-01", "url": "https://x.com/gpuvoice/status/nf1", "videoUrl": "https://video.twimg.com/v.mp4", "videoResolution": "1280x720"]
        manager.handleSearchResult(["requestId": request.id, "ok": true, "status": 200, "tweets": [tweet], "users": []])
        XCTAssertFalse(manager.isLoadingNativeFeed)
        XCTAssertEqual(manager.nativeFeedTweets.count, 1)
        XCTAssertEqual(manager.nativeFeedTweets.first?.id, "nf1")
        XCTAssertEqual(manager.nativeFeedTweets.first?.handle, "gpuvoice")
        XCTAssertEqual(manager.nativeFeedTweets.first?.videoUrl, "https://video.twimg.com/v.mp4")
        XCTAssertEqual(manager.nativeFeedTweets.first?.videoLabel, "1280x720")
        XCTAssertEqual(manager.nativeFeedTweets.first?.likes, 42)
        XCTAssertNil(manager.nativeFeedError)

        manager.loadNativeFeed(for: list)
        guard let errorRequest = manager.pendingSearchRequest else { XCTFail("expected pending request"); return }
        manager.handleSearchResult(["requestId": errorRequest.id, "ok": false, "status": 404, "error": "native boom"])
        XCTAssertFalse(manager.isLoadingNativeFeed)
        XCTAssertTrue(manager.nativeFeedError?.contains("native boom") ?? false)
    }


    func testFreshSettingsAreFullyLocalByDefault() {
        let d = UserDefaults.standard
        let keys = [
            "aiEngine", "fleetJudgeURL", "judgeProvider", "judgeModel",
            "byoProvider", "byoBaseURL", "byoModel",
            "telemetryEnabled", "telemetryAutoSync", "telemetryEndpointURL",
            "stripAds", "showVideoDownloadButton"
        ]
        keys.forEach { d.removeObject(forKey: $0) }
        let settings = FilterSettings()
        settings.judgeAPIKey = ""
        settings.byoAPIKey = ""
        XCTAssertEqual(settings.aiEngine, .auto)
        XCTAssertFalse(settings.isJudgeConfigured)
        XCTAssertEqual(settings.judgeProvider, .custom)
        XCTAssertEqual(settings.byoProvider, .local)
        XCTAssertTrue(settings.byoBaseURL.isEmpty)
        XCTAssertTrue(settings.telemetryEndpointURL.isEmpty)
        XCTAssertFalse(settings.telemetryAutoSync)
        XCTAssertTrue(settings.stripAds)
        XCTAssertTrue(settings.showVideoDownloadButton)
    }

    func testPinnedFollowListsDefaultToggleAndCache() throws {
        let manager = TopicListsManager()
        let list = manager.createList(name: "Pinned GPU", topic: "GPU", handles: ["gpuvoice"])
        defer { manager.deleteList(id: list.id) }
        XCTAssertTrue(list.isPinned)
        XCTAssertTrue(manager.pinnedLists.contains(where: { $0.id == list.id }))
        manager.setPinned(false, for: list.id)
        XCTAssertFalse(manager.pinnedLists.contains(where: { $0.id == list.id }))
        XCTAssertFalse(manager.lists.first(where: { $0.id == list.id })?.isPinned ?? true)
        manager.setPinned(true, for: list.id)
        XCTAssertTrue(manager.pinnedLists.contains(where: { $0.id == list.id }))

        let legacyJSON = #"{"id":"legacy-1","name":"Legacy","topic":"GPU","handles":["gpuvoice"],"createdAt":720000000}"#
        let legacy = try JSONDecoder().decode(TopicFollowList.self, from: Data(legacyJSON.utf8))
        XCTAssertTrue(legacy.isPinned)
        let encoded = try JSONEncoder().encode(list)
        let decoded = try JSONDecoder().decode(TopicFollowList.self, from: encoded)
        XCTAssertEqual(decoded.isPinned, list.isPinned)

        manager.loadNativeFeed(for: list)
        guard let request = manager.pendingSearchRequest else { XCTFail("expected pending request"); return }
        let tweet: [String: Any] = ["id": "pin1", "handle": "gpuvoice", "name": "GPU Voice", "bio": "", "text": "Pinned post", "likes": 1, "retweets": 0, "views": 10, "createdAt": "2026-01-01", "url": "https://x.com/gpuvoice/status/pin1"]
        manager.handleSearchResult(["requestId": request.id, "ok": true, "status": 200, "tweets": [tweet], "users": []])
        XCTAssertEqual(manager.cachedFeedsByListID[list.id]?.first?.id, "pin1")
        XCTAssertEqual(manager.tweets(for: list.id).first?.id, "pin1")
    }

    func testTimelineAuditorRanksNoisyAccountsAndTracksListMembership() {
        let settings = FilterSettings()
        settings.vipHandlesText = "vipvoice"
        settings.heuristicSlopThreshold = 60
        let manager = TopicListsManager()
        let list = manager.createList(name: "Local AI", topic: "Local AI", handles: ["noisyvoice"])
        defer { manager.deleteList(id: list.id) }
        func event(handle: String, decision: String, tweetID: String) -> TelemetryEvent {
            var e = makeTelemetryEvent(tweetID: tweetID, decision: decision)
            e.handle = handle
            return e
        }
        let events = [
            event(handle: "noisyvoice", decision: "ai_slop", tweetID: "n1"),
            event(handle: "noisyvoice", decision: "slop", tweetID: "n2"),
            event(handle: "noisyvoice", decision: "organic_pass", tweetID: "n3"),
            event(handle: "cleanvoice", decision: "organic_pass", tweetID: "c1"),
            event(handle: "cleanvoice", decision: "organic_pass", tweetID: "c2"),
            event(handle: "cleanvoice", decision: "organic_pass", tweetID: "c3"),
            event(handle: "cleanvoice", decision: "organic_pass", tweetID: "c4"),
            event(handle: "vipvoice", decision: "ai_slop", tweetID: "v1"),
            event(handle: "vipvoice", decision: "ai_slop", tweetID: "v2"),
        ]
        let audited = TimelineAuditor.audit(events: events, feedBuffer: [], lists: manager.lists, settings: settings)
        XCTAssertEqual(audited.first?.handle, "noisyvoice")
        XCTAssertEqual(audited.first?.verdict, .noisy)
        XCTAssertEqual(audited.first?.slopCount, 2)
        XCTAssertEqual(audited.first?.postsSeen, 3)
        XCTAssertEqual(audited.first?.inListNames, ["Local AI"])
        XCTAssertEqual(audited.first(where: { $0.handle == "cleanvoice" })?.verdict, .clean)
        XCTAssertEqual(audited.first(where: { $0.handle == "cleanvoice" })?.postsSeen, 4)
        XCTAssertNotEqual(audited.first(where: { $0.handle == "vipvoice" })?.verdict, .noisy)
        XCTAssertTrue(audited.first(where: { $0.handle == "vipvoice" })?.isVIP ?? false)
        let noisyTweet = NativeFeedTweet(id: "lt1", handle: "noisyvoice", displayName: "Noisy", bio: "", text: "FREE giveaway! Reply and DM me your wallet 🚀 100x", likes: 0, retweets: 0, views: 0, createdAt: "", url: "https://x.com/noisyvoice/status/lt1", videoUrl: nil, videoLabel: nil)
        let listAudit = TimelineAuditor.auditList(list, tweets: [noisyTweet], settings: settings)
        XCTAssertEqual(listAudit.first(where: { $0.handle == "noisyvoice" })?.verdict, .noisy)
    }

    func testTopicFollowListDecodingWithAndWithoutXListId() throws {
        let legacy = try JSONDecoder().decode(TopicFollowList.self, from: Data(#"{"id":"l1","name":"Legacy","topic":"GPU","handles":["gpuvoice"]}"#.utf8))
        XCTAssertNil(legacy.xListId); XCTAssertFalse(legacy.isSyncedToX); XCTAssertNil(legacy.xListURL); XCTAssertTrue(legacy.isPrivate); XCTAssertEqual(legacy.memberCount, 0)
        let synced = try JSONDecoder().decode(TopicFollowList.self, from: Data(#"{"id":"l2","name":"Synced","topic":"","handles":["gpuvoice"],"xListId":"12345","descriptionText":"desc","isPrivate":false,"memberCount":42,"isOwnedByMe":false,"ownerHandle":"someone","memberUserIds":{"gpuvoice":"99"}}"#.utf8))
        XCTAssertEqual(synced.xListId, "12345"); XCTAssertTrue(synced.isSyncedToX); XCTAssertEqual(synced.xListURL?.absoluteString, "https://x.com/i/lists/12345"); XCTAssertEqual(synced.displayMemberCount, 42); XCTAssertEqual(synced.memberUserIds["gpuvoice"], "99")
        let manager = TopicListsManager()
        XCTAssertEqual(manager.liveFeedURL(for: synced)?.absoluteString, "https://x.com/i/lists/12345")
        XCTAssertNotNil(manager.liveFeedURL(for: legacy))
    }
    func testHandleXListActionResultFetchListsPreservesDraftsAndRemovesStale() {
        let manager = TopicListsManager()
        let draft = manager.createList(name: "Draft", topic: "GPU", handles: ["gpuvoice"])
        let stale = TopicFollowList(name: "Stale", topic: "", handles: [], xListId: "999"); manager.lists.append(stale)
        manager.handleXListActionResult(["action": "fetchLists", "ok": true, "lists": [["xListId": "111", "name": "Real", "description": "d", "memberCount": 5, "isPrivate": true, "isPinned": true, "isOwnedByMe": true, "ownerHandle": "me"]]])
        XCTAssertTrue(manager.lists.contains(where: { $0.xListId == "111" }))
        XCTAssertTrue(manager.lists.contains(where: { $0.id == draft.id && $0.xListId == nil }))
        XCTAssertFalse(manager.lists.contains(where: { $0.xListId == "999" }))
        XCTAssertNotNil(manager.lastXListsSyncAt); XCTAssertEqual(manager.xListsStatus, "Synced 1 list from X"); XCTAssertFalse(manager.isSyncingXLists)
    }
    func testPushLocalListToXUpgradesInPlace() {
        let manager = TopicListsManager()
        let local = manager.createList(name: "Local", topic: "GPU", handles: ["gpuvoice"])
        manager.pushLocalListToX(local)
        guard let req = manager.pendingXListActions.first else { XCTFail("pending"); return }
        manager.handleXListActionResult(["action": "createList", "requestId": req.id, "ok": true, "list": ["xListId": "222", "name": "Local", "description": "GPU", "memberCount": 1, "isPrivate": true, "isPinned": true, "isOwnedByMe": true, "ownerHandle": "me"], "addedHandles": ["gpuvoice"], "memberUserIds": ["gpuvoice": "55"]])
        XCTAssertEqual(manager.lists.filter { $0.id == local.id }.count, 1)
        XCTAssertEqual(manager.lists.first(where: { $0.id == local.id })?.xListId, "222")
        XCTAssertEqual(manager.lists.first(where: { $0.id == local.id })?.memberUserIds["gpuvoice"], "55")
        XCTAssertEqual(manager.xListsStatus, "Created \"Local\" on X")
    }
    func testHandleXListActionResultCreateFetchMembersRemoveSetPinnedDelete() {
        let manager = TopicListsManager()
        manager.handleXListActionResult(["action": "createList", "ok": true, "list": ["xListId": "333", "name": "NewX", "description": "", "memberCount": 0, "isPrivate": true, "isPinned": false, "isOwnedByMe": true, "ownerHandle": "me"], "addedHandles": [], "memberUserIds": [:]])
        guard let list = manager.lists.first(where: { $0.xListId == "333" }) else { XCTFail("no list"); return }
        XCTAssertTrue(list.isSyncedToX)
        manager.loadingMembersListIDs.insert(list.id)
        manager.handleXListActionResult(["action": "fetchMembers", "ok": true, "listId": "333", "members": [["handle": "@GPUVoice", "userId": "77"], ["handle": "chipnews", "rest_id": "88"]]])
        XCTAssertEqual(manager.lists.first(where: { $0.xListId == "333" })?.handles, ["gpuvoice", "chipnews"])
        XCTAssertEqual(manager.lists.first(where: { $0.xListId == "333" })?.memberUserIds["gpuvoice"], "77")
        XCTAssertFalse(manager.loadingMembersListIDs.contains(list.id))
        let tokenBefore = manager.xHomeNeedsRefreshToken
        manager.handleXListActionResult(["action": "setPinned", "ok": true, "listId": "333", "pinned": true])
        XCTAssertTrue(manager.lists.first(where: { $0.xListId == "333" })?.isPinned ?? false)
        XCTAssertEqual(manager.xHomeNeedsRefreshToken, tokenBefore + 1)
        manager.handleXListActionResult(["action": "removeMember", "ok": true, "listId": "333", "handle": "gpuvoice"])
        XCTAssertNil(manager.lists.first(where: { $0.xListId == "333" })?.memberUserIds["gpuvoice"])
        manager.handleXListActionResult(["action": "deleteList", "ok": true, "listId": "333"])
        XCTAssertEqual(manager.xListsStatus, "Deleted list from X")
    }

    func testCreateListOnXDoubleTapLock() {
        let manager = TopicListsManager()
        manager.createListOnX(name: "Dup", handles: [])
        XCTAssertTrue(manager.isCreatingXList); XCTAssertEqual(manager.pendingXListActions.count, 1)
        manager.createListOnX(name: "Dup", handles: [])
        XCTAssertEqual(manager.pendingXListActions.count, 1)
        guard let req = manager.pendingXListActions.first else { return }
        manager.handleXListActionResult(["action": "createList", "requestId": req.id, "ok": false, "error": "boom"])
        XCTAssertFalse(manager.isCreatingXList); XCTAssertEqual(manager.creatingXListProgress, "")
    }
    func testCreateListPinErrorSetsNoticeAndUnpinned() {
        let manager = TopicListsManager()
        manager.handleXListActionResult(["action": "createList", "ok": true, "pinError": "You can only pin up to 5 Lists", "list": ["xListId": "777", "name": "PinnedFail", "description": "", "memberCount": 0, "isPrivate": true, "isPinned": false, "isOwnedByMe": true, "ownerHandle": "me"], "addedHandles": [], "memberUserIds": [:]])
        XCTAssertEqual(manager.lists.first(where: { $0.xListId == "777" })?.isPinned, false)
        XCTAssertEqual(manager.xListsNotice, "You can only pin up to 5 Lists")
        XCTAssertFalse(manager.isCreatingXList)
    }
    func testSetPinnedOnXRollsBackOnFailure() {
        let manager = TopicListsManager()
        var list = TopicFollowList(name: "PinMe", topic: "", handles: [], isPinned: false, xListId: "888")
        manager.lists.append(list)
        manager.setPinnedOnX(true, for: list.id)
        XCTAssertTrue(manager.lists.first(where: { $0.id == list.id })?.isPinned ?? false)
        XCTAssertTrue(manager.pinningListIDs.contains(list.id))
        guard let req = manager.pendingXListActions.last else { return }
        manager.handleXListActionResult(["action": "setPinned", "requestId": req.id, "ok": false, "listId": "888", "error": "You can only pin up to 5 Lists"])
        XCTAssertFalse(manager.lists.first(where: { $0.id == list.id })?.isPinned ?? true)
        XCTAssertFalse(manager.pinningListIDs.contains(list.id))
        XCTAssertEqual(manager.xListsError, "You can only pin up to 5 Lists")
    }
    func testAddHandlesBulkOnXAndResult() {
        let manager = TopicListsManager()
        var list = TopicFollowList(name: "Bulk", topic: "", handles: ["alice"], xListId: "999", memberUserIds: ["alice": "10"])
        manager.lists.append(list)
        manager.addHandlesBulkOnX(["alice", "bob", "carol"], to: list.id)
        XCTAssertEqual(manager.pendingXListActions.count, 1)
        XCTAssertEqual(manager.pendingXListActions.first?.action, "addMembersBulk")
        XCTAssertTrue(manager.mutatingMemberListIDs.contains(list.id))
        manager.handleXListActionResult(["action": "addMembersBulk", "ok": true, "listId": "999", "addedHandles": ["bob", "carol"], "memberUserIds": ["bob": "20", "carol": "30"], "failedHandles": ["dave"]])
        let updated = manager.lists.first(where: { $0.id == list.id })
        XCTAssertEqual(updated?.handles, ["alice", "bob", "carol"])
        XCTAssertEqual(updated?.memberUserIds["bob"], "20"); XCTAssertEqual(updated?.memberUserIds["carol"], "30")
        XCTAssertEqual(updated?.memberCount, 3)
        XCTAssertFalse(manager.mutatingMemberListIDs.contains(list.id))
        XCTAssertEqual(manager.xListsStatus, "Added 2 to Bulk on X")
        XCTAssertTrue(manager.xListsNotice?.contains("dave") ?? false)
    }
    func testFormatFollowerCount() {
        XCTAssertEqual(TopicListsManager.formatFollowerCount(0), "0")
        XCTAssertEqual(TopicListsManager.formatFollowerCount(999), "999")
        XCTAssertEqual(TopicListsManager.formatFollowerCount(1000), "1K")
        XCTAssertEqual(TopicListsManager.formatFollowerCount(1500), "1.5K")
        XCTAssertEqual(TopicListsManager.formatFollowerCount(1_000_000), "1M")
        XCTAssertEqual(TopicListsManager.formatFollowerCount(2_500_000), "2.5M")
    }

    func testFilterListParserMatchesSubdomainsAndExcludesProtectedDomains() {
        let text = """
        ||doubleclick.net^
        ||x.com^
        ||twitter.com^
        *.ads.example.com
        0.0.0.0 tracker.example.net
        """
        let parsed = FilterListParser.parse(text: text, kind: .adblock)
        XCTAssertTrue(parsed.blockedDomains.contains("doubleclick.net"))
        XCTAssertTrue(parsed.blockedDomains.contains("ads.example.com"))
        XCTAssertTrue(parsed.blockedDomains.contains("tracker.example.net"))
        XCTAssertFalse(parsed.blockedDomains.contains("x.com"))
        XCTAssertFalse(parsed.blockedDomains.contains("twitter.com"))
        XCTAssertTrue(FilterListParser.isProtected("x.com"))
        XCTAssertTrue(FilterListParser.isProtected("sub.x.com"))
        XCTAssertTrue(FilterListParser.isProtected("twitter.com"))
        XCTAssertFalse(FilterListParser.isProtected("doubleclick.net"))

        let escaped = "doubleclick.net".replacingOccurrences(of: ".", with: "\\.")
        let pattern = "^https?://([^:/]+\\.)*\(escaped)[:/?#]"
        XCTAssertNotNil(try? NSRegularExpression(pattern: pattern, options: []))
        let regex = try! NSRegularExpression(pattern: pattern, options: [])
        func matches(_ url: String) -> Bool {
            regex.firstMatch(in: url, options: [], range: NSRange(url.startIndex..., in: url)) != nil
        }
        XCTAssertTrue(matches("https://a.b.doubleclick.net/ad"))
        XCTAssertTrue(matches("https://doubleclick.net/ad"))
        XCTAssertFalse(matches("https://x.com/home"))
        XCTAssertFalse(matches("https://twitter.com/home"))
    }
}

@MainActor
final class VideoDownloaderSecurityTests: BaseIsolatedTestCase {
    func testAllowedHostsOnlyVideoTwimg() {
        XCTAssertTrue(VideoDownloader.isAllowedHost("video.twimg.com"))
        XCTAssertTrue(VideoDownloader.isAllowedHost("cdn.video.twimg.com"))
        XCTAssertFalse(VideoDownloader.isAllowedHost("pbs.twimg.com"))
        XCTAssertFalse(VideoDownloader.isAllowedHost("evil.com"))
        XCTAssertFalse(VideoDownloader.isAllowedHost("169.254.169.254"))
        XCTAssertFalse(VideoDownloader.isAllowedHost(nil))
        XCTAssertFalse(VideoDownloader.isAllowedHost(""))
    }

    func testDownloadRejectsNonHTTPS() async {
        let downloader = VideoDownloader()
        await downloader.downloadAndSave(urlString: "http://video.twimg.com/v.mp4", tweetId: "1", handle: "example", label: "HD", saveToPhotos: false)
        XCTAssertTrue(downloader.toastIsError)
        XCTAssertTrue(downloader.toastMessage?.contains("only https") ?? false)
    }

    func testDownloadRejectsSSRFHosts() async {
        let downloader = VideoDownloader()
        await downloader.downloadAndSave(urlString: "http://169.254.169.254/latest/meta-data/", tweetId: "1", handle: "example", label: "HD", saveToPhotos: false)
        XCTAssertTrue(downloader.toastIsError)
        await downloader.downloadAndSave(urlString: "https://evil.com/v.mp4", tweetId: "1", handle: "example", label: "HD", saveToPhotos: false)
        XCTAssertTrue(downloader.toastIsError)
        XCTAssertTrue(downloader.toastMessage?.contains("only https") ?? false)
    }

    func testDownloadRejectsHLSPlaylist() async {
        let downloader = VideoDownloader()
        await downloader.downloadAndSave(urlString: "https://video.twimg.com/amplify_video/1/playlist.m3u8", tweetId: "1", handle: "example", label: "HD", saveToPhotos: false)
        XCTAssertTrue(downloader.toastIsError)
        XCTAssertTrue(downloader.toastMessage?.contains("Live/HLS") ?? false)
    }

    func testSanitizedTweetIDRemovesPathTraversal() {
        let cleaned = VideoDownloader.sanitized("../../etc/passwd")
        XCTAssertFalse(cleaned.contains("/"))
        XCTAssertFalse(cleaned.contains(".."))
        XCTAssertFalse(cleaned.hasPrefix("."))
        XCTAssertEqual(VideoDownloader.sanitized(""), "video")
    }
}