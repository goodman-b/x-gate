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

@MainActor
final class TelemetryAndSettingsTests: XCTestCase {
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
}

@MainActor
final class AIBrainAndCuratorTests: XCTestCase {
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

    func testCuratorOffAndFleetJudgeUseLocalEngine() async {
        for engine in [AIEngineMode.off, .fleetJudge] {
            let curator = FeedCurator()
            await curator.curate(tweets: curatorTweets(), settings: curatorSettings(engine: engine))
            XCTAssertEqual(curator.activeEngineLabel, "Local", "engine \(engine) must stay local")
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
        XCTAssertEqual(curator.activeEngineLabel, "Local")
        XCTAssertFalse(curator.sections.isEmpty)
        XCTAssertTrue(curator.statusMessage.contains("BYO curation failed"))
    }
}

@MainActor
final class TopicListsAndFilterListsTests: XCTestCase {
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
final class VideoDownloaderSecurityTests: XCTestCase {
    func testAllowedHostsOnlyVideoTwimg() {
        XCTAssertTrue(VideoDownloader.isAllowedHost("video.twimg.com"))
        XCTAssertTrue(VideoDownloader.isAllowedHost("cdn.video.twimg.com"))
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