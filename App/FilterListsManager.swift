import Foundation
import WebKit
import Combine

enum FilterListKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case adblock
    case slopMutes

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .adblock: return "Ad & Tracker List"
        case .slopMutes: return "X Mutes & Slop List"
        }
    }
}

struct FilterListSubscription: Identifiable, Codable, Equatable, Sendable {
    let id: String
    var name: String
    var subtitle: String
    var url: String
    var kind: FilterListKind
    var isBuiltIn: Bool
    var enabled: Bool
    var ruleCount: Int
    var lastUpdated: Date?
    var lastError: String?
}

struct ParsedFilterList: Codable, Equatable, Sendable {
    var blockedDomains: [String] = []
    var blockedURLSubstrings: [String] = []
    var xCosmeticSelectors: [String] = []
    var extraMutedHandles: [String] = []
    var extraMutedKeywords: [String] = []

    var totalRuleCount: Int {
        blockedDomains.count + blockedURLSubstrings.count + xCosmeticSelectors.count
            + extraMutedHandles.count + extraMutedKeywords.count
    }
}

enum FilterListParser {
    static let protectedDomains: [String] = [
        "x.com", "twitter.com", "twimg.com", "t.co", "apple.com", "google.com", "cloudflare.com"
    ]
    static let maxCosmeticSelectors = 100

    static func isProtected(_ domain: String) -> Bool {
        let d = domain.lowercased()
        return protectedDomains.contains { d == $0 || d.hasSuffix("." + $0) }
    }

    static func isValidHostname(_ s: String) -> Bool {
        guard !s.isEmpty, s.count <= 253, s.contains("."), !s.hasPrefix("."), !s.hasSuffix("."), !s.contains("..") else { return false }
        for label in s.split(separator: ".", omittingEmptySubsequences: false) {
            guard !label.isEmpty, label.count <= 63, !label.hasPrefix("-"), !label.hasSuffix("-") else { return false }
            guard label.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) else { return false }
        }
        // TLD must not be all-numeric (rejects bare IPs).
        guard let tld = s.split(separator: ".").last, !tld.allSatisfy({ $0.isNumber }) else { return false }
        return true
    }

    static func parse(text: String, kind: FilterListKind) -> ParsedFilterList {
        var result = ParsedFilterList()
        // Strip HTML tags (Peter Lowe fallback wraps list in HTML). Replace tags
        // with newlines so adjacent entries don't merge.
        var cleaned = text
        if let tagRegex = try? NSRegularExpression(pattern: "<[^>]*>", options: []) {
            cleaned = tagRegex.stringByReplacingMatches(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned), withTemplate: "\n")
        }
        cleaned = cleaned.replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")

        var seenDomains = Set<String>()
        var seenURLs = Set<String>()
        var seenCosmetic = Set<String>()
        var seenHandles = Set<String>()
        var seenKeywords = Set<String>()

        for rawLine in cleaned.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("!") || line.hasPrefix("#") || line.hasPrefix("[Adblock") || line.hasPrefix("[") { continue }
            // Adblock header blocks are all `!`/`#`-commented, handled above.

            if kind == .slopMutes {
                if line.hasPrefix("@") {
                    let handle = line.drop(while: { $0 == "@" }).lowercased()
                    if !handle.isEmpty && handle.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) && seenHandles.insert(handle).inserted {
                        result.extraMutedHandles.append(handle)
                    }
                    continue
                }
                // Handle-only token: single word, handle charset, no spaces.
                if !line.contains(" ") && !line.contains("\t") && line.count <= 15
                    && line.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) {
                    let handle = line.lowercased()
                    if seenHandles.insert(handle).inserted { result.extraMutedHandles.append(handle) }
                    continue
                }
                if seenKeywords.insert(line).inserted { result.extraMutedKeywords.append(line) }
                continue
            }

            // kind == .adblock
            // Cosmetic rules for x.com / twitter.com only.
            if line.contains("##") || line.contains("#@#") {
                guard let range = line.range(of: "##") else { continue }
                let host = String(line[..<range.lowerBound]).lowercased()
                let selector = String(line[range.upperBound...])
                guard ["x.com", "twitter.com", "www.x.com", "www.twitter.com"].contains(host) else { continue }
                if line.contains("#@#") { continue }
                if selector.hasPrefix("+js(") { continue }
                if selector.contains(":-abp-") || selector.contains(":style(") || selector.contains(":remove(") { continue }
                let sel = selector.trimmingCharacters(in: .whitespaces)
                guard !sel.isEmpty, !sel.contains("{"), !sel.contains("}"), !sel.contains(";"),
                      result.xCosmeticSelectors.count < maxCosmeticSelectors,
                      seenCosmetic.insert(sel).inserted else { continue }
                result.xCosmeticSelectors.append(sel)
                continue
            }

            // API path rules: ||api.x.com/... or ||api.twitter.com/...
            if line.hasPrefix("||api.x.com/") || line.hasPrefix("||api.twitter.com/") {
                var rule = line
                if let dollar = rule.firstIndex(of: "$") { rule = String(rule[..<dollar]) }
                let hostAndPath = String(rule.dropFirst(2)) // drop "||"
                guard let slash = hostAndPath.firstIndex(of: "/") else { continue }
                let path = String(hostAndPath[hostAndPath.index(after: slash)...])
                guard !path.isEmpty, path != "/" else { continue } // never bare api.x.com
                if seenURLs.insert(hostAndPath).inserted { result.blockedURLSubstrings.append(hostAndPath) }
                continue
            }
            if line.hasPrefix("@@") { continue } // exception rules

            // Hosts-file style: 0.0.0.0 / 127.0.0.1 followed by a domain.
            if line.hasPrefix("0.0.0.0 ") || line.hasPrefix("127.0.0.1 ") {
                let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
                if let domain = parts.dropFirst().first?.lowercased(),
                   isValidHostname(domain), !isProtected(domain), seenDomains.insert(domain).inserted {
                    result.blockedDomains.append(domain)
                }
                continue
            }

            // ||example.com^ / ||example.com/path / ||example.com$...
            if line.hasPrefix("||") {
                var rule = String(line.dropFirst(2))
                if let dollar = rule.firstIndex(of: "$") { rule = String(rule[..<dollar]) }
                if let slash = rule.firstIndex(of: "/") { rule = String(rule[..<slash]) }
                if rule.hasSuffix("^") { rule.removeLast() }
                let domain = rule.lowercased()
                if isValidHostname(domain), !isProtected(domain), seenDomains.insert(domain).inserted {
                    result.blockedDomains.append(domain)
                }
                continue
            }

            // *.example.com
            if line.hasPrefix("*.") {
                let domain = String(line.dropFirst(2)).lowercased()
                if isValidHostname(domain), !isProtected(domain), seenDomains.insert(domain).inserted {
                    result.blockedDomains.append(domain)
                }
                continue
            }

            // Plain valid hostname (single token, no path/modifiers).
            let candidate = line.lowercased()
            if !line.contains(" ") && !line.contains("\t") && !line.contains("/") && !line.contains("$")
                && !line.contains("^") && !line.contains("*") && !line.contains("|") && !line.contains("#")
                && isValidHostname(candidate), !isProtected(candidate), seenDomains.insert(candidate).inserted {
                result.blockedDomains.append(candidate)
            }
        }
        return result
    }
}

@MainActor
final class FilterListsManager: ObservableObject {
    @Published var subscriptions: [FilterListSubscription]
    @Published private(set) var refreshingIDs: Set<String> = []
    var isRefreshing: Bool { !refreshingIDs.isEmpty }
    @Published var compiledRuleList: WKContentRuleList? = nil
    @Published var compiledDomainCount: Int = 0
    @Published var lastStatus: String = "Built-in rules active"
    @Published var rulesRevision: Int = 0

    private var parsedCache: [String: ParsedFilterList] = [:]
    private var compileGeneration: Int = 0

    var storageDirectory: URL {
        (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("XGateLists", isDirectory: true)
    }
    private var subscriptionsFile: URL { storageDirectory.appendingPathComponent("subscriptions.json") }
    private func cacheFile(for id: String) -> URL { storageDirectory.appendingPathComponent("cache-\(id).json") }

    var totalActiveRules: Int {
        subscriptions.filter { $0.enabled }.reduce(0) { $0 + $1.ruleCount }
    }

    static var builtInCatalog: [FilterListSubscription] {
        [
            FilterListSubscription(id: "andrizan-twitter-ads", name: "X / Twitter Ads (andrizan)", subtitle: "X-specific promoted telemetry & cosmetic rules (~35 rules, 3 KB)", url: "https://raw.githubusercontent.com/andrizan/ublock-filter/main/twitter-ads.txt", kind: .adblock, isBuiltIn: true, enabled: true, ruleCount: 0, lastUpdated: nil, lastError: nil),
            FilterListSubscription(id: "peter-lowe", name: "Peter Lowe’s Ad & Tracker Servers", subtitle: "Curated ad & tracking domains (~3.6k rules, 72 KB)", url: "https://pgl.yoyo.org/adservers/serverlist.php?hostformat=adblockplus&showintro=0&mimetype=plaintext", kind: .adblock, isBuiltIn: true, enabled: true, ruleCount: 0, lastUpdated: nil, lastError: nil),
            FilterListSubscription(id: "oisd-small", name: "OISD Small (Ads & Trackers)", subtitle: "Broad low-false-positive blocklist (~70k domains, 1.5 MB)", url: "https://small.oisd.nl/", kind: .adblock, isBuiltIn: true, enabled: false, ruleCount: 0, lastUpdated: nil, lastError: nil),
            FilterListSubscription(id: "adguard-annoyances", name: "AdGuard Annoyances", subtitle: "Popups, banners & web nags (~3.5k rules, 237 KB)", url: "https://raw.githubusercontent.com/AdguardTeam/AdguardFilters/master/AnnoyancesFilter/Other/sections/annoyances.txt", kind: .adblock, isBuiltIn: true, enabled: false, ruleCount: 0, lastUpdated: nil, lastError: nil),
            FilterListSubscription(id: "hagezi-light", name: "HaGeZi Light (Large)", subtitle: "Comprehensive DNS ad/tracker list (~104k domains, 2.4 MB)", url: "https://raw.githubusercontent.com/hagezi/dns-blocklists/main/adblock/light.txt", kind: .adblock, isBuiltIn: true, enabled: false, ruleCount: 0, lastUpdated: nil, lastError: nil),
        ]
    }

    init() {
        if let data = try? Data(contentsOf: Self.subscriptionsFileURLStatic),
           let decoded = try? JSONDecoder().decode([FilterListSubscription].self, from: data), !decoded.isEmpty {
            subscriptions = decoded
        } else {
            subscriptions = Self.builtInCatalog
        }
        loadAllCaches()
    }

    private static var subscriptionsFileURLStatic: URL {
        (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("XGateLists/subscriptions.json")
    }

    private func loadAllCaches() {
        for sub in subscriptions {
            if let data = try? Data(contentsOf: cacheFile(for: sub.id)),
               let parsed = try? JSONDecoder().decode(ParsedFilterList.self, from: data) {
                parsedCache[sub.id] = parsed
            }
        }
    }

    private func persist() {
        try? FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(subscriptions) {
            try? data.write(to: subscriptionsFile, options: .atomic)
        }
    }

    private func persistCache(_ parsed: ParsedFilterList, for id: String) {
        parsedCache[id] = parsed
        try? FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(parsed) {
            try? data.write(to: cacheFile(for: id), options: .atomic)
        }
    }

    // MARK: - Fetching

    static func isPublicHTTPSURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(), !host.isEmpty else { return false }
        if host == "localhost" || host.hasSuffix(".local") || host == "::1" || host == "[::1]" || host == "0:0:0:0:0:0:0:1" { return false }
        let parts = host.split(separator: ".")
        if parts.count == 4, parts.allSatisfy({ Int($0).map { (0...255).contains($0) } ?? false }) {
            let o = parts.compactMap({ Int($0) })
            if o.count == 4 {
            if o[0] == 10 || o[0] == 127 || o[0] == 0 { return false }
            if o[0] == 192 && o[1] == 168 { return false }
            if o[0] == 169 && o[1] == 254 { return false }
            if o[0] == 172 && (16...31).contains(o[1]) { return false }
            }
        }
        return true
    }

    private func fetchAndParse(_ sub: FilterListSubscription) async -> ParsedFilterList? {
        guard let url = URL(string: sub.url), Self.isPublicHTTPSURL(url) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) { return nil }
            guard data.count <= 10_000_000 else { return nil }
            guard let text = String(data: data, encoding: .utf8) else { return nil }
            let kind = sub.kind
            let parsed: ParsedFilterList = await Task.detached { FilterListParser.parse(text: text, kind: kind) }.value
            return parsed
        } catch {
            return nil
        }
    }

    @discardableResult
    private func refreshSubscription(_ sub: FilterListSubscription) async -> Bool {
        guard let parsed = await fetchAndParse(sub), parsed.totalRuleCount > 0 else {
            if let idx = subscriptions.firstIndex(where: { $0.id == sub.id }) {
                subscriptions[idx].lastError = "Fetch failed for \(sub.name)"
                persist()
            }
            lastStatus = "Fetch failed for \(sub.name) \u{2014} keeping last good list"
            return false
        }
        persistCache(parsed, for: sub.id)
        if let idx = subscriptions.firstIndex(where: { $0.id == sub.id }) {
            subscriptions[idx].ruleCount = parsed.totalRuleCount
            subscriptions[idx].lastUpdated = Date()
            subscriptions[idx].lastError = nil
            persist()
        }
        return true
    }

    func toggle(id: String) async {
        guard let idx = subscriptions.firstIndex(where: { $0.id == id }) else { return }
        subscriptions[idx].enabled.toggle()
        persist()
        if subscriptions[idx].enabled, parsedCache[id] == nil {
            refreshingIDs.insert(id)
            await refreshSubscription(subscriptions[idx])
            refreshingIDs.remove(id)
        }
        await recompileWebKitRules()
    }

    func refresh(id: String) async {
        guard let sub = subscriptions.first(where: { $0.id == id }) else { return }
        refreshingIDs.insert(id)
        await refreshSubscription(sub)
        refreshingIDs.remove(id)
        await recompileWebKitRules()
    }

    func refreshAllEnabled() async {
        let enabled = subscriptions.filter({ $0.enabled })
        for sub in enabled { refreshingIDs.insert(sub.id) }
        for sub in enabled {
            await refreshSubscription(sub)
            refreshingIDs.remove(sub.id)
        }
        await recompileWebKitRules()
    }

    func addCustomList(name: String, url: String, kind: FilterListKind) async -> String? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return "Name is required." }
        guard let parsedURL = URL(string: trimmedURL), Self.isPublicHTTPSURL(parsedURL) else {
            return "Enter a valid public https URL."
        }
        guard !subscriptions.contains(where: { $0.url == trimmedURL }) else { return "A list with this URL already exists." }
        let sub = FilterListSubscription(id: UUID().uuidString, name: trimmedName, subtitle: "Custom list", url: trimmedURL, kind: kind, isBuiltIn: false, enabled: true, ruleCount: 0, lastUpdated: nil, lastError: nil)
        subscriptions.append(sub)
        persist()
        refreshingIDs.insert(sub.id)
        await refreshSubscription(sub)
        refreshingIDs.remove(sub.id)
        await recompileWebKitRules()
        return nil
    }

    func removeCustomList(id: String) async {
        guard let sub = subscriptions.first(where: { $0.id == id }), !sub.isBuiltIn else { return }
        subscriptions.removeAll { $0.id == id }
        parsedCache.removeValue(forKey: id)
        try? FileManager.default.removeItem(at: cacheFile(for: id))
        persist()
        await recompileWebKitRules()
    }

    // MARK: - Aggregation

    func aggregatedJSRules() -> (blockedURLs: [String], cosmeticCSS: [String], mutedHandles: [String], mutedKeywords: [String]) {
        var blockedURLs: [String] = [], cosmeticCSS: [String] = [], mutedHandles: [String] = [], mutedKeywords: [String] = []
        var seenU = Set<String>(), seenC = Set<String>(), seenH = Set<String>(), seenK = Set<String>()
        for sub in subscriptions where sub.enabled {
            guard let parsed = parsedCache[sub.id] else { continue }
            for v in parsed.blockedURLSubstrings where seenU.insert(v).inserted { blockedURLs.append(v) }
            for v in parsed.xCosmeticSelectors where seenC.insert(v).inserted { cosmeticCSS.append(v) }
            for v in parsed.extraMutedHandles where seenH.insert(v).inserted { mutedHandles.append(v) }
            for v in parsed.extraMutedKeywords where seenK.insert(v).inserted { mutedKeywords.append(v) }
        }
        return (blockedURLs, cosmeticCSS, mutedHandles, mutedKeywords)
    }

    // MARK: - WebKit compilation

    func recompileWebKitRules() async {
        compileGeneration += 1
        let myGeneration = compileGeneration
        var domains: [String] = []
        var seen = Set<String>()
        for sub in subscriptions where sub.enabled {
            guard let parsed = parsedCache[sub.id] else { continue }
            for domain in parsed.blockedDomains where seen.insert(domain).inserted
                && domain.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") })
                && domain.contains(".") && !domain.hasPrefix(".") && !domain.hasSuffix(".") {
                domains.append(domain)
            }
        }
        let truncated = domains.count > 35_000
        let capped = Array(domains.prefix(35_000))
        guard !capped.isEmpty else {
            compiledRuleList = nil
            compiledDomainCount = 0
            lastStatus = "Built-in rules active"
            rulesRevision += 1
            return
        }
        var rules: [[String: Any]] = []
        rules.reserveCapacity(capped.count)
        for domain in capped {
            let escaped = domain.replacingOccurrences(of: ".", with: "\\.")
            let pattern = "^https?://([^:/]+\\.)*\(escaped)[:/?#]"
            rules.append([
                "trigger": ["url-filter": pattern],
                "action": ["type": "block"]
            ])
        }
        guard let jsonData = try? JSONSerialization.data(withJSONObject: rules, options: []),
              let json = String(data: jsonData, encoding: .utf8) else {
            lastStatus = "Rule encoding failed"
            rulesRevision += 1
            return
        }
        let result: Result<WKContentRuleList, Error> = await withCheckedContinuation { continuation in
            WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "xgate-network-lists", encodedContentRuleList: json) { list, error in
                if let list { continuation.resume(returning: .success(list)) }
                else { continuation.resume(returning: .failure(error ?? NSError(domain: "FilterListsManager", code: -1))) }
            }
        }
        guard myGeneration == compileGeneration else { return }
        switch result {
        case .success(let list):
            compiledRuleList = list
            compiledDomainCount = capped.count
            lastStatus = truncated ? "\(capped.count) domains (truncated from \(domains.count) \u{2014} 35,000 cap) from \(subscriptions.filter { $0.enabled }.count) list(s) active" : "\(capped.count) domains from \(subscriptions.filter { $0.enabled }.count) list(s) active"
        case .failure(let error):
            print("XGate WebKit compile failed: \(error.localizedDescription) (\(error))")
            // Preserve last-good compiledRuleList / compiledDomainCount.
            lastStatus = "Rule compile failed: \(error.localizedDescription) \u{2014} keeping last good list"
        }
        rulesRevision += 1
    }
}