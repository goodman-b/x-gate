import Foundation
import Combine
import Security

enum VideoQualityPreference: String, CaseIterable, Identifiable, Codable {
    case highest = "highest"
    case hd1080 = "hd1080"
    case hd720 = "hd720"
    case sd480 = "sd480"
    case auto = "auto"

    var id: String { rawValue }
    var shortLabel: String {
        switch self {
        case .highest: return "Max"
        case .hd1080: return "1080p"
        case .hd720: return "720p"
        case .sd480: return "480p"
        case .auto: return "Auto"
        }
    }
    var displayName: String {
        switch self {
        case .highest: return "Highest Available (1080p/4K)"
        case .hd1080: return "1080p HD"
        case .hd720: return "720p"
        case .sd480: return "480p"
        case .auto: return "Auto (Adaptive HLS)"
        }
    }
    var detail: String {
        switch self {
        case .highest: return "Pins top-bitrate MP4 for sharpest playback"
        case .hd1080: return "Caps playback at 1080p MP4"
        case .hd720: return "Balanced quality & cellular data"
        case .sd480: return "Data saver MP4"
        case .auto: return "X default adaptive bitrate streaming"
        }
    }
}

enum FilterPreset: String, CaseIterable, Identifiable {
    case balanced, strict, purist, bypass

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .balanced: return "Balanced"
        case .strict: return "Strict"
        case .purist: return "Purist"
        case .bypass: return "Bypass"
        }
    }

    @MainActor func apply(to settings: FilterSettings) {
        switch self {
        case .balanced:
            settings.enabled = true
            settings.stripAds = true
            settings.stripClutter = true
            settings.stripTelemetry = true
            settings.cleanLinks = true
            settings.hideReposts = false
            settings.hideQuotes = false
            settings.hideReplies = false
            settings.hideBlueCheckReplies = false
            settings.hideParodyAccounts = true
            settings.hideVanityMetrics = false
            settings.hideGrokAndPremium = true
            settings.heuristicSlopEnabled = true
            settings.heuristicSlopThreshold = 60
            settings.slopAction = .collapse
            settings.aiEngine = .auto
        case .strict:
            settings.enabled = true
            settings.stripAds = true
            settings.stripClutter = true
            settings.stripTelemetry = true
            settings.cleanLinks = true
            settings.hideReposts = true
            settings.hideQuotes = false
            settings.hideReplies = false
            settings.hideBlueCheckReplies = true
            settings.hideParodyAccounts = true
            settings.hideVanityMetrics = true
            settings.hideGrokAndPremium = true
            settings.heuristicSlopEnabled = true
            settings.heuristicSlopThreshold = 45
            settings.slopAction = .collapse
            settings.aiEngine = .auto
        case .purist:
            settings.enabled = true
            settings.stripAds = true
            settings.stripClutter = true
            settings.stripTelemetry = true
            settings.cleanLinks = true
            settings.hideReposts = true
            settings.hideQuotes = true
            settings.hideReplies = true
            settings.hideBlueCheckReplies = true
            settings.hideParodyAccounts = true
            settings.hideVanityMetrics = true
            settings.hideGrokAndPremium = true
            settings.heuristicSlopEnabled = true
            settings.heuristicSlopThreshold = 30
            settings.slopAction = .hide
            settings.aiEngine = .auto
        case .bypass:
            settings.enabled = false
            settings.heuristicSlopEnabled = false
            settings.aiEngine = .off
        }
    }
}

enum SlopAction: String, CaseIterable, Identifiable, Codable {
    case collapse, hide

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .collapse: return "Collapse"
        case .hide: return "Hard Strip"
        }
    }
}

enum AIEngineMode: String, CaseIterable, Identifiable, Codable {
    case auto, fleetJudge, appleIntelligence, byoOpenAI, off

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .auto: return "Auto"
        case .fleetJudge: return "Fleet Judge"
        case .appleIntelligence: return "Apple Intelligence"
        case .byoOpenAI: return "BYO Model"
        case .off: return "Heuristic Only"
        }
    }
    var detail: String {
        switch self {
        case .auto: return "Apple Intelligence (On-Device) · Custom Judge/BYO if configured"
        case .fleetJudge: return "Uses your configured custom judge endpoint."
        case .appleIntelligence: return "On-device, zero API keys, 100% private."
        case .byoOpenAI: return "Uses your OpenAI-compatible model and API key."
        case .off: return "Heuristic only."
        }
    }
}

enum JudgeProviderPreset: String, CaseIterable, Identifiable, Codable {
    case jevCloud = "jev_cloud"
    case custom = "custom"

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .jevCloud: return "JEV Cloud"
        case .custom: return "Local / Self-Hosted"
        }
    }
    var defaultURL: String {
        switch self {
        case .jevCloud: return "https://api.typesafe.ai/v1/systemone"
        case .custom: return ""
        }
    }
    var defaultModel: String {
        switch self {
        case .jevCloud: return "jev-latest"
        case .custom: return "judge"
        }
    }
    var needsAPIKey: Bool {
        switch self {
        case .jevCloud: return true
        case .custom: return false
        }
    }
}

enum BYOProviderPreset: String, CaseIterable, Identifiable, Codable {
    case openai, anthropic, gemini, local

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .openai: return "OpenAI"
        case .anthropic: return "Anthropic"
        case .gemini: return "Gemini"
        case .local: return "Local / Custom"
        }
    }
    var baseURL: String {
        switch self {
        case .openai: return "https://api.openai.com/v1"
        case .anthropic: return "https://api.anthropic.com/v1"
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta/openai"
        case .local: return "http://localhost:11434/v1"
        }
    }
    var defaultModel: String {
        switch self {
        case .openai: return "gpt-4.1-mini"
        case .anthropic: return "claude-3-5-haiku-latest"
        case .gemini: return "gemini-2.5-flash"
        case .local: return "llama3.2"
        }
    }
}

enum MuteRuleKind: String, CaseIterable, Codable {
    case word, phrase, regex, author
}

enum MuteRuleScope: String, CaseIterable, Codable {
    case text, author
}

struct MuteRule: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var pattern: String
    var kind: MuteRuleKind
    var scope: MuteRuleScope
    var expiresAtMs: Int64?
    var enabled: Bool = true
}

struct BlockedEvent: Identifiable {
    let id = UUID()
    let timestamp = Date()
    let tweetId: String
    let category: String
    let reason: String
    let handle: String
    let snippet: String
    let score: Double?
    var surface: String = "unknown"

    // Compatibility with the original v1 settings sheet and web-view bridge.
    var entryId: String { tweetId }
    var date: Date { timestamp }
}

struct ActivePostContext: Identifiable, Equatable, Codable, Sendable {
    let id: String
    let handle: String
    let text: String
    let url: String
    var videoUrl: String? = nil
    var videoLabel: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, handle, text, url, videoUrl, videoLabel
    }

    init(id: String, handle: String, text: String, url: String, videoUrl: String? = nil, videoLabel: String? = nil) {
        self.id = id
        self.handle = handle
        self.text = text
        self.url = url
        self.videoUrl = videoUrl
        self.videoLabel = videoLabel
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        handle = try container.decode(String.self, forKey: .handle)
        text = try container.decode(String.self, forKey: .text)
        url = try container.decode(String.self, forKey: .url)
        videoUrl = try container.decodeIfPresent(String.self, forKey: .videoUrl)
        videoLabel = try container.decodeIfPresent(String.self, forKey: .videoLabel)
    }
}

struct OrganicTweet: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let handle: String
    let displayName: String
    let bio: String
    let text: String
    let isBlue: Bool
    let isReply: Bool
    let isRepost: Bool
    let isQuote: Bool
    let hasMedia: Bool
    let hasCommunityNote: Bool
    let likes: Int
    let views: Int
    let createdAt: String
    let url: String
    var surface: String = "unknown"
    var followers: Int? = nil
}

extension OrganicTweet {
    enum CodingKeys: String, CodingKey {
        case id, handle, displayName, bio, text
        case isBlue, isReply, isRepost, isQuote, hasMedia, hasCommunityNote
        case likes, views, createdAt, url, surface, followers
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        handle = try container.decode(String.self, forKey: .handle)
        displayName = try container.decode(String.self, forKey: .displayName)
        bio = try container.decode(String.self, forKey: .bio)
        text = try container.decode(String.self, forKey: .text)
        isBlue = try container.decode(Bool.self, forKey: .isBlue)
        isReply = try container.decode(Bool.self, forKey: .isReply)
        isRepost = try container.decode(Bool.self, forKey: .isRepost)
        isQuote = try container.decode(Bool.self, forKey: .isQuote)
        hasMedia = try container.decode(Bool.self, forKey: .hasMedia)
        hasCommunityNote = try container.decode(Bool.self, forKey: .hasCommunityNote)
        likes = try container.decode(Int.self, forKey: .likes)
        views = try container.decode(Int.self, forKey: .views)
        createdAt = try container.decode(String.self, forKey: .createdAt)
        url = try container.decode(String.self, forKey: .url)
        surface = try container.decodeIfPresent(String.self, forKey: .surface) ?? "unknown"
        followers = try container.decodeIfPresent(Int.self, forKey: .followers)
    }
}

struct SlopVerdict: Codable, Hashable, Sendable {
    let id: String
    let isSlop: Bool
    let score: Double
    let reason: String
    let source: String
    let action: String
}

enum KeychainStore {
    private static let service = "local.xgate"

    private static func query(for key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
    }

    @discardableResult
    static func save(key: String, value: String) -> Bool {
        let query = query(for: key)
        let data = Data(value.utf8)
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        if status == errSecSuccess {
            let attributes = [kSecValueData as String: data]
            return SecItemUpdate(query as CFDictionary, attributes as CFDictionary) == errSecSuccess
        }
        guard status == errSecItemNotFound else { return false }
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let addStatus = SecItemAdd(item as CFDictionary, nil)
        if addStatus == errSecSuccess { return true }
        if addStatus == errSecDuplicateItem {
            let attributes = [kSecValueData as String: data]
            return SecItemUpdate(query as CFDictionary, attributes as CFDictionary) == errSecSuccess
        }
        return false
    }

    static func load(key: String) -> String {
        var query = query(for: key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let value = String(data: data, encoding: .utf8) else { return "" }
        return value
    }

    @discardableResult
    static func delete(key: String) -> Bool {
        let status = SecItemDelete(query(for: key) as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}

@MainActor
final class FilterSettings: ObservableObject {
    @Published var enabled: Bool = true { didSet { defaults.set(enabled, forKey: "enabled"); bumpConfigRevision() } }
    @Published var stripAds: Bool = true { didSet { defaults.set(stripAds, forKey: "stripAds"); bumpConfigRevision() } }
    @Published var stripClutter: Bool = true { didSet { defaults.set(stripClutter, forKey: "stripClutter"); bumpConfigRevision() } }
    @Published var stripTelemetry: Bool = true { didSet { defaults.set(stripTelemetry, forKey: "stripTelemetry"); bumpConfigRevision() } }
    @Published var cleanLinks: Bool = true { didSet { defaults.set(cleanLinks, forKey: "cleanLinks"); bumpConfigRevision() } }
    @Published var defaultFollowing: Bool = false { didSet { defaults.set(defaultFollowing, forKey: "defaultFollowing"); bumpConfigRevision() } }
    @Published var chronologicalFollowing: Bool = true { didSet { defaults.set(chronologicalFollowing, forKey: "chronologicalFollowing"); bumpConfigRevision() } }
    @Published var hideReposts: Bool = false { didSet { defaults.set(hideReposts, forKey: "hideReposts"); bumpConfigRevision() } }
    @Published var hideQuotes: Bool = false { didSet { defaults.set(hideQuotes, forKey: "hideQuotes"); bumpConfigRevision() } }
    @Published var hideReplies: Bool = false { didSet { defaults.set(hideReplies, forKey: "hideReplies"); bumpConfigRevision() } }
    @Published var hideBlueCheckReplies: Bool = false { didSet { defaults.set(hideBlueCheckReplies, forKey: "hideBlueCheckReplies"); bumpConfigRevision() } }
    @Published var hideParodyAccounts: Bool = true { didSet { defaults.set(hideParodyAccounts, forKey: "hideParodyAccounts"); bumpConfigRevision() } }
    @Published var hideVanityMetrics: Bool = false { didSet { defaults.set(hideVanityMetrics, forKey: "hideVanityMetrics"); bumpConfigRevision() } }
    @Published var hideGrokAndPremium: Bool = true { didSet { defaults.set(hideGrokAndPremium, forKey: "hideGrokAndPremium"); bumpConfigRevision() } }
    @Published var heuristicSlopEnabled: Bool = true { didSet { defaults.set(heuristicSlopEnabled, forKey: "heuristicSlopEnabled"); bumpConfigRevision() } }
    @Published var heuristicSlopThreshold: Double = 60 { didSet { defaults.set(heuristicSlopThreshold, forKey: "heuristicSlopThreshold"); bumpConfigRevision() } }
    @Published var slopAction: SlopAction = .collapse { didSet { defaults.set(slopAction.rawValue, forKey: "slopAction"); bumpConfigRevision() } }
    @Published var mutedRules: [MuteRule] = [] {
        didSet {
            bumpConfigRevision()
            if let data = try? JSONEncoder().encode(mutedRules) {
                defaults.set(data, forKey: "mutedRules")
            }
        }
    }
    @Published var mutedKeywordsText: String = "" { didSet { defaults.set(mutedKeywordsText, forKey: "mutedKeywordsText"); bumpConfigRevision() } }
    @Published var mutedHandlesText: String = "" { didSet { defaults.set(mutedHandlesText, forKey: "mutedHandlesText"); bumpConfigRevision() } }
    @Published var vipHandlesText: String = "" { didSet { defaults.set(vipHandlesText, forKey: "vipHandlesText"); bumpConfigRevision() } }
    @Published var aiEngine: AIEngineMode = .auto { didSet { defaults.set(aiEngine.rawValue, forKey: "aiEngine"); bumpConfigRevision() } }
    @Published var fleetJudgeURL: String = "" { didSet { defaults.set(fleetJudgeURL, forKey: "fleetJudgeURL"); bumpConfigRevision() } }
    @Published var judgeProvider: JudgeProviderPreset = .custom { didSet { defaults.set(judgeProvider.rawValue, forKey: "judgeProvider"); bumpConfigRevision() } }
    @Published var judgeModel: String = "" { didSet { defaults.set(judgeModel, forKey: "judgeModel"); bumpConfigRevision() } }
    @Published var judgeAPIKey: String = "" { didSet { bumpConfigRevision(); guard !isLoading else { return }; if judgeAPIKey.isEmpty { KeychainStore.delete(key: "judgeAPIKey") } else { KeychainStore.save(key: "judgeAPIKey", value: judgeAPIKey) } } }
    @Published var byoProvider: BYOProviderPreset = .local { didSet { defaults.set(byoProvider.rawValue, forKey: "byoProvider"); bumpConfigRevision() } }
    @Published var byoBaseURL: String = "" { didSet { defaults.set(byoBaseURL, forKey: "byoBaseURL"); bumpConfigRevision() } }
    @Published var byoModel: String = "" { didSet { defaults.set(byoModel, forKey: "byoModel"); bumpConfigRevision() } }
    @Published var byoAPIKey: String = "" { didSet { bumpConfigRevision(); guard !isLoading else { return }; if byoAPIKey.isEmpty { KeychainStore.delete(key: "byoAPIKey") } else { KeychainStore.save(key: "byoAPIKey", value: byoAPIKey) } } }
    @Published var telemetryEnabled: Bool = true { didSet { defaults.set(telemetryEnabled, forKey: "telemetryEnabled"); bumpConfigRevision() } }
    @Published var telemetryIncludeSnippets: Bool = true { didSet { defaults.set(telemetryIncludeSnippets, forKey: "telemetryIncludeSnippets"); bumpConfigRevision() } }
    @Published var telemetryAutoSync: Bool = false { didSet { defaults.set(telemetryAutoSync, forKey: "telemetryAutoSync"); bumpConfigRevision() } }
    @Published var telemetryEndpointURL: String = "" { didSet { defaults.set(telemetryEndpointURL, forKey: "telemetryEndpointURL"); bumpConfigRevision() } }
    @Published var telemetryUser: String = "" { didSet { defaults.set(telemetryUser, forKey: "telemetryUser"); bumpConfigRevision() } }
    @Published var telemetrySecret: String = "" { didSet {
        bumpConfigRevision()
        guard !isLoading else { return }
        if telemetrySecret.isEmpty {
            KeychainStore.delete(key: "telemetrySecret")
        } else {
            KeychainStore.save(key: "telemetrySecret", value: telemetrySecret)
        }
    } }
    @Published var aiSlopPrompt: String = "Flag engagement bait, free-AI/giveaway spam, reply-for-DM funnels, fan/parody farms, crypto grift, and vague hypebait. Keep deep technical posts, engineering, hardware, and real news." { didSet { defaults.set(aiSlopPrompt, forKey: "aiSlopPrompt"); bumpConfigRevision() } }
    @Published var aiSlopThreshold: Double = 0.75 { didSet { defaults.set(aiSlopThreshold, forKey: "aiSlopThreshold"); bumpConfigRevision() } }
    @Published var curatorTopicsText: String = "AI & Infra, Tech & Hardware, Markets & News, Worth Reading" { didSet { defaults.set(curatorTopicsText, forKey: "curatorTopicsText"); bumpConfigRevision() } }
    @Published var hiddenTweetIds: [String] = [] { didSet { defaults.set(hiddenTweetIds, forKey: "xgate.hiddenTweetIds"); bumpConfigRevision() } }
    @Published var showInFeedQuickBlock: Bool = true { didSet { defaults.set(showInFeedQuickBlock, forKey: "xgate.showInFeedQuickBlock"); bumpConfigRevision() } }
    @Published var videoQuality: VideoQualityPreference = .auto { didSet { defaults.set(videoQuality.rawValue, forKey: "videoQuality"); bumpConfigRevision() } }
    @Published var showVideoDownloadButton: Bool = true { didSet { defaults.set(showVideoDownloadButton, forKey: "showVideoDownloadButton"); bumpConfigRevision() } }

    @Published var activePreset: FilterPreset? { didSet { bumpConfigRevision() } }
    @Published var adsBlocked = 0
    @Published var clutterBlocked = 0
    @Published var slopBlocked = 0
    @Published var aiSlopBlocked = 0
    @Published var trackersBlocked = 0
    @Published var lifetimeTotalBlocked: Int = 0 {
        didSet {
            guard !isLoading else { return }
            scheduleDeferredLifetimeFlush()
        }
    }
    @Published var recentEvents: [BlockedEvent] = []
    @Published var feedBuffer: [OrganicTweet] = []

    // Monotonic config revision: bumped only by filter/JS config didSets
    // (not counters, recentEvents, or feedBuffer). Deliberately not
    // @Published so bumps do not trigger extra SwiftUI redraws.
    var configRevision: Int = 0
    private var lifetimeFlushWorkItem: DispatchWorkItem?

    private let defaults = UserDefaults.standard
    private var isLoading: Bool = false

    init() {
        isLoading = true
        defer { isLoading = false }
        enabled = defaults.object(forKey: "enabled") as? Bool ?? true
        stripAds = defaults.object(forKey: "stripAds") as? Bool ?? true
        stripClutter = defaults.object(forKey: "stripClutter") as? Bool ?? true
        stripTelemetry = defaults.object(forKey: "stripTelemetry") as? Bool ?? true
        cleanLinks = defaults.object(forKey: "cleanLinks") as? Bool ?? true
        defaultFollowing = defaults.object(forKey: "defaultFollowing") as? Bool ?? false
        chronologicalFollowing = defaults.object(forKey: "chronologicalFollowing") as? Bool ?? true
        hideReposts = defaults.object(forKey: "hideReposts") as? Bool ?? false
        hideQuotes = defaults.object(forKey: "hideQuotes") as? Bool ?? false
        hideReplies = defaults.object(forKey: "hideReplies") as? Bool ?? false
        hideBlueCheckReplies = defaults.object(forKey: "hideBlueCheckReplies") as? Bool ?? false
        hideParodyAccounts = defaults.object(forKey: "hideParodyAccounts") as? Bool ?? true
        hideVanityMetrics = defaults.object(forKey: "hideVanityMetrics") as? Bool ?? false
        hideGrokAndPremium = defaults.object(forKey: "hideGrokAndPremium") as? Bool ?? true
        heuristicSlopEnabled = defaults.object(forKey: "heuristicSlopEnabled") as? Bool ?? true
        if defaults.object(forKey: "heuristicSlopThreshold") != nil {
            heuristicSlopThreshold = defaults.double(forKey: "heuristicSlopThreshold")
        }
        if let raw = defaults.string(forKey: "slopAction") {
            slopAction = SlopAction(rawValue: raw) ?? .collapse
        }
        if let data = defaults.data(forKey: "mutedRules"),
           let rules = try? JSONDecoder().decode([MuteRule].self, from: data) {
            mutedRules = rules
        }
        mutedKeywordsText = defaults.string(forKey: "mutedKeywordsText") ?? ""
        mutedHandlesText = defaults.string(forKey: "mutedHandlesText") ?? ""
        vipHandlesText = defaults.string(forKey: "vipHandlesText") ?? ""
        if let raw = defaults.string(forKey: "aiEngine") {
            aiEngine = AIEngineMode(rawValue: raw) ?? .auto
        }
        fleetJudgeURL = defaults.string(forKey: "fleetJudgeURL") ?? ""
        if let raw = defaults.string(forKey: "judgeProvider"), let preset = JudgeProviderPreset(rawValue: raw) {
            judgeProvider = preset
        } else if fleetJudgeURL.contains("typesafe.ai") {
            judgeProvider = .jevCloud
        } else if !fleetJudgeURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            judgeProvider = .custom
        }
        judgeModel = defaults.string(forKey: "judgeModel") ?? ""
        judgeAPIKey = KeychainStore.load(key: "judgeAPIKey")
        if let raw = defaults.string(forKey: "byoProvider") {
            byoProvider = BYOProviderPreset(rawValue: raw) ?? .local
        }
        byoBaseURL = defaults.string(forKey: "byoBaseURL") ?? ""
        byoModel = defaults.string(forKey: "byoModel") ?? ""
        byoAPIKey = KeychainStore.load(key: "byoAPIKey")
        telemetryEnabled = defaults.object(forKey: "telemetryEnabled") as? Bool ?? true
        telemetryIncludeSnippets = defaults.object(forKey: "telemetryIncludeSnippets") as? Bool ?? true
        telemetryAutoSync = defaults.object(forKey: "telemetryAutoSync") as? Bool ?? false
        telemetryEndpointURL = defaults.string(forKey: "telemetryEndpointURL") ?? ""
        telemetryUser = defaults.string(forKey: "telemetryUser") ?? ""
        telemetrySecret = KeychainStore.load(key: "telemetrySecret")
        aiSlopPrompt = defaults.string(forKey: "aiSlopPrompt") ?? "Flag engagement bait, free-AI/giveaway spam, reply-for-DM funnels, fan/parody farms, crypto grift, and vague hypebait. Keep deep technical posts, engineering, hardware, and real news."
        if defaults.object(forKey: "aiSlopThreshold") != nil {
            aiSlopThreshold = defaults.double(forKey: "aiSlopThreshold")
        }
        curatorTopicsText = defaults.string(forKey: "curatorTopicsText") ?? "AI & Infra, Tech & Hardware, Markets & News, Worth Reading"
        hiddenTweetIds = Array((defaults.stringArray(forKey: "xgate.hiddenTweetIds") ?? []).prefix(500))
        showInFeedQuickBlock = defaults.object(forKey: "xgate.showInFeedQuickBlock") as? Bool ?? true
        if let raw = defaults.string(forKey: "videoQuality") {
            videoQuality = VideoQualityPreference(rawValue: raw) ?? .auto
        }
        showVideoDownloadButton = defaults.object(forKey: "showVideoDownloadButton") as? Bool ?? true
        lifetimeTotalBlocked = defaults.integer(forKey: "lifetimeTotalBlocked")
    }

    private func bumpConfigRevision() {
        guard !isLoading else { return }
        configRevision += 1
    }

    private func scheduleDeferredLifetimeFlush() {
        lifetimeFlushWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.flushDeferredCounters()
        }
        lifetimeFlushWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
    }

    /// Immediately persists `lifetimeTotalBlocked`, cancelling any
    /// pending 5-second debounced flush scheduled by its didSet.
    func flushDeferredCounters() {
        lifetimeFlushWorkItem?.cancel()
        lifetimeFlushWorkItem = nil
        defaults.set(lifetimeTotalBlocked, forKey: "lifetimeTotalBlocked")
    }

    var totalBlocked: Int {
        adsBlocked + clutterBlocked + slopBlocked + aiSlopBlocked + trackersBlocked
    }

    var vipHandleSet: Set<String> {
        Set(Self.splitList(vipHandlesText).map(Self.normalizedHandle))
    }

    func applyPreset(_ preset: FilterPreset) {
        preset.apply(to: self)
        activePreset = preset
    }

    var effectiveJudgeURL: String {
        var raw = fleetJudgeURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty {
            if judgeProvider == .jevCloud, !judgeAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return JudgeProviderPreset.jevCloud.defaultURL
            }
            return ""
        }
        while raw.hasSuffix("/") { raw.removeLast() }
        guard let components = URLComponents(string: raw),
              let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty else { return raw }
        if raw.hasSuffix("/v1/systemone") { return raw }
        if raw.hasSuffix("/v1") { return raw + "/systemone" }
        return raw + "/v1/systemone"
    }

    var effectiveJudgeModel: String {
        let trimmed = judgeModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        if judgeProvider == .jevCloud || effectiveJudgeURL.contains("typesafe.ai") { return "jev-latest" }
        return "judge"
    }

    var isJudgeConfigured: Bool {
        guard !effectiveJudgeURL.isEmpty,
              let url = URL(string: effectiveJudgeURL),
              url.scheme == "http" || url.scheme == "https",
              let host = url.host, !host.isEmpty else { return false }
        return judgeProvider != .jevCloud || !judgeAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func applyJudgePreset(_ preset: JudgeProviderPreset) {
        judgeProvider = preset
        fleetJudgeURL = preset.defaultURL
        judgeModel = preset.defaultModel
    }

    func applyBYOPreset(_ preset: BYOProviderPreset) {
        byoProvider = preset
        byoBaseURL = preset.baseURL
        byoModel = preset.defaultModel
    }

    func hideTweet(id: String, handle: String, snippet: String) {
        guard !id.isEmpty else { return }
        if !hiddenTweetIds.contains(id) {
            hiddenTweetIds.insert(id, at: 0)
        }
        if hiddenTweetIds.count > 500 {
            hiddenTweetIds = Array(hiddenTweetIds.prefix(500))
        }
        record(category: "slop", count: 1, reason: "hidden-post", handle: handle, snippet: snippet, tweetId: id)
    }

    func clearHiddenTweets() {
        hiddenTweetIds = []
    }

    func appendSlopTasteHint(_ hint: String) {
        let cleaned = hint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, !aiSlopPrompt.contains(cleaned) else { return }
        let prompt = aiSlopPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        aiSlopPrompt = prompt.isEmpty ? cleaned : "\(prompt); \(cleaned)"
    }

    func record(category: String, count: Int, reason: String, handle: String, snippet: String, tweetId: String = "", score: Double? = nil, surface: String = "unknown") {
        guard count > 0 else { return }
        switch category.lowercased() {
        case "ad", "ads": adsBlocked += count
        case "clutter": clutterBlocked += count
        case "ai_slop", "ai-slop": aiSlopBlocked += count
        case "telemetry", "tracker", "trackers": trackersBlocked += count
        default: slopBlocked += count
        }
        lifetimeTotalBlocked += count
        let event = BlockedEvent(tweetId: tweetId, category: category, reason: reason,
                                 handle: handle, snippet: snippet, score: score, surface: surface)
        recentEvents.insert(event, at: 0)
        if recentEvents.count > 60 {
            recentEvents = Array(recentEvents.prefix(60))
        }
    }

    // Keeps the existing WKScriptMessageHandler source-compatible with v2.
    func record(_ events: [[String: Any]]) {
        for event in events {
            let reason = event["reason"] as? String ?? "slop"
            let category: String
            switch reason.lowercased() {
            case "ad", "ads": category = "ad"
            case "clutter": category = "clutter"
            case "ai_slop", "ai-slop": category = "ai_slop"
            case "telemetry", "tracker", "trackers": category = "telemetry"
            default: category = "slop"
            }
            record(category: category,
                   count: event["count"] as? Int ?? 1,
                   reason: reason,
                   handle: event["handle"] as? String ?? "",
                   snippet: event["snippet"] as? String ?? "",
                   tweetId: event["tweetId"] as? String ?? event["entryId"] as? String ?? "",
                   score: event["score"] as? Double,
                   surface: event["surface"] as? String ?? "unknown")
        }
    }

    func ingestOrganicTweets(_ tweets: [OrganicTweet]) {
        guard !tweets.isEmpty else { return }
        // O(n): drop existing entries for any incoming id in one pass,
        // then dedupe incoming by last occurrence (reversed scan) so
        // duplicates within the batch also keep the latest copy.
        let incomingIDs = Set(tweets.map(\.id))
        feedBuffer.removeAll { incomingIDs.contains($0.id) }
        var seen = Set<String>()
        var deduped: [OrganicTweet] = []
        deduped.reserveCapacity(tweets.count)
        for tweet in tweets.reversed() where seen.insert(tweet.id).inserted {
            deduped.append(tweet)
        }
        feedBuffer.append(contentsOf: deduped.reversed())
        if feedBuffer.count > 150 {
            feedBuffer = Array(feedBuffer.suffix(150))
        }
    }

    func allowAuthor(_ handle: String) {
        let normalized = Self.normalizedHandle(handle)
        guard !normalized.isEmpty else { return }
        var vip = Self.splitList(vipHandlesText).map(Self.normalizedHandle)
        if !vip.contains(normalized) { vip.append(normalized) }
        vipHandlesText = vip.filter { !$0.isEmpty }.joined(separator: ", ")
        mutedHandlesText = Self.splitList(mutedHandlesText)
            .filter { Self.normalizedHandle($0) != normalized }
            .joined(separator: ", ")
        mutedRules.removeAll {
            $0.kind == .author && Self.normalizedHandle($0.pattern) == normalized
        }
    }

    func muteAuthor(_ handle: String, expiresInHours: Int? = nil) {
        let normalized = Self.normalizedHandle(handle)
        guard !normalized.isEmpty else { return }
        mutedRules.removeAll {
            $0.kind == .author && Self.normalizedHandle($0.pattern) == normalized
        }
        let expiry = expiresInHours.map {
            Int64((Date().addingTimeInterval(TimeInterval($0 * 3600)).timeIntervalSince1970 * 1000).rounded())
        }
        mutedRules.append(MuteRule(pattern: normalized, kind: .author, scope: .author,
                                   expiresAtMs: expiry, enabled: true))
    }

    func addVIP(_ handle: String) {
        let normalized = Self.normalizedHandle(handle)
        guard !normalized.isEmpty, !vipHandleSet.contains(normalized) else { return }
        var vip = Self.splitList(vipHandlesText).map(Self.normalizedHandle).filter { !$0.isEmpty }
        vip.append(normalized)
        vipHandlesText = vip.joined(separator: ", ")
    }

    func addRule(_ rule: MuteRule) {
        if let index = mutedRules.firstIndex(where: { $0.id == rule.id }) {
            mutedRules[index] = rule
        } else {
            mutedRules.append(rule)
        }
    }

    func removeRule(id: UUID) {
        mutedRules.removeAll { $0.id == id }
    }

    func clearStats() {
        adsBlocked = 0
        clutterBlocked = 0
        slopBlocked = 0
        aiSlopBlocked = 0
        trackersBlocked = 0
        recentEvents.removeAll()
    }

    func jsConfigJSON(extraBlockedURLs: [String] = [], extraCosmeticCSS: [String] = [], extraMutedHandles: [String] = [], extraMutedKeywords: [String] = [], pinnedLists: [[String: String]] = []) -> String {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let rules = mutedRules.filter {
            $0.enabled && ($0.expiresAtMs.map { $0 > nowMs } ?? true)
        }.map { rule -> [String: Any] in
            var value: [String: Any] = [
                "id": rule.id.uuidString,
                "pattern": rule.pattern,
                "kind": rule.kind.rawValue,
                "scope": rule.scope.rawValue,
                "enabled": rule.enabled
            ]
            if let expiresAtMs = rule.expiresAtMs { value["expiresAtMs"] = expiresAtMs }
            return value
        }
        let object: [String: Any] = [
            "enabled": enabled,
            "stripAds": stripAds,
            "stripClutter": stripClutter,
            "stripTelemetry": stripTelemetry,
            "cleanLinks": cleanLinks,
            "defaultFollowing": defaultFollowing,
            "chronologicalFollowing": chronologicalFollowing,
            "hideReposts": hideReposts,
            "hideQuotes": hideQuotes,
            "hideReplies": hideReplies,
            "hideBlueCheckReplies": hideBlueCheckReplies,
            "hideBlueCheckSlop": hideBlueCheckReplies,
            "hideParodyAccounts": hideParodyAccounts,
            "hideVanityMetrics": hideVanityMetrics,
            "hideGrokAndPremium": hideGrokAndPremium,
            "heuristicSlopEnabled": heuristicSlopEnabled,
            "heuristicSlopThreshold": heuristicSlopThreshold,
            "slopAction": slopAction.rawValue,
            "mutedKeywords": Self.splitList(mutedKeywordsText),
            "mutedHandles": Self.splitList(mutedHandlesText),
            "vipHandles": Array(vipHandleSet),
            "mutedRules": rules,
            "aiEngine": aiEngine.rawValue,
            "aiSlopThreshold": aiSlopThreshold,
            "extraBlockedURLs": extraBlockedURLs,
            "extraCosmeticCSS": extraCosmeticCSS,
            "extraMutedHandles": extraMutedHandles,
            "extraMutedKeywords": extraMutedKeywords,
            "hiddenTweetIds": hiddenTweetIds,
            "showInFeedQuickBlock": showInFeedQuickBlock,
            "videoQuality": videoQuality.rawValue,
            "showVideoDownloadButton": showVideoDownloadButton,
            "pinnedLists": pinnedLists
        ]
        return Self.jsonString(object)
    }

    func exportConfigJSON() -> String {
        let rules = mutedRules.map { rule -> [String: Any] in
            var value: [String: Any] = [
                "id": rule.id.uuidString,
                "pattern": rule.pattern,
                "kind": rule.kind.rawValue,
                "scope": rule.scope.rawValue,
                "enabled": rule.enabled
            ]
            if let expiresAtMs = rule.expiresAtMs { value["expiresAtMs"] = expiresAtMs }
            return value
        }
        let object: [String: Any] = [
            "version": 2,
            "enabled": enabled,
            "stripAds": stripAds,
            "stripClutter": stripClutter,
            "stripTelemetry": stripTelemetry,
            "cleanLinks": cleanLinks,
            "defaultFollowing": defaultFollowing,
            "chronologicalFollowing": chronologicalFollowing,
            "hideReposts": hideReposts,
            "hideQuotes": hideQuotes,
            "hideReplies": hideReplies,
            "hideBlueCheckReplies": hideBlueCheckReplies,
            "hideParodyAccounts": hideParodyAccounts,
            "hideVanityMetrics": hideVanityMetrics,
            "hideGrokAndPremium": hideGrokAndPremium,
            "heuristicSlopEnabled": heuristicSlopEnabled,
            "heuristicSlopThreshold": heuristicSlopThreshold,
            "slopAction": slopAction.rawValue,
            "mutedRules": rules,
            "mutedKeywordsText": mutedKeywordsText,
            "mutedHandlesText": mutedHandlesText,
            "vipHandlesText": vipHandlesText,
            "aiEngine": aiEngine.rawValue,
            "fleetJudgeURL": fleetJudgeURL,
            "judgeProvider": judgeProvider.rawValue,
            "judgeModel": judgeModel,
            "byoProvider": byoProvider.rawValue,
            "byoBaseURL": byoBaseURL,
            "byoModel": byoModel,
            "telemetryEnabled": telemetryEnabled,
            "telemetryIncludeSnippets": telemetryIncludeSnippets,
            "telemetryAutoSync": telemetryAutoSync,
            "telemetryEndpointURL": telemetryEndpointURL,
            "telemetryUser": telemetryUser,
            "aiSlopPrompt": aiSlopPrompt,
            "aiSlopThreshold": aiSlopThreshold,
            "curatorTopicsText": curatorTopicsText,
            "videoQuality": videoQuality.rawValue,
            "showVideoDownloadButton": showVideoDownloadButton
        ]
        return Self.jsonString(object)
    }

    func importConfigJSON(_ raw: String) -> Bool {
        guard let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return false
        }
        // Validate version if present (export format is 2; accept 1...2).
        if let rawVersion = object["version"] {
            guard let v = rawVersion as? NSNumber, v.intValue >= 1, v.intValue <= 2 else { return false }
        }
        // Reject non-http(s) URLs for URL fields (empty = clear, allowed).
        for key in ["fleetJudgeURL", "byoBaseURL", "telemetryEndpointURL"] {
            if let value = object[key] as? String, !value.isEmpty {
                guard let comps = URLComponents(string: value), let scheme = comps.scheme?.lowercased(), (scheme == "http" || scheme == "https"), let host = comps.host, !host.isEmpty else { return false }
            }
        }
        var imported = false

        func importBool(_ key: String, _ assign: (Bool) -> Void) {
            if let value = object[key] as? Bool {
                assign(value)
                imported = true
            }
        }
        func importString(_ key: String, _ assign: (String) -> Void) {
            if let value = object[key] as? String {
                assign(value)
                imported = true
            }
        }
        func importDouble(_ key: String, _ assign: (Double) -> Void) {
            if let value = object[key] as? NSNumber {
                assign(value.doubleValue)
                imported = true
            } else if let value = object[key] as? Double {
                assign(value)
                imported = true
            }
        }

        importBool("enabled") { enabled = $0 }
        importBool("stripAds") { stripAds = $0 }
        importBool("stripClutter") { stripClutter = $0 }
        importBool("stripTelemetry") { stripTelemetry = $0 }
        importBool("cleanLinks") { cleanLinks = $0 }
        importBool("defaultFollowing") { defaultFollowing = $0 }
        importBool("chronologicalFollowing") { chronologicalFollowing = $0 }
        importBool("hideReposts") { hideReposts = $0 }
        importBool("hideQuotes") { hideQuotes = $0 }
        importBool("hideReplies") { hideReplies = $0 }
        importBool("hideBlueCheckReplies") { hideBlueCheckReplies = $0 }
        importBool("hideParodyAccounts") { hideParodyAccounts = $0 }
        importBool("hideVanityMetrics") { hideVanityMetrics = $0 }
        importBool("hideGrokAndPremium") { hideGrokAndPremium = $0 }
        importBool("heuristicSlopEnabled") { heuristicSlopEnabled = $0 }
        importDouble("heuristicSlopThreshold") { heuristicSlopThreshold = min(100, max(0, $0)) }
        importDouble("aiSlopThreshold") { aiSlopThreshold = min(1, max(0, $0)) }
        importString("mutedKeywordsText") { mutedKeywordsText = $0 }
        importString("mutedHandlesText") { mutedHandlesText = $0 }
        importString("vipHandlesText") { vipHandlesText = $0 }
        importString("fleetJudgeURL") { fleetJudgeURL = $0 }
        importString("judgeModel") { judgeModel = $0 }
        if let value = object["judgeProvider"] as? String, let preset = JudgeProviderPreset(rawValue: value) {
            judgeProvider = preset
            imported = true
        }
        importString("byoBaseURL") { byoBaseURL = $0 }
        importString("byoModel") { byoModel = $0 }
        importBool("telemetryEnabled") { telemetryEnabled = $0 }
        importBool("telemetryIncludeSnippets") { telemetryIncludeSnippets = $0 }
        importBool("telemetryAutoSync") { telemetryAutoSync = $0 }
        importString("telemetryEndpointURL") { telemetryEndpointURL = $0 }
        importString("telemetryUser") { telemetryUser = $0 }
        importString("aiSlopPrompt") { aiSlopPrompt = $0 }
        importString("curatorTopicsText") { curatorTopicsText = $0 }
        importBool("showVideoDownloadButton") { showVideoDownloadButton = $0 }
        if let value = object["slopAction"] as? String, let action = SlopAction(rawValue: value) {
            slopAction = action
            imported = true
        }
        if let value = object["aiEngine"] as? String, let engine = AIEngineMode(rawValue: value) {
            aiEngine = engine
            imported = true
        }
        if let value = object["videoQuality"] as? String, let quality = VideoQualityPreference(rawValue: value) {
            videoQuality = quality
            imported = true
        }
        if let value = object["byoProvider"] as? String, let provider = BYOProviderPreset(rawValue: value) {
            byoProvider = provider
            imported = true
        }
        if let rawRules = object["mutedRules"] as? [Any] {
            var rules: [MuteRule] = []
            var valid = true
            for item in rawRules {
                guard let dictionary = item as? [String: Any],
                      let ruleData = try? JSONSerialization.data(withJSONObject: dictionary),
                      let rule = try? JSONDecoder().decode(MuteRule.self, from: ruleData) else {
                    valid = false
                    break
                }
                rules.append(rule)
            }
            if valid {
                mutedRules = rules
                imported = true
            }
        }
        return imported
    }

    private static func splitList(_ text: String) -> [String] {
        text.components(separatedBy: CharacterSet(charactersIn: ",\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func normalizedHandle(_ handle: String) -> String {
        handle.trimmingCharacters(in: .whitespacesAndNewlines)
            .drop(while: { $0 == "@" })
            .lowercased()
    }

    private static func jsonString(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else {
            return "{}"
        }
        return String(data: data, encoding: .utf8) ?? "{}"
    }
}
