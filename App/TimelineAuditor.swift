import Foundation

enum AuditVerdict: String, Hashable, Sendable {
    case noisy, watch, clean
}

struct AuditedAccount: Identifiable, Hashable, Sendable {
    var id: String { handle }
    let handle: String
    var postsSeen: Int
    var slopCount: Int
    var slopRate: Double
    var topReasons: [String]
    var sampleSnippet: String
    var surfaces: [String]
    var inListIDs: [String]
    var inListNames: [String]
    var isMuted: Bool
    var isVIP: Bool
    var verdict: AuditVerdict

    init(handle: String, postsSeen: Int = 0, slopCount: Int = 0, slopRate: Double = 0,
         topReasons: [String] = [], sampleSnippet: String = "", surfaces: [String] = [],
         inListIDs: [String] = [], inListNames: [String] = [],
         isMuted: Bool = false, isVIP: Bool = false, verdict: AuditVerdict = .clean) {
        self.handle = handle
        self.postsSeen = postsSeen
        self.slopCount = slopCount
        self.slopRate = slopRate
        self.topReasons = topReasons
        self.sampleSnippet = sampleSnippet
        self.surfaces = surfaces
        self.inListIDs = inListIDs
        self.inListNames = inListNames
        self.isMuted = isMuted
        self.isVIP = isVIP
        self.verdict = verdict
    }
}

@MainActor
final class TimelineAuditor {
    private struct Accumulator {
        var postsSeen = 0
        var slopCount = 0
        var reasons: [String] = []
        var snippet = ""
        var surfaces: [String] = []
    }

    static func normalize(_ handle: String) -> String {
        handle.trimmingCharacters(in: .whitespacesAndNewlines)
            .drop(while: { $0 == "@" }).lowercased()
    }

    static func audit(events: [TelemetryEvent], feedBuffer: [OrganicTweet], lists: [TopicFollowList], settings: FilterSettings) -> [AuditedAccount] {
        var acc: [String: Accumulator] = [:]
        // Only genuine slop decisions count. User-preference filters
        // (filtered_repost/filtered_quote/filtered_reply/filtered_blue-reply)
        // and muted are never slop, even if a legacy event still carries a
        // filter reason under a slop decision.
        let slopDecisions: Set<String> = ["ai_slop", "slop", "ad"]
        let filterReasons: Set<String> = ["repost", "quote", "reply", "blue-reply", "muted"]
        for event in events {
            let handle = normalize(event.handle)
            guard !handle.isEmpty else { continue }
            var a = acc[handle] ?? Accumulator()
            a.postsSeen += 1
            let decision = event.decision.lowercased()
            if slopDecisions.contains(decision), !decision.hasPrefix("filtered_"), decision != "muted",
               !filterReasons.contains(event.reason.lowercased()) {
                a.slopCount += 1
                if !event.reason.isEmpty { a.reasons.append(event.reason) }
                if a.snippet.isEmpty { a.snippet = event.snippet }
            }
            if !event.surface.isEmpty, !a.surfaces.contains(event.surface) { a.surfaces.append(event.surface) }
            acc[handle] = a
        }
        for tweet in feedBuffer {
            let handle = normalize(tweet.handle)
            guard !handle.isEmpty else { continue }
            var a = acc[handle] ?? Accumulator()
            a.postsSeen += 1
            let (score, reasons) = heuristicScore(text: tweet.text, bio: tweet.bio)
            if settings.heuristicSlopEnabled, Double(score) >= settings.heuristicSlopThreshold {
                a.slopCount += 1
                a.reasons.append(contentsOf: reasons)
                if a.snippet.isEmpty { a.snippet = tweet.text }
            }
            if !tweet.surface.isEmpty, !a.surfaces.contains(tweet.surface) { a.surfaces.append(tweet.surface) }
            acc[handle] = a
        }
        return finish(acc, lists: lists, settings: settings)
    }

    static func auditList(_ list: TopicFollowList, tweets: [NativeFeedTweet], settings: FilterSettings) -> [AuditedAccount] {
        let allowed = Set(list.handles.map(normalize).filter { !$0.isEmpty })
        var acc: [String: Accumulator] = [:]
        for handle in list.handles {
            let normalized = normalize(handle)
            if !normalized.isEmpty, acc[normalized] == nil { acc[normalized] = Accumulator() }
        }
        for tweet in tweets {
            let handle = normalize(tweet.handle)
            guard !handle.isEmpty else { continue }
            if !allowed.isEmpty, !allowed.contains(handle) { continue }
            var a = acc[handle] ?? Accumulator()
            a.postsSeen += 1
            let (score, reasons) = heuristicScore(text: tweet.text, bio: tweet.bio)
            if settings.heuristicSlopEnabled, Double(score) >= settings.heuristicSlopThreshold {
                a.slopCount += 1
                a.reasons.append(contentsOf: reasons)
                if a.snippet.isEmpty { a.snippet = tweet.text }
            }
            acc[handle] = a
        }
        return finish(acc, lists: [list], settings: settings)
    }

    private static func finish(_ acc: [String: Accumulator], lists: [TopicFollowList], settings: FilterSettings) -> [AuditedAccount] {
        let muted = mutedHandles(settings: settings)
        var result: [AuditedAccount] = []
        for (handle, a) in acc {
            var ids: [String] = []
            var names: [String] = []
            for list in lists where list.handles.contains(where: { normalize($0) == handle }) {
                ids.append(list.id)
                names.append(list.name)
            }
            let isVIP = settings.vipHandleSet.contains(handle)
            let rate = a.postsSeen > 0 ? Double(a.slopCount) / Double(a.postsSeen) : 0
            let verdict: AuditVerdict
            if !isVIP, a.slopCount >= 2 || (a.slopCount >= 1 && rate >= 0.5) {
                verdict = .noisy
            } else if a.slopCount >= 1 {
                verdict = .watch
            } else {
                verdict = .clean
            }
            var seenReasons: Set<String> = []
            let top = a.reasons.filter { seenReasons.insert($0).inserted }.prefix(3)
            result.append(AuditedAccount(handle: handle, postsSeen: a.postsSeen, slopCount: a.slopCount,
                                         slopRate: rate, topReasons: Array(top),
                                         sampleSnippet: String(a.snippet.prefix(140)),
                                         surfaces: a.surfaces, inListIDs: ids, inListNames: names,
                                         isMuted: muted.contains(handle), isVIP: isVIP, verdict: verdict))
        }
        return result.sorted { lhs, rhs in
            let order: [AuditVerdict] = [.noisy, .watch, .clean]
            let lo = order.firstIndex(of: lhs.verdict) ?? 0
            let ro = order.firstIndex(of: rhs.verdict) ?? 0
            if lo != ro { return lo < ro }
            switch lhs.verdict {
            case .noisy, .watch:
                if lhs.slopCount != rhs.slopCount { return lhs.slopCount > rhs.slopCount }
                if lhs.slopRate != rhs.slopRate { return lhs.slopRate > rhs.slopRate }
                return lhs.postsSeen > rhs.postsSeen
            case .clean:
                return lhs.postsSeen > rhs.postsSeen
            }
        }
    }

    private static func mutedHandles(settings: FilterSettings) -> Set<String> {
        var set = Set(settings.mutedHandlesText.components(separatedBy: CharacterSet(charactersIn: ",\n")).map(normalize).filter { !$0.isEmpty })
        for rule in settings.mutedRules where rule.kind == .author && rule.enabled {
            let h = normalize(rule.pattern)
            if !h.isEmpty { set.insert(h) }
        }
        return set
    }

    /// Local 0–100 low-signal heuristic (no SlopBrain.heuristicScore exists).
    static func heuristicScore(text: String, bio: String = "") -> (score: Int, reasons: [String]) {
        let hay = (text + " " + bio).lowercased()
        var score = 0
        var reasons: [String] = []
        let checks: [(phrase: String, points: Int, reason: String)] = [
            ("giveaway", 40, "giveaway"), ("free", 15, "free-promo"),
            ("reply", 20, "reply-bait"), ("dm me", 30, "dm-funnel"),
            ("follow", 15, "follow-bait"), ("like and", 15, "like-bait"),
            ("wallet", 35, "wallet-ask"), ("airdrop", 35, "airdrop"),
            ("crypto", 15, "crypto"), ("🚀", 15, "hype-emoji"),
            ("100x", 25, "hype-claim"), ("secret", 15, "hype-hook"),
            ("stop scrolling", 25, "hype-hook"), ("99% of people", 25, "hype-hook"),
            ("comment", 15, "comment-bait"), ("retweet", 10, "rt-bait"),
        ]
        for check in checks where hay.contains(check.phrase) {
            score += check.points
            reasons.append(check.reason)
        }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).count < 20, !text.isEmpty {
            score += 10
            reasons.append("very-short")
        }
        return (min(score, 100), reasons)
    }
}