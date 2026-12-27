import Foundation
import Combine

struct TopicFollowList: Identifiable, Codable, Hashable, Sendable {
    var id: String = UUID().uuidString
    var name: String
    var topic: String
    var handles: [String]
    var createdAt: Date = Date()

    init(id: String = UUID().uuidString, name: String, topic: String, handles: [String] = [], createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.topic = topic
        self.handles = Self.normalize(handles)
        self.createdAt = createdAt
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
        case id, name, topic, handles, createdAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try container.decode(String.self, forKey: .name)
        topic = try container.decode(String.self, forKey: .topic)
        handles = Self.normalize(try container.decodeIfPresent([String].self, forKey: .handles) ?? [])
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(topic, forKey: .topic)
        try container.encode(handles, forKey: .handles)
        try container.encode(createdAt, forKey: .createdAt)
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

@MainActor
final class TopicListsManager: ObservableObject {
    @Published var lists: [TopicFollowList] = [] {
        didSet { persist() }
    }
    @Published var suggestions: [AccountSuggestion] = []
    @Published var lastDiscoveryTopic: String = ""
    @Published var discoverTopic: String = ""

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