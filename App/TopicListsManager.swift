import Foundation
import Combine
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct TopicFollowList: Identifiable, Codable, Hashable, Sendable {
    var id: String = UUID().uuidString
    var name: String
    var topic: String
    var handles: [String]
    var createdAt: Date = Date()
    var isPinned: Bool = true
    var xListId: String? = nil
    var descriptionText: String = ""
    var isPrivate: Bool = true
    var memberCount: Int = 0
    var isOwnedByMe: Bool = true
    var ownerHandle: String = ""
    var memberUserIds: [String: String] = [:]

    var isSyncedToX: Bool { !(xListId ?? "").isEmpty }
    var xListURL: URL? { guard let id = xListId, !id.isEmpty else { return nil }; return URL(string: "https://x.com/i/lists/\(id)") }
    var displayMemberCount: Int { max(handles.count, memberCount) }

    init(id: String = UUID().uuidString, name: String, topic: String, handles: [String] = [], createdAt: Date = Date(), isPinned: Bool = true, xListId: String? = nil, descriptionText: String = "", isPrivate: Bool = true, memberCount: Int = 0, isOwnedByMe: Bool = true, ownerHandle: String = "", memberUserIds: [String: String] = [:]) {
        self.id = id
        self.name = name
        self.topic = topic
        self.handles = Self.normalize(handles)
        self.createdAt = createdAt
        self.isPinned = isPinned
        self.xListId = xListId
        self.descriptionText = descriptionText
        self.isPrivate = isPrivate
        self.memberCount = memberCount
        self.isOwnedByMe = isOwnedByMe
        self.ownerHandle = ownerHandle
        self.memberUserIds = memberUserIds
    }

    static func isValidHandle(_ h: String) -> Bool {
        guard (1...15).contains(h.count) else { return false }
        return h.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }
    }

    static func normalize(_ handles: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in handles {
            let handle = normalize(raw)
            guard isValidHandle(handle), seen.insert(handle).inserted else { continue }
            result.append(handle)
        }
        return result
    }

    static func normalize(_ handle: String) -> String {
        handle.trimmingCharacters(in: .whitespacesAndNewlines)
            .drop(while: { $0 == "@" }).lowercased()
    }

    enum CodingKeys: String, CodingKey {
        case id, name, topic, handles, createdAt, isPinned, xListId, descriptionText, isPrivate, memberCount, isOwnedByMe, ownerHandle, memberUserIds
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try container.decode(String.self, forKey: .name)
        topic = try container.decode(String.self, forKey: .topic)
        handles = Self.normalize(try container.decodeIfPresent([String].self, forKey: .handles) ?? [])
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        isPinned = try container.decodeIfPresent(Bool.self, forKey: .isPinned) ?? true
        xListId = try container.decodeIfPresent(String.self, forKey: .xListId)
        descriptionText = try container.decodeIfPresent(String.self, forKey: .descriptionText) ?? ""
        isPrivate = try container.decodeIfPresent(Bool.self, forKey: .isPrivate) ?? true
        memberCount = try container.decodeIfPresent(Int.self, forKey: .memberCount) ?? 0
        isOwnedByMe = try container.decodeIfPresent(Bool.self, forKey: .isOwnedByMe) ?? true
        ownerHandle = try container.decodeIfPresent(String.self, forKey: .ownerHandle) ?? ""
        memberUserIds = try container.decodeIfPresent([String: String].self, forKey: .memberUserIds) ?? [:]
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(topic, forKey: .topic)
        try container.encode(handles, forKey: .handles)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(isPinned, forKey: .isPinned)
        try container.encodeIfPresent(xListId, forKey: .xListId)
        try container.encode(descriptionText, forKey: .descriptionText)
        try container.encode(isPrivate, forKey: .isPrivate)
        try container.encode(memberCount, forKey: .memberCount)
        try container.encode(isOwnedByMe, forKey: .isOwnedByMe)
        try container.encode(ownerHandle, forKey: .ownerHandle)
        try container.encode(memberUserIds, forKey: .memberUserIds)
    }
}

struct AccountSuggestion: Identifiable, Hashable, Sendable {
    var id: String { handle }
    let handle: String
    let displayName: String
    let bio: String
    let sampleText: String
    let sampleURL: String
    let organicCount: Int
    let matchedTerms: [String]
    let signalScore: Double
}


struct TopicSearchRequest: Equatable, Sendable {
    let id: String
    let query: String
    let products: [String]
    let count: Int
    var isNativeFeed: Bool = false
    var listId: String? = nil
}

struct XListActionRequest: Equatable, Sendable { let id: String; let action: String; let payloadJSON: String }

struct DiscoveredAccount: Identifiable, Hashable, Sendable {
    var id: String { handle }
    let handle: String
    let displayName: String
    let bio: String
    let followers: Int
    let verified: Bool
    let sampleTweets: [NativeFeedTweet]
    let whyFollow: String
    let score: Double
}

struct NativeFeedTweet: Identifiable, Hashable, Sendable {
    let id: String
    let handle: String
    let displayName: String
    let bio: String
    let text: String
    let likes: Int
    let retweets: Int
    let views: Int
    let createdAt: String
    let url: String
    let videoUrl: String?
    let videoLabel: String?
}

private struct SearchUserPayload: Decodable {
    let handle: String?
    let name: String?
    let bio: String?
    let followers: Int?
    let verified: Bool?
    let source: String?
    let sampleTweets: [SearchTweetPayload]?
}
private struct SearchTweetPayload: Decodable {
    let id: String?
    let handle: String?
    let name: String?
    let bio: String?
    let followers: Int?
    let text: String?
    let likes: Int?
    let retweets: Int?
    let views: Int?
    let createdAt: String?
    let url: String?
    let videoUrl: String?
    let videoResolution: String?
    enum CodingKeys: String, CodingKey { case id, handle, name, bio, followers, text, likes, retweets, views, createdAt, url, videoUrl, videoResolution }
}

@MainActor
final class TopicListsManager: ObservableObject {
    @Published var lists: [TopicFollowList] = [] {
        didSet { persist() }
    }
    @Published var suggestions: [AccountSuggestion] = []
    @Published var lastDiscoveryTopic: String = ""
    @Published var discoverTopic: String = ""
    @Published var pendingSearchRequest: TopicSearchRequest?
    @Published var isSearchingTopic: Bool = false
    @Published var searchError: String?
    @Published var discoveredAccounts: [DiscoveredAccount] = []
    @Published var nativeFeedTweets: [NativeFeedTweet] = []
    @Published var isLoadingNativeFeed: Bool = false
    @Published var nativeFeedError: String?
    @Published var cachedFeedsByListID: [String: [NativeFeedTweet]] = [:]
    @Published var pendingXListActions: [XListActionRequest] = []
    @Published var isSyncingXLists: Bool = false
    @Published var lastXListsSyncAt: Date? = nil
    @Published var xListsStatus: String? = nil
    @Published var xListsError: String? = nil
    @Published var xHomeNeedsRefreshToken: Int = 0
    @Published var loadingMembersListIDs: Set<String> = []
    @Published var isCreatingXList: Bool = false
    @Published var creatingXListProgress: String = ""
    @Published var pinningListIDs: Set<String> = []
    @Published var mutatingMemberListIDs: Set<String> = []
    @Published var xListsNotice: String? = nil
    private var pushLocalListByRequestId: [String: String] = [:]
    private var pendingMembersListByRequestId: [String: String] = [:]
    private var pendingBulkAddListByRequestId: [String: String] = [:]
    private var createWatchdogTask: Task<Void, Never>?
    private var creatingRequestId: String? = nil
    private var creatingRequestedPin: Bool = true
    private var pendingPinRollback: [String: (listId: String, previousPinned: Bool)] = [:]
    private var pendingAddRollback: [String: (listId: String, handle: String)] = [:]
    private var pendingRemoveRollback: [String: (listId: String, handle: String, userId: String?)] = [:]

    var pinnedXLists: [TopicFollowList] { lists.filter { $0.isSyncedToX && $0.isPinned } }
    var unpinnedXLists: [TopicFollowList] { lists.filter { $0.isSyncedToX && !$0.isPinned } }
    var localDraftLists: [TopicFollowList] { lists.filter { !$0.isSyncedToX } }
    var pinnedLists: [TopicFollowList] { lists.filter(\.isPinned) }
    var localOnlyPinnedLists: [TopicFollowList] { lists.filter { $0.isPinned && !$0.isSyncedToX } }

    func setPinned(_ pinned: Bool, for id: String) {
        guard let index = lists.firstIndex(where: { $0.id == id }) else { return }
        lists[index].isPinned = pinned
    }

    func tweets(for listId: String) -> [NativeFeedTweet] {
        if let cached = cachedFeedsByListID[listId] { return cached }
        if lastNativeFeedListId == listId { return nativeFeedTweets }
        return []
    }

    private var searchTimeoutTask: Task<Void, Never>?
    private var activeRequestId: String?
    private var lastNativeFeedListId: String?
    private var lastSearchSettings: FilterSettings?
    private var fallbackTweets: [OrganicTweet] = []

    private let defaults = UserDefaults.standard
    private let storageKey = "xgate.topicFollowLists"

    init() {
        guard let data = defaults.data(forKey: storageKey) else { return }
        if let decoded = try? JSONDecoder().decode([TopicFollowList].self, from: data) {
            lists = decoded
            return
        }
        // Resilient fallback: decode element-by-element so one corrupt
        // entry never wipes all saved lists.
        if let array = try? JSONSerialization.jsonObject(with: data) as? [Any] {
            var recovered: [TopicFollowList] = []
            for element in array {
                guard let elementData = try? JSONSerialization.data(withJSONObject: element),
                      let list = try? JSONDecoder().decode(TopicFollowList.self, from: elementData) else { continue }
                recovered.append(list)
            }
            lists = recovered
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(lists) {
            defaults.set(data, forKey: storageKey)
        }
    }

    // MARK: - URLs

    func searchURLForTopic(_ topic: String) -> URL? {
        let trimmed = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var components = URLComponents(string: "https://x.com/search")
        components?.queryItems = [
            URLQueryItem(name: "q", value: trimmed),
            URLQueryItem(name: "f", value: "top")
        ]
        return components?.url
    }

    func liveFeedURL(for list: TopicFollowList) -> URL? {
        if let url = list.xListURL { return url }
        let handles = Array(TopicFollowList.normalize(list.handles).prefix(15))
        guard !handles.isEmpty else { return nil }
        let query = "(" + handles.map { "from:\($0)" }.joined(separator: " OR ") + ")"
        var components = URLComponents(string: "https://x.com/search")
        components?.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "f", value: "live")
        ]
        return components?.url
    }

    func profileURL(for handle: String) -> URL? {
        let clean = TopicFollowList.normalize(handle)
        guard TopicFollowList.isValidHandle(clean) else { return nil }
        var components = URLComponents(string: "https://x.com/")
        components?.path = "/" + clean
        return components?.url
    }

    // MARK: - Discovery

    func discoverAccounts(for topic: String, from tweets: [OrganicTweet], blockedEvents: [BlockedEvent], mutedHandles: [String]) {
        let trimmedTopic = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        lastDiscoveryTopic = trimmedTopic
        discoverTopic = trimmedTopic
        let keywords = Self.topicKeywords(for: trimmedTopic)
        let slopCategories: Set<String> = ["slop", "ai_slop", "ad"]
        var slopHandles = Set<String>()
        for event in blockedEvents where slopCategories.contains(event.category.lowercased()) {
            let handle = TopicFollowList.normalize(event.handle)
            if !handle.isEmpty { slopHandles.insert(handle) }
        }
        for handle in mutedHandles {
            let normalized = TopicFollowList.normalize(handle)
            if !normalized.isEmpty { slopHandles.insert(normalized) }
        }

        var seenTweetIDs: Set<String> = []
        var grouped: [String: [OrganicTweet]] = [:]
        for tweet in tweets {
            guard seenTweetIDs.insert(tweet.id).inserted,
                  !tweet.isRepost, !tweet.isQuote, !tweet.hasCommunityNote else { continue }
            let handle = TopicFollowList.normalize(tweet.handle)
            guard TopicFollowList.isValidHandle(handle), !slopHandles.contains(handle) else { continue }
            grouped[handle, default: []].append(tweet)
        }

        var ranked: [AccountSuggestion] = []
        for (handle, authorTweets) in grouped {
            // Prefer the most-liked, then longest, sample post.
            let sample = authorTweets.sorted {
                if $0.likes != $1.likes { return $0.likes > $1.likes }
                return $0.text.count > $1.text.count
            }.first!
            var matched = Set<String>()
            var engagement = 0.0
            var depth = 0.0
            var meaningfulCount = 0
            for tweet in authorTweets {
                let haystack = [tweet.text, tweet.displayName, tweet.bio, tweet.handle].joined(separator: " ").lowercased()
                for keyword in keywords where Self.containsKeyword(keyword, in: haystack) {
                    matched.insert(keyword)
                }
                engagement += min(8.0, log10(Double(max(tweet.likes, 0)) + 1))
                let length = tweet.text.trimmingCharacters(in: .whitespacesAndNewlines).count
                if length >= 25 { meaningfulCount += 1; depth += min(Double(length), 300) / 300 }
            }
            let postBonus = min(Double(authorTweets.count), 5) * 0.5
            let meanEngagement = authorTweets.isEmpty ? 0 : engagement / Double(authorTweets.count)
            let depthScore = authorTweets.isEmpty ? 0 : depth / Double(authorTweets.count)
            let score = Double(matched.count) * 5 + meanEngagement + postBonus + depthScore * 2
                + (meaningfulCount > 0 ? 1 : 0)
            ranked.append(AccountSuggestion(
                handle: handle,
                displayName: sample.displayName,
                bio: sample.bio,
                sampleText: sample.text,
                sampleURL: sample.url,
                organicCount: authorTweets.count,
                matchedTerms: matched.sorted(),
                signalScore: score
            ))
        }

        // If a topic was given, prioritize authors matching at least one keyword.
        if !trimmedTopic.isEmpty, !keywords.isEmpty {
            let matching = ranked.filter { !$0.matchedTerms.isEmpty }
            if !matching.isEmpty { ranked = matching }
            // Otherwise keep all clean high-signal authors (matchedTerms empty).
        }
        suggestions = Array(ranked.sorted {
            if $0.signalScore != $1.signalScore { return $0.signalScore > $1.signalScore }
            if $0.organicCount != $1.organicCount { return $0.organicCount > $1.organicCount }
            return $0.handle < $1.handle
        }.prefix(15))
    }


    // MARK: - Background GraphQL search bus

    func discoverTopicLive(query: String, settings: FilterSettings, fallback: [OrganicTweet] = []) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        discoverTopic = q; lastDiscoveryTopic = q; lastSearchSettings = settings; fallbackTweets = fallback
        let req = TopicSearchRequest(id: UUID().uuidString, query: q, products: ["Top", "People"], count: 25)
        activeRequestId = req.id
        searchTimeoutTask?.cancel()
        isLoadingNativeFeed = false
        pendingSearchRequest = req; isSearchingTopic = true; searchError = nil
        scheduleSearchTimeout(for: req, settings: settings)
    }

    func loadNativeFeed(for list: TopicFollowList) {
        let handles = Array(TopicFollowList.normalize(list.handles).prefix(15))
        guard !handles.isEmpty else { nativeFeedError = "Add at least one @handle to this list first."; return }
        let query = "(" + handles.map { "from:\($0)" }.joined(separator: " OR ") + ")"
        let req = TopicSearchRequest(id: UUID().uuidString, query: query, products: ["Latest"], count: 30, isNativeFeed: true, listId: list.id)
        activeRequestId = req.id
        searchTimeoutTask?.cancel()
        isSearchingTopic = false
        lastNativeFeedListId = list.id
        pendingSearchRequest = req; isLoadingNativeFeed = true; nativeFeedError = nil; nativeFeedTweets = []
        scheduleSearchTimeout(for: req, settings: nil)
    }

    private func scheduleSearchTimeout(for req: TopicSearchRequest, settings: FilterSettings?) {
        searchTimeoutTask?.cancel()
        searchTimeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(25))
            guard !Task.isCancelled, let self, self.pendingSearchRequest?.id == req.id else { return }
            if req.isNativeFeed {
                self.isLoadingNativeFeed = false
                self.nativeFeedError = "Sign in to x.com to search live X accounts"
            } else {
                self.isSearchingTopic = false
                self.searchError = "Sign in to x.com to search live X accounts"
                // Local buffer fallback: only show keyword matches, never unrelated Home accounts.
                if !self.fallbackTweets.isEmpty {
                    self.discoverAccounts(for: req.query, from: self.fallbackTweets, blockedEvents: [], mutedHandles: [])
                    self.discoveredAccounts = self.suggestions.compactMap { sug in
                        guard !sug.matchedTerms.isEmpty else { return nil }
                        return DiscoveredAccount(handle: sug.handle, displayName: sug.displayName, bio: sug.bio, followers: 0, verified: false, sampleTweets: [], whyFollow: "Active on \(req.query) in your collected feed (\(sug.matchedTerms.joined(separator: ", "))).", score: sug.signalScore)
                    }
                }
            }
            self.pendingSearchRequest = nil
        }
    }

    func handleSearchResult(_ body: [String: Any]) {
        guard let requestId = body["requestId"] as? String, let req = pendingSearchRequest, req.id == requestId else { return }
        searchTimeoutTask?.cancel()
        pendingSearchRequest = nil
        let ok = body["ok"] as? Bool ?? false
        let status = body["status"] as? Int ?? 0
        let error = body["error"] as? String
        guard ok, status == 0 || (200..<300).contains(status) else {
            let message: String
            if status != 0, let error, !error.isEmpty { message = "X Search HTTP \(status): \(error)" }
            else if status != 0 { message = "X Search HTTP \(status)" }
            else { message = error ?? "Search failed. Sign in to x.com to search live X accounts." }
            if req.isNativeFeed { isLoadingNativeFeed = false; nativeFeedError = message }
            else { isSearchingTopic = false; searchError = message }
            logDiscover(decision: "discover_err", reason: message, query: req.query)
            return
        }
        let users = decodeArray(SearchUserPayload.self, from: body["users"])
        let tweets = decodeArray(SearchTweetPayload.self, from: body["tweets"])
        let feedTweets = tweets.compactMap { Self.nativeTweet(from: $0) }
        if req.isNativeFeed {
            isLoadingNativeFeed = false; nativeFeedTweets = feedTweets; if let listId = req.listId { cachedFeedsByListID[listId] = feedTweets; lastNativeFeedListId = listId }; nativeFeedError = feedTweets.isEmpty ? "No recent posts from these accounts." : nil
            logDiscover(decision: feedTweets.isEmpty ? "discover_err" : "discover_ok", reason: "native feed: \(feedTweets.count) posts", query: req.query)
            return
        }
        isSearchingTopic = false
        // Merge tweet authors not present as People users.
        var byHandle: [String: SearchUserPayload] = [:]
        for u in users { if let h = u.handle, !h.isEmpty { byHandle[TopicFollowList.normalize(h)] = u } }
        for t in tweets { let h = TopicFollowList.normalize(t.handle ?? ""); if !h.isEmpty, byHandle[h] == nil { byHandle[h] = SearchUserPayload(handle: t.handle, name: t.name, bio: t.bio, followers: t.followers, verified: nil, source: nil, sampleTweets: [t]) } }
        let keywords = Self.topicKeywords(for: req.query)
        var candidates: [DiscoveredAccount] = []
        for (handle, u) in byHandle {
            guard TopicFollowList.isValidHandle(handle) else { continue }
            let samples = (u.sampleTweets ?? []).compactMap { Self.nativeTweet(from: $0) } + feedTweets.filter { TopicFollowList.normalize($0.handle) == handle }.prefix(3)
            let hay = ([u.name ?? "", u.bio ?? "", handle] + samples.map(\.text)).joined(separator: " ").lowercased()
            let matched = keywords.filter { Self.containsKeyword($0, in: hay) }
            let isPeople = u.source?.lowercased() == "people"
            // Keep X's own People candidates even without a literal keyword hit;
            // only unrelated (non-People, unmatched) buffer filler is dropped.
            guard !keywords.isEmpty ? (!matched.isEmpty || isPeople) : true else { continue }
            let score = Double(matched.count) * 5 + min(3.0, log10(Double(max(u.followers ?? 0, 0)) + 1)) + min(2.0, Double(samples.count)) + (isPeople ? 0.5 : 0)
            candidates.append(DiscoveredAccount(handle: handle, displayName: u.name ?? handle, bio: u.bio ?? "", followers: u.followers ?? 0, verified: u.verified ?? false, sampleTweets: Array(samples.prefix(3)), whyFollow: Self.heuristicWhy(handle: handle, matched: matched, bio: u.bio ?? "", query: req.query), score: score))
        }
        candidates.sort { $0.score != $1.score ? $0.score > $1.score : $0.handle < $1.handle }
        let top = Array(candidates.prefix(10))
        // Publish heuristic results immediately so the UI (and synchronous
        // callers/tests) see results without waiting for BYO ranking.
        discoveredAccounts = top
        suggestions = top.map { candidate in
            AccountSuggestion(handle: candidate.handle, displayName: candidate.displayName, bio: candidate.bio, sampleText: candidate.sampleTweets.first?.text ?? "", sampleURL: candidate.sampleTweets.first?.url ?? "", organicCount: candidate.sampleTweets.count, matchedTerms: keywords.filter { kw in Self.containsKeyword(kw, in: (candidate.bio + " " + candidate.displayName).lowercased()) }, signalScore: candidate.score)
        }
        if top.isEmpty { searchError = "No accounts matched “\(req.query)” — try adding a keyword, e.g. \"\(req.query) GPU\" or \"\(req.query) benchmarks\"." }
        logDiscover(decision: top.isEmpty ? "discover_err" : "discover_ok", reason: top.isEmpty ? searchError ?? "no accounts matched" : "\(top.count) accounts for \(req.query)", query: req.query)
        // BYO ranking is best-effort and async: refresh only if this
        // search is still the active one when it completes.
        if let settings = lastSearchSettings, Self.byoConfigured(settings) {
            let reqId = req.id
            Task { @MainActor [weak self] in
                guard let self else { return }
                let ranked = await self.awaitRankWithBYO(top, query: req.query, settings: settings)
                guard self.activeRequestId == reqId else { return }
                self.discoveredAccounts = ranked
                self.suggestions = ranked.map { candidate in
                    AccountSuggestion(handle: candidate.handle, displayName: candidate.displayName, bio: candidate.bio, sampleText: candidate.sampleTweets.first?.text ?? "", sampleURL: candidate.sampleTweets.first?.url ?? "", organicCount: candidate.sampleTweets.count, matchedTerms: keywords.filter { kw in Self.containsKeyword(kw, in: (candidate.bio + " " + candidate.displayName).lowercased()) }, signalScore: candidate.score)
                }
            }
        }
    }

    private func logDiscover(decision: String, reason: String, query: String) {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
        TelemetryStore.shared.log(TelemetryEvent(
            ts: formatter.string(from: Date()),
            device: TelemetryStore.deviceModelIdentifier(),
            app_version: build.map { "\(version) (\($0))" } ?? version,
            surface: "discover", tweet_id: "", handle: "",
            is_blue: 0, is_reply: 0, is_repost: 0, has_media: 0,
            snippet: "", decision: decision, engine: "discover",
            score: 0, reason: reason, latency_ms: 0
        ), settings: lastSearchSettings ?? FilterSettings())
    }

    private func logXListEvent(action: String, ok: Bool, detail: String) {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
        TelemetryStore.shared.log(TelemetryEvent(
            ts: formatter.string(from: Date()),
            device: TelemetryStore.deviceModelIdentifier(),
            app_version: build.map { "\(version) (\($0))" } ?? version,
            surface: "x_lists", tweet_id: "", handle: "",
            is_blue: 0, is_reply: 0, is_repost: 0, has_media: 0,
            snippet: "", decision: ok ? "x_list_ok" : "x_list_err", engine: "x_lists",
            score: 0, reason: "\(action): \(detail)", latency_ms: 0
        ), settings: lastSearchSettings ?? FilterSettings())
    }

    private static let trackedXListActions: Set<String> = ["fetchLists", "createList", "addMember", "addMembersBulk", "removeMember", "setPinned", "deleteList"]

    private func xListPinError(from body: [String: Any]) -> String {
        if let pe = str(body, ["pinError"]), !pe.isEmpty { return pe }
        if let d = body["list"] as? [String: Any], let pe = str(d, ["pinError"]), !pe.isEmpty { return pe }
        return ""
    }

    private func decodeArray<T: Decodable>(_ type: T.Type, from value: Any?) -> [T] {
        guard let array = value as? [Any], let data = try? JSONSerialization.data(withJSONObject: array) else { return [] }
        return (try? JSONDecoder().decode([T].self, from: data)) ?? []
    }

    private static func nativeTweet(from p: SearchTweetPayload) -> NativeFeedTweet? {
        guard let id = p.id, !id.isEmpty, let handle = p.handle, !handle.isEmpty else { return nil }
        let video = (p.videoUrl?.isEmpty == false) ? p.videoUrl : nil
        return NativeFeedTweet(id: id, handle: handle, displayName: p.name ?? handle, bio: p.bio ?? "", text: p.text ?? "", likes: p.likes ?? 0, retweets: p.retweets ?? 0, views: p.views ?? 0, createdAt: p.createdAt ?? "", url: p.url ?? "https://x.com/\(handle)/status/\(id)", videoUrl: video, videoLabel: p.videoResolution?.isEmpty == false ? p.videoResolution : nil)
    }

    private static func heuristicWhy(handle: String, matched: [String], bio: String, query: String) -> String {
        if !matched.isEmpty { return "Posts about \(matched.prefix(3).joined(separator: ", ")) — a genuine \(query) voice, not a generic feed account." }
        if !bio.isEmpty { return "Bio suggests real \(query) work: \(String(bio.prefix(80)))." }
        return "Active \(query) account worth a look — verify their recent posts before adding."
    }

    private static func byoConfigured(_ s: FilterSettings) -> Bool {
        !s.byoBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !s.byoModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func awaitRankWithBYO(_ candidates: [DiscoveredAccount], query: String, settings: FilterSettings) async -> [DiscoveredAccount] {
        // Best-effort BYO ranking; any failure keeps heuristic order + rationale.
        guard let url = Self.byoChatURL(base: settings.byoBaseURL, anthropic: settings.byoProvider == .anthropic) else { return candidates }
        let isAnthropic = settings.byoProvider == .anthropic
        let candidateDicts: [[String: Any]] = candidates.map { ["handle": $0.handle, "name": $0.displayName, "bio": String($0.bio.prefix(200)), "followers": $0.followers, "samples": $0.sampleTweets.prefix(2).map { String($0.text.prefix(200)) }] }
        let candidateJSON = (try? JSONSerialization.data(withJSONObject: ["topic": query, "candidates": candidateDicts])) .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        let payload: [String: Any] = [
            "model": settings.byoModel, "max_tokens": 1024, "temperature": 0,
            "messages": [["role": "system", "content": "Rank genuine experts/builders for the topic. Return only JSON rankings with handle and one-sentence why. Use only supplied handles."],
                         ["role": "user", "content": candidateJSON]]
        ]
        var bodyDict = payload
        if isAnthropic { bodyDict = ["model": settings.byoModel, "max_tokens": 1024, "temperature": 0, "system": "Rank genuine experts/builders. Return only JSON rankings with handle and one-sentence why.", "messages": [["role": "user", "content": candidateJSON]]] }
        guard let body = try? JSONSerialization.data(withJSONObject: bodyDict) else { return candidates }
        var req = URLRequest(url: url); req.httpMethod = "POST"; req.timeoutInterval = 10; req.setValue("application/json", forHTTPHeaderField: "Content-Type"); req.httpBody = body
        if isAnthropic { if !settings.byoAPIKey.isEmpty { req.setValue(settings.byoAPIKey, forHTTPHeaderField: "x-api-key") }; req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version") } else if !settings.byoAPIKey.isEmpty { req.setValue("Bearer \(settings.byoAPIKey)", forHTTPHeaderField: "Authorization") }
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return candidates }
            let content: String?
            if isAnthropic, let arr = json["content"] as? [[String: Any]] { content = arr.first(where: { $0["type"] as? String == "text" })?["text"] as? String }
            else if let choices = json["choices"] as? [[String: Any]], let msg = choices.first?["message"] as? [String: Any] { content = msg["content"] as? String }
            else { content = nil }
            guard let content, let start = content.firstIndex(of: "{"), let end = content.lastIndex(of: "}"), let parsed = try? JSONSerialization.jsonObject(with: Data(content[start...end].utf8)) as? [String: Any], let rankings = parsed["rankings"] as? [[String: Any]] else { return candidates }
            var byHandle: [String: String] = [:]; for r in rankings { if let h = r["handle"] as? String, let w = r["why"] as? String, !w.isEmpty { byHandle[TopicFollowList.normalize(h)] = w } }
            let ranked = candidates.filter { byHandle[TopicFollowList.normalize($0.handle)] != nil }.map { c -> DiscoveredAccount in var copy = c; copy = DiscoveredAccount(handle: c.handle, displayName: c.displayName, bio: c.bio, followers: c.followers, verified: c.verified, sampleTweets: c.sampleTweets, whyFollow: byHandle[TopicFollowList.normalize(c.handle)] ?? c.whyFollow, score: c.score); return copy }
            let rest = candidates.filter { byHandle[TopicFollowList.normalize($0.handle)] == nil }
            return Array((ranked + rest).prefix(10))
        } catch { return candidates }
    }

    private static func byoChatURL(base: String, anthropic: Bool) -> URL? {
        var b = base.trimmingCharacters(in: .whitespacesAndNewlines); while b.hasSuffix("/") { b.removeLast() }
        let suffix = anthropic ? "/messages" : "/chat/completions"
        if b.hasSuffix(suffix) { return URL(string: b) }
        if b.hasSuffix("/v1") || b.hasSuffix("/openai") { return URL(string: b + suffix) }
        return URL(string: b + "/v1" + suffix)
    }

    static func formatFollowerCount(_ n: Int) -> String {
        if n >= 1_000_000 { return String(format: "%.1fM", Double(n) / 1_000_000).replacingOccurrences(of: ".0", with: "") }
        if n >= 1_000 { return String(format: "%.1fK", Double(n) / 1_000).replacingOccurrences(of: ".0", with: "") }
        return "\(n)"
    }

    // MARK: - X Lists

    private func enqueueXListAction(_ action: String, payload: [String: Any]) -> XListActionRequest {
        let json = (try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        let req = XListActionRequest(id: UUID().uuidString, action: action, payloadJSON: json)
        pendingXListActions.append(req)
        return req
    }
    func consumePendingXListAction(id: String) { pendingXListActions.removeAll { $0.id == id } }
    func syncFromX() { guard !isSyncingXLists else { return }; isSyncingXLists = true; xListsError = nil; _ = enqueueXListAction("fetchLists", payload: [:]) }
    func loadMembersFromX(for list: TopicFollowList) { guard let xid = list.xListId, !xid.isEmpty else { return }; loadingMembersListIDs.insert(list.id); let req = enqueueXListAction("fetchMembers", payload: ["listId": xid]); pendingMembersListByRequestId[req.id] = list.id }
    func loadTimelineFromX(for list: TopicFollowList) {
        guard let xid = list.xListId, !xid.isEmpty else { loadNativeFeed(for: list); return }
        isLoadingNativeFeed = true; nativeFeedError = nil; lastNativeFeedListId = list.id
        _ = enqueueXListAction("fetchTimeline", payload: ["listId": xid, "count": 30])
    }
    func existingList(named name: String) -> TopicFollowList? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        return lists.first(where: { $0.isSyncedToX && $0.name.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(clean) == .orderedSame }) ?? lists.first(where: { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(clean) == .orderedSame })
    }
    func createListOnX(name: String, topic: String = "", description: String = "", handles: [String] = [], isPrivate: Bool = true, pin: Bool = true) {
        guard !isCreatingXList else { return }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return }
        isCreatingXList = true; isSyncingXLists = true; creatingXListProgress = "Creating \(cleanName) on X…"; xListsError = nil; xListsNotice = nil
        let req = enqueueXListAction("createList", payload: ["name": cleanName, "description": description.isEmpty ? topic : description, "isPrivate": isPrivate, "handles": TopicFollowList.normalize(handles), "pin": pin])
        creatingRequestId = req.id
        creatingRequestedPin = pin
        createWatchdogTask?.cancel()
        let reqId = req.id
        createWatchdogTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled, let self, self.creatingRequestId == reqId else { return }
            self.isCreatingXList = false; self.isSyncingXLists = false; self.creatingXListProgress = ""
            self.xListsError = "Timed out creating list on X — tap Sync from X to check."
        }
    }
    func pushLocalListToX(_ list: TopicFollowList) {
        creatingRequestedPin = list.isPinned
        let req = enqueueXListAction("createList", payload: ["name": list.name, "description": list.descriptionText.isEmpty ? list.topic : list.descriptionText, "isPrivate": list.isPrivate, "handles": TopicFollowList.normalize(list.handles), "pin": list.isPinned])
        pushLocalListByRequestId[req.id] = list.id
    }
    @discardableResult func addHandleOnX(_ handle: String, to listId: String) -> Bool {
        guard addHandle(handle, to: listId) else { return false }
        if let list = lists.first(where: { $0.id == listId }), let xid = list.xListId, !xid.isEmpty {
            let req = enqueueXListAction("addMember", payload: ["listId": xid, "handle": TopicFollowList.normalize(handle)])
            pendingAddRollback[req.id] = (listId: listId, handle: TopicFollowList.normalize(handle))
            mutatingMemberListIDs.insert(listId)
        }
        return true
    }
    func addHandlesBulkOnX(_ handles: [String], to listId: String) {
        guard let idx = lists.firstIndex(where: { $0.id == listId }) else { return }
        let existing = Set(lists[idx].handles)
        let newHandles = TopicFollowList.normalize(handles).filter { !existing.contains($0) }
        guard !newHandles.isEmpty, !mutatingMemberListIDs.contains(listId) else { return }
        if let xid = lists[idx].xListId, !xid.isEmpty {
            mutatingMemberListIDs.insert(listId)
            let req = enqueueXListAction("addMembersBulk", payload: ["listId": xid, "handles": newHandles])
            pendingBulkAddListByRequestId[req.id] = listId
        } else {
            newHandles.forEach { _ = addHandle($0, to: listId) }
        }
    }
    func removeHandleOnX(_ handle: String, from listId: String) {
        guard let list = lists.first(where: { $0.id == listId }) else { return }
        let normalized = TopicFollowList.normalize(handle)
        let userId = list.memberUserIds[normalized]
        removeHandle(handle, from: listId)
        if let xid = list.xListId, !xid.isEmpty { let req = enqueueXListAction("removeMember", payload: ["listId": xid, "handle": normalized, "userId": userId ?? ""]); pendingRemoveRollback[req.id] = (listId: listId, handle: normalized, userId: userId); mutatingMemberListIDs.insert(listId) }
    }
    func setPinnedOnX(_ pinned: Bool, for listId: String) {
        guard !pinningListIDs.contains(listId) else { return }
        let previousPinned = lists.first(where: { $0.id == listId })?.isPinned ?? pinned
        setPinned(pinned, for: listId)
        if let list = lists.first(where: { $0.id == listId }), let xid = list.xListId, !xid.isEmpty { let req = enqueueXListAction("setPinned", payload: ["listId": xid, "pinned": pinned]); pendingPinRollback[req.id] = (listId: listId, previousPinned: previousPinned); pinningListIDs.insert(listId) }
    }
    func deleteListOnX(id: String) {
        if let list = lists.first(where: { $0.id == id }), let xid = list.xListId, !xid.isEmpty { _ = enqueueXListAction("deleteList", payload: ["listId": xid]) }
        deleteList(id: id)
    }
    // Helpers for result parsing
    private func str(_ d: [String: Any], _ keys: [String]) -> String? { for k in keys { if let v = d[k] as? String, !v.isEmpty { return v }; if let n = d[k] as? NSNumber { return n.stringValue } }; return nil }
    private func boolVal(_ d: [String: Any], _ keys: [String], default def: Bool) -> Bool { for k in keys { if let b = d[k] as? Bool { return b }; if let n = d[k] as? NSNumber { return n.boolValue } }; return def }
    private func intVal(_ d: [String: Any], _ keys: [String], default def: Int = 0) -> Int { for k in keys { if let i = d[k] as? Int { return i }; if let n = d[k] as? NSNumber { return n.intValue } }; return def }
    private func applyXListDict(_ d: [String: Any], to list: inout TopicFollowList) {
        if let n = str(d, ["name"]) { list.name = n }
        if let desc = str(d, ["description", "descriptionText"]) { list.descriptionText = desc }
        if let xid = str(d, ["xListId", "listId", "id"]) { list.xListId = xid }
        list.memberCount = intVal(d, ["memberCount", "member_count"], default: list.memberCount)
        list.isPrivate = boolVal(d, ["isPrivate", "is_private", "private"], default: list.isPrivate)
        if d.keys.contains("isPinned") || d.keys.contains("pinned") { list.isPinned = boolVal(d, ["isPinned", "pinned"], default: list.isPinned) }
        list.isOwnedByMe = boolVal(d, ["isOwnedByMe", "is_owned_by_me", "ownedByMe"], default: list.isOwnedByMe)
        if let o = str(d, ["ownerHandle", "owner_handle", "owner"]) { list.ownerHandle = TopicFollowList.normalize(o) }
    }
    func handleXListActionResult(_ body: [String: Any]) {
        let action = str(body, ["action", "type"]) ?? ""
        let requestId = str(body, ["requestId", "id"]) ?? ""
        let ok = body["ok"] as? Bool ?? true
        if action == "createList" { createWatchdogTask?.cancel(); createWatchdogTask = nil }
        if action == "fetchLists" || action == "createList" { isSyncingXLists = false }
        if action == "createList" && (requestId.isEmpty || creatingRequestId == nil || creatingRequestId == requestId) { isCreatingXList = false; creatingXListProgress = ""; creatingRequestId = nil }
        if !ok {
            if let lid = pendingMembersListByRequestId.removeValue(forKey: requestId) { loadingMembersListIDs.remove(lid) }
            if let lid = pendingBulkAddListByRequestId.removeValue(forKey: requestId) { mutatingMemberListIDs.remove(lid) }
            if let xid = str(body, ["listId", "xListId"]), let l = lists.first(where: { $0.xListId == xid }) { loadingMembersListIDs.remove(l.id); mutatingMemberListIDs.remove(l.id) }
            xListsError = str(body, ["error"]) ?? "X Lists sync failed"
            if action == "setPinned", let rb = pendingPinRollback.removeValue(forKey: requestId) { setPinned(rb.previousPinned, for: rb.listId); pinningListIDs.remove(rb.listId) }
            if action == "addMember", let rb = pendingAddRollback.removeValue(forKey: requestId), let idx = lists.firstIndex(where: { $0.id == rb.listId }) { lists[idx].handles.removeAll { $0 == rb.handle }; lists[idx].memberUserIds.removeValue(forKey: rb.handle); mutatingMemberListIDs.remove(rb.listId) }
            if action == "removeMember", let rb = pendingRemoveRollback.removeValue(forKey: requestId), let idx = lists.firstIndex(where: { $0.id == rb.listId }) { if !lists[idx].handles.contains(rb.handle) { lists[idx].handles.append(rb.handle) }; if let uid = rb.userId, !uid.isEmpty { lists[idx].memberUserIds[rb.handle] = uid }; mutatingMemberListIDs.remove(rb.listId) }
            if action == "addMembersBulk", let xid = str(body, ["listId", "xListId"]), let l = lists.first(where: { $0.xListId == xid }) { mutatingMemberListIDs.remove(l.id) }
            if action == "fetchMembers", let xid = str(body, ["listId", "xListId"]) { if let l = lists.first(where: { $0.xListId == xid }) { loadingMembersListIDs.remove(l.id) } }
            if action == "fetchTimeline" { isLoadingNativeFeed = false }
            if Self.trackedXListActions.contains(action) {
                var detail = str(body, ["error"]) ?? "X Lists sync failed"
                let pinError = xListPinError(from: body)
                if !pinError.isEmpty { detail += " pinError: \(pinError)" }
                logXListEvent(action: action, ok: false, detail: detail)
            }
            return
        }
        // Clear spinners via requestId maps (and listId fallback) BEFORE any guard early-return.
        if action == "fetchMembers", let lid = pendingMembersListByRequestId.removeValue(forKey: requestId) { loadingMembersListIDs.remove(lid) }
        if action == "addMembersBulk", let lid = pendingBulkAddListByRequestId.removeValue(forKey: requestId) { mutatingMemberListIDs.remove(lid) }
        if let xid = str(body, ["listId", "xListId"]), let l = lists.first(where: { $0.xListId == xid }) {
            switch action {
            case "setPinned": pinningListIDs.remove(l.id)
            case "addMember", "removeMember", "addMembersBulk": mutatingMemberListIDs.remove(l.id)
            case "fetchMembers": loadingMembersListIDs.remove(l.id)
            default: break
            }
        }
        if Self.trackedXListActions.contains(action) {
            var detail = str(body, ["name"]) ?? str(body, ["handle"]) ?? str(body, ["listId", "xListId"]) ?? "ok"
            if action == "fetchLists", let rawLists = body["lists"] as? [[String: Any]] { detail = "\(rawLists.count) lists" }
            let pinError = xListPinError(from: body)
            if !pinError.isEmpty { detail += " pinError: \(pinError)" }
            logXListEvent(action: action, ok: true, detail: detail)
        }
        switch action {
        case "fetchLists":
            guard let rawLists = body["lists"] as? [[String: Any]] else { lastXListsSyncAt = Date(); xListsStatus = "Synced 0 lists from X"; return }
            var merged: [TopicFollowList] = []
            var seenLocalIds = Set<String>()
            for d in rawLists {
                let xid = str(d, ["xListId", "listId", "id"])
                let name = str(d, ["name"]) ?? ""
                if let idx = lists.firstIndex(where: { xid != nil && $0.xListId == xid }) {
                    var copy = lists[idx]; applyXListDict(d, to: &copy); merged.append(copy); seenLocalIds.insert(copy.id)
                } else if xid == nil || !lists.contains(where: { $0.isSyncedToX }), let idx = lists.firstIndex(where: { $0.xListId == nil && $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                    var copy = lists[idx]; applyXListDict(d, to: &copy); merged.append(copy); seenLocalIds.insert(copy.id)
                } else if let idx = lists.firstIndex(where: { $0.xListId == nil && $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                    var copy = lists[idx]; applyXListDict(d, to: &copy); merged.append(copy); seenLocalIds.insert(copy.id)
                } else {
                    var nl = TopicFollowList(name: name, topic: "", handles: [])
                    applyXListDict(d, to: &nl); merged.append(nl)
                }
            }
            // Keep remaining unsynced drafts at bottom
            for l in lists where l.xListId == nil && !seenLocalIds.contains(l.id) { merged.append(l) }
            lists = merged
            lastXListsSyncAt = Date()
            let xCount = rawLists.count
            xListsStatus = "Synced \(xCount) list\(xCount == 1 ? "" : "s") from X"
        case "fetchMembers":
            guard let xid = str(body, ["listId", "xListId"]), let idx = lists.firstIndex(where: { $0.xListId == xid }) else {
                loadingMembersListIDs.removeAll()
                return
            }
            var handles: [String] = []; var ids: [String: String] = [:]
            if let members = body["members"] as? [[String: Any]] {
                for m in members { if let h = str(m, ["handle", "username"]) { let n = TopicFollowList.normalize(h); if TopicFollowList.isValidHandle(n) { handles.append(n); if let uid = str(m, ["userId", "rest_id", "id", "user_id"]) { ids[n] = uid } } } }
            } else if let hs = body["handles"] as? [String] { handles = hs }
            else if let members = body["members"] as? [String] { handles = members }
            if let dict = body["memberUserIds"] as? [String: String] { ids.merge(dict) { _, new in new } }
            let normalized = TopicFollowList.normalize(handles)
            lists[idx].handles = normalized
            lists[idx].memberUserIds = ids
            if !normalized.isEmpty { lists[idx].memberCount = normalized.count }
            loadingMembersListIDs.remove(lists[idx].id)
        case "fetchTimeline":
            guard let xid = str(body, ["listId", "xListId"]), let idx = lists.firstIndex(where: { $0.xListId == xid }) else { isLoadingNativeFeed = false; return }
            let tweets = decodeArray(SearchTweetPayload.self, from: body["tweets"]).compactMap { Self.nativeTweet(from: $0) }
            cachedFeedsByListID[lists[idx].id] = tweets; nativeFeedTweets = tweets; lastNativeFeedListId = lists[idx].id; isLoadingNativeFeed = false
        case "createList":
            var d = body["list"] as? [String: Any] ?? [:]
            if d.isEmpty { d = body }
            var added: [String] = []; if let a = d["addedHandles"] as? [String] { added = a }; if let a = body["addedHandles"] as? [String] { added = a }
            var newIds: [String: String] = [:]
            if let m = d["memberUserIds"] as? [String: String] { newIds = m }
            if let m = body["memberUserIds"] as? [String: String] { newIds.merge(m) { _, n in n } }
            let name = str(d, ["name"]) ?? str(body, ["name"]) ?? ""
            if let localId = requestId.isEmpty ? nil : pushLocalListByRequestId[requestId], let idx = lists.firstIndex(where: { $0.id == localId }) {
                var copy = lists[idx]; applyXListDict(d, to: &copy)
                if !added.isEmpty { copy.handles = TopicFollowList.normalize(copy.handles + added) }
                copy.memberUserIds.merge(newIds) { _, n in n }
                if copy.memberCount == 0 { copy.memberCount = copy.handles.count }
                lists[idx] = copy
                pushLocalListByRequestId.removeValue(forKey: requestId)
            } else if let xid = str(d, ["xListId", "listId", "id"]), let idx = lists.firstIndex(where: { $0.xListId == xid }) {
                var copy = lists[idx]; applyXListDict(d, to: &copy); if !added.isEmpty { copy.handles = TopicFollowList.normalize(copy.handles + added) }; copy.memberUserIds.merge(newIds) { _, n in n }; lists[idx] = copy
            } else if let idx = lists.firstIndex(where: { $0.xListId == nil && $0.name.caseInsensitiveCompare(name) == .orderedSame && !name.isEmpty }) {
                var copy = lists[idx]; applyXListDict(d, to: &copy); if !added.isEmpty { copy.handles = TopicFollowList.normalize(copy.handles + added) }; copy.memberUserIds.merge(newIds) { _, n in n }; lists[idx] = copy
            } else {
                var nl = TopicFollowList(name: name, topic: str(d, ["description", "descriptionText"]) ?? "", handles: added)
                applyXListDict(d, to: &nl); nl.memberUserIds = newIds; if nl.memberCount == 0 { nl.memberCount = nl.handles.count }; lists.append(nl)
            }
            xListsStatus = "Created \"\(name)\" on X"
            let pinned = boolVal(d, ["isPinned", "pinned"], default: boolVal(body, ["pin"], default: false))
            let pinError = str(body, ["pinError"]) ?? str(d, ["pinError"]) ?? ""
            let failed = (body["failedHandles"] as? [String]) ?? []
            var noticeParts: [String] = []
            if !failed.isEmpty { noticeParts.append("Could not add: \(failed.map { "@\($0)" }.joined(separator: ", "))") }
            if !pinError.isEmpty { noticeParts.append(pinError) }
            else if !pinned && creatingRequestedPin { noticeParts.append("Created on X, but X allows max 5 pinned lists \u{2014} unpin one to pin it.") }
            if !noticeParts.isEmpty { xListsNotice = noticeParts.joined(separator: " ") }
            if pinned { xHomeNeedsRefreshToken += 1 }
        case "addMember":
            pendingAddRollback.removeValue(forKey: requestId)
            guard let xid = str(body, ["listId", "xListId"]), let idx = lists.firstIndex(where: { $0.xListId == xid }), let h = str(body, ["handle"]) else { return }
            let n = TopicFollowList.normalize(h)
            if let uid = str(body, ["userId", "rest_id", "id"]) { lists[idx].memberUserIds[n] = uid }
            lists[idx].memberCount = max(lists[idx].memberCount, lists[idx].handles.count)
            mutatingMemberListIDs.remove(lists[idx].id)
            xListsStatus = "Added @\(n) on X"
        case "addMembersBulk":
            guard let xid = str(body, ["listId", "xListId"]), let idx = lists.firstIndex(where: { $0.xListId == xid }) else { mutatingMemberListIDs.removeAll(); return }
            let added: [String] = (body["addedHandles"] as? [String]) ?? []
            let failed: [String] = (body["failedHandles"] as? [String]) ?? []
            if let m = body["memberUserIds"] as? [String: String] { lists[idx].memberUserIds.merge(m) { _, new in new } }
            if !added.isEmpty { lists[idx].handles = TopicFollowList.normalize(lists[idx].handles + added) }
            lists[idx].memberCount = max(lists[idx].memberCount, lists[idx].handles.count)
            let listName = lists[idx].name
            mutatingMemberListIDs.remove(lists[idx].id)
            xListsStatus = "Added \(added.count) to \(listName) on X"
            if !failed.isEmpty { xListsNotice = "Some handles failed to add: \(failed.joined(separator: ", "))" }
        case "removeMember":
            pendingRemoveRollback.removeValue(forKey: requestId)
            guard let xid = str(body, ["listId", "xListId"]), let idx = lists.firstIndex(where: { $0.xListId == xid }), let h = str(body, ["handle"]) else { return }
            let n = TopicFollowList.normalize(h); lists[idx].memberUserIds.removeValue(forKey: n); lists[idx].memberCount = max(0, lists[idx].handles.count)
            mutatingMemberListIDs.remove(lists[idx].id)
            xListsStatus = "Removed @\(n) from X list"
        case "setPinned":
            pendingPinRollback.removeValue(forKey: requestId)
            guard let xid = str(body, ["listId", "xListId"]), let idx = lists.firstIndex(where: { $0.xListId == xid }) else { return }
            let p = boolVal(body, ["pinned", "isPinned"], default: false); lists[idx].isPinned = p
            pinningListIDs.remove(lists[idx].id)
            xListsStatus = p ? "Pinned to X timelines" : "Unpinned from X timelines"; xHomeNeedsRefreshToken += 1
        case "deleteList":
            xListsStatus = "Deleted list from X"; xHomeNeedsRefreshToken += 1
        default: break
        }
    }

    // MARK: - CRUD

    @discardableResult
    func createList(name: String, topic: String, handles: [String] = []) -> TopicFollowList {
        let list = TopicFollowList(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            topic: topic.trimmingCharacters(in: .whitespacesAndNewlines),
            handles: handles
        )
        lists.append(list)
        return list
    }

    @discardableResult
    func addHandle(_ handle: String, to listId: String) -> Bool {
        let normalized = TopicFollowList.normalize(handle)
        guard TopicFollowList.isValidHandle(normalized),
              let index = lists.firstIndex(where: { $0.id == listId }),
              !lists[index].handles.contains(normalized) else { return false }
        lists[index].handles.append(normalized)
        return true
    }

    func removeHandle(_ handle: String, from listId: String) {
        let normalized = TopicFollowList.normalize(handle)
        guard let index = lists.firstIndex(where: { $0.id == listId }) else { return }
        lists[index].handles.removeAll { $0 == normalized }
    }

    func deleteList(id: String) {
        lists.removeAll { $0.id == id }
    }

    // MARK: - Helpers

    private static let stopWords: Set<String> = [
        "about", "after", "again", "against", "all", "also", "and", "any", "are", "because",
        "been", "before", "being", "between", "both", "but", "can", "could", "did", "does",
        "doing", "down", "during", "each", "few", "for", "from", "further", "had", "has",
        "have", "having", "her", "here", "hers", "him", "his", "how", "into", "its", "just",
        "more", "most", "other", "our", "out", "over", "own", "same", "she", "should",
        "some", "such", "than", "that", "the", "their", "them", "then", "there", "these",
        "they", "this", "those", "through", "too", "under", "until", "very", "was", "were",
        "what", "when", "where", "which", "while", "who", "why", "will", "with", "you", "your",
        "not", "now", "new", "like", "get", "got", "one", "two", "via", "amp", "http", "https",
        "of", "to", "in", "on", "a", "an", "worth", "reading"
    ]

    static func topicKeywords(for topic: String) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for token in topic.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted) {
            guard token.count > 1, !stopWords.contains(token), seen.insert(token).inserted else { continue }
            result.append(token)
        }
        return result
    }

    private static func containsKeyword(_ keyword: String, in text: String) -> Bool {
        if keyword.contains(" ") { return text.contains(keyword) }
        let words = text.components(separatedBy: CharacterSet.alphanumerics.inverted)
        return words.contains(keyword)
    }
}