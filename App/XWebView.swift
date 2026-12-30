import Foundation
import SwiftUI
import UIKit
import WebKit

private func xgateWebTelemetryTimestamp() -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
    return formatter.string(from: Date())
}

private func xgateWebTelemetryAppVersion() -> String {
    let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
    let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
    return build.map { "\(version) (\($0))" } ?? version
}

final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    @MainActor weak var owner: XWebView.Coordinator?
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated {
            owner?.handle(message)
        }
    }
}

@MainActor
struct XWebView: UIViewRepresentable {
    @ObservedObject var settings: FilterSettings
    let telemetry: TelemetryStore
    @ObservedObject var listsManager: FilterListsManager
    @ObservedObject var topicLists: TopicListsManager
    let slopBrain: SlopBrain
    let videoDownloader: VideoDownloader
    @Binding var navigateTarget: URL?
    @Binding var reloadTrigger: Int
    @Binding var hidePostID: String?
    @Binding var backTrigger: Int
    @Binding var homeTrigger: Int
    @Binding var selectedPinnedListID: String?
    var onActivePost: (ActivePostContext?) -> Void = { _ in }
    var onSelectPinnedList: (String?, CGFloat) -> Void = { _, _ in }
    var onQuickBlockPost: (ActivePostContext) -> Void = { _ in }
    var onCanGoBackChange: (Bool) -> Void = { _ in }
    var onVideoFullscreen: (Bool) -> Void = { _ in }
    var onPinnedTabBarHeight: (CGFloat) -> Void = { _ in }
    var onExternalLink: (URL) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(settings: settings, telemetry: telemetry, listsManager: listsManager, topicLists: topicLists, slopBrain: slopBrain, videoDownloader: videoDownloader, onExternalLink: onExternalLink,
                    onActivePost: onActivePost, onQuickBlockPost: onQuickBlockPost, onCanGoBackChange: onCanGoBackChange, onSelectPinnedList: onSelectPinnedList,
                    onVideoFullscreen: onVideoFullscreen, onPinnedTabBarHeight: onPinnedTabBarHeight)
    }

    func currentConfigJSON() -> String {
        let extra = listsManager.aggregatedJSRules()
        return settings.jsConfigJSON(extraBlockedURLs: extra.blockedURLs, extraCosmeticCSS: extra.cosmeticCSS, extraMutedHandles: extra.mutedHandles, extraMutedKeywords: extra.mutedKeywords, pinnedLists: topicLists.localOnlyPinnedLists.map { ["id": $0.id, "name": $0.name] })
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.allowsAirPlayForMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        config.preferences.isElementFullscreenEnabled = true
        let osVersion = UIDevice.current.systemVersion
        config.applicationNameForUserAgent = "Version/\(osVersion) Mobile/15E148 Safari/604.1"
        let controller = WKUserContentController()
        if let jsURL = Bundle.main.url(forResource: "x-gate-filter", withExtension: "js"),
           let js = try? String(contentsOf: jsURL, encoding: .utf8) {
            let script = "window.__XGATE_CONFIG__ = \(currentConfigJSON());\n\(js)"
            controller.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        let handler = WeakScriptMessageHandler()
        handler.owner = context.coordinator
        controller.add(handler, name: "xGate")
        if let ruleList = listsManager.compiledRuleList { controller.add(ruleList) }
        context.coordinator.lastRulesRevision = listsManager.rulesRevision
        config.userContentController = controller
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        webView.scrollView.contentInsetAdjustmentBehavior = .automatic
        webView.backgroundColor = .black
        webView.isOpaque = false
        webView.scrollView.backgroundColor = .black
        webView.allowsBackForwardNavigationGestures = true
        let refresh = UIRefreshControl()
        refresh.addTarget(context.coordinator, action: #selector(Coordinator.refresh(_:)), for: .valueChanged)
        webView.scrollView.addSubview(refresh)
        context.coordinator.refreshControl = refresh
        context.coordinator.webView = webView
        context.coordinator.canGoBackObservation = webView.observe(\.canGoBack, options: [.initial, .new]) { [weak coordinator = context.coordinator] wv, _ in
            Task { @MainActor in coordinator?.reportCanGoBack(wv.canGoBack) }
        }
        context.coordinator.urlObservation = webView.observe(\.url, options: [.new]) { [weak coordinator = context.coordinator] _, _ in
            Task { @MainActor in coordinator?.reportCanGoBack() }
        }
        context.coordinator.lastBackTrigger = backTrigger
        context.coordinator.lastHomeTrigger = homeTrigger
        context.coordinator.lastReload = reloadTrigger
        context.coordinator.lastXHomeRefreshToken = topicLists.xHomeNeedsRefreshToken
        if let homeURL = URL(string: "https://x.com/home") {
            webView.load(URLRequest(url: homeURL))
        }
        return webView
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        coordinator.activeBatchTask?.cancel()
        coordinator.activeBatchTask = nil
        coordinator.canGoBackObservation?.invalidate()
        coordinator.canGoBackObservation = nil
        coordinator.urlObservation?.invalidate()
        coordinator.urlObservation = nil
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "xGate")
        uiView.stopLoading()
        coordinator.stopBackgroundSearch()
        coordinator.closeAllPopups()
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onVideoFullscreen = onVideoFullscreen
        context.coordinator.onPinnedTabBarHeight = onPinnedTabBarHeight
        if webView.bounds.size != .zero && context.coordinator.lastBoundsSize != webView.bounds.size {
            context.coordinator.lastBoundsSize = webView.bounds.size
            webView.evaluateJavaScript("window.__xgateSyncLayout && window.__xgateSyncLayout();") { _, _ in }
        }
        if let target = navigateTarget, context.coordinator.lastNavigateTarget != target {
            context.coordinator.lastNavigateTarget = target
            Task { @MainActor in
                if navigateTarget == target { navigateTarget = nil; context.coordinator.lastNavigateTarget = nil }
            }
            if let host = target.host?.lowercased(), host == "x.com" || host.hasSuffix(".x.com") || host == "twitter.com" || host.hasSuffix(".twitter.com") {
                if let data = try? JSONEncoder().encode(target.absoluteString), let jsonLiteral = String(data: data, encoding: .utf8) {
                    webView.evaluateJavaScript("window.__xgateNavigate && window.__xgateNavigate(\(jsonLiteral));") { result, error in
                        if error != nil || !(result as? Bool ?? false) { webView.load(URLRequest(url: target)) }
                    }
                } else {
                    webView.load(URLRequest(url: target))
                }
            } else {
                webView.load(URLRequest(url: target))
            }
        }
        if context.coordinator.lastReload != reloadTrigger {
            context.coordinator.lastReload = reloadTrigger
            webView.reload()
        }
        if context.coordinator.lastBackTrigger != backTrigger {
            context.coordinator.lastBackTrigger = backTrigger
            context.coordinator.handleBack()
        }
        if context.coordinator.lastHomeTrigger != homeTrigger {
            context.coordinator.lastHomeTrigger = homeTrigger
            context.coordinator.handleHome()
        }
        context.coordinator.reportCanGoBack()
        if context.coordinator.lastRulesRevision != listsManager.rulesRevision {
            context.coordinator.lastRulesRevision = listsManager.rulesRevision
            let ucc = webView.configuration.userContentController
            ucc.removeAllContentRuleLists()
            if let rl = listsManager.compiledRuleList { ucc.add(rl) }
        }
        let pinnedKey = topicLists.localOnlyPinnedLists.map { "\($0.id):\($0.name)" }.joined(separator: ",")
        if settings.configRevision != context.coordinator.lastConfigRevision || listsManager.rulesRevision != context.coordinator.lastPushedRevision || pinnedKey != context.coordinator.lastPinnedListsKey {
            let json = currentConfigJSON()
            context.coordinator.lastConfigRevision = settings.configRevision
            context.coordinator.lastPinnedListsKey = pinnedKey
            context.coordinator.lastConfigJSON = json
            context.coordinator.lastPushedRevision = listsManager.rulesRevision
            webView.evaluateJavaScript("window.__xgateUpdateConfig && window.__xgateUpdateConfig(\(json));") { _, _ in }
        }
        if context.coordinator.lastSelectedPinnedListID != selectedPinnedListID {
            context.coordinator.lastSelectedPinnedListID = selectedPinnedListID
            let literal: String
            if let id = selectedPinnedListID, let data = try? JSONEncoder().encode(id), let s = String(data: data, encoding: .utf8) {
                literal = s
            } else { literal = "null" }
            webView.evaluateJavaScript("window.__xgateSetActivePinnedList && window.__xgateSetActivePinnedList(\(literal));") { _, _ in }
        }
        if context.coordinator.lastXHomeRefreshToken != topicLists.xHomeNeedsRefreshToken {
            if let path = webView.url?.path, path == "/home" || path == "/" {
                context.coordinator.lastXHomeRefreshToken = topicLists.xHomeNeedsRefreshToken
                webView.reload()
            }
        }
        for req in topicLists.pendingXListActions {
            guard !context.coordinator.dispatchedXListActionIDs.contains(req.id) else { continue }
            guard let idData = try? JSONEncoder().encode(req.id), let idJSON = String(data: idData, encoding: .utf8),
                  let actionData = try? JSONEncoder().encode(req.action), let actionJSON = String(data: actionData, encoding: .utf8) else { continue }
            context.coordinator.dispatchedXListActionIDs.insert(req.id)
            let js = "(typeof window.__xgateXListAction === \"function\") ? (window.__xgateXListAction(\(idJSON), \(actionJSON), \(req.payloadJSON)), true) : false"
            webView.evaluateJavaScript(js) { result, error in
                Task { @MainActor in
                    if error == nil, (result as? Bool) == true {
                        context.coordinator.topicLists.consumePendingXListAction(id: req.id)
                    } else {
                        try? await Task.sleep(for: .seconds(0.8))
                        webView.evaluateJavaScript(js) { retryResult, retryError in
                            Task { @MainActor in
                                context.coordinator.topicLists.consumePendingXListAction(id: req.id)
                                if retryError != nil || (retryResult as? Bool) != true {
                                    context.coordinator.topicLists.handleXListActionResult([
                                        "requestId": req.id,
                                        "action": req.action,
                                        "ok": false,
                                        "error": "Open x.com home first to sync your X Lists."
                                    ])
                                }
                            }
                        }
                    }
                }
            }
        }
        if let req = topicLists.pendingSearchRequest, context.coordinator.lastDispatchedSearchId != req.id {
            context.coordinator.lastDispatchedSearchId = req.id
            context.coordinator.runBackgroundSearch(req, configJSON: context.coordinator.lastConfigJSON ?? currentConfigJSON())
        }
        if let hid = hidePostID {
            DispatchQueue.main.async { self.hidePostID = nil }
            if let data = try? JSONEncoder().encode(hid),
               let jsonLiteral = String(data: data, encoding: .utf8) {
                webView.evaluateJavaScript("window.__xgateHidePost && window.__xgateHidePost(\(jsonLiteral));") { _, _ in }
            }
        }
    }

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let settings: FilterSettings
        let telemetry: TelemetryStore
        let listsManager: FilterListsManager
        let topicLists: TopicListsManager
        let slopBrain: SlopBrain
        let videoDownloader: VideoDownloader
        let onExternalLink: (URL) -> Void
        let onActivePost: (ActivePostContext?) -> Void
        let onQuickBlockPost: (ActivePostContext) -> Void
        let onCanGoBackChange: (Bool) -> Void
        let onSelectPinnedList: (String?, CGFloat) -> Void
        var onVideoFullscreen: (Bool) -> Void
        var onPinnedTabBarHeight: (CGFloat) -> Void
        var lastBoundsSize: CGSize = .zero
        var lastPinnedListsKey: String?
        var lastSelectedPinnedListID: String?? = nil
        weak var webView: WKWebView?
        var searchWebView: WKWebView?
        var refreshControl: UIRefreshControl?
        var lastBackTrigger = -1
        var lastHomeTrigger = -1
        var lastReload = -1
        var lastConfigJSON: String?
        var lastRulesRevision = -1
        var lastPushedRevision = -1
        var lastCanGoBack: Bool? = nil
        var canGoBackObservation: NSKeyValueObservation?
        var urlObservation: NSKeyValueObservation?
        var lastNavigateTarget: URL?
        var lastDispatchedSearchId: String?
        var lastXHomeRefreshToken: Int = 0
        var didInitialXListSync: Bool = false
        var dispatchedXListActionIDs: Set<String> = []
        var inFlightSearchId: String?
        var activeBatchTask: Task<Void, Never>?
        private var searchTimeoutTask: Task<Void, Never>?
        var lastConfigRevision: Int = -1
        private var reportedBlockedTweetIDs: Set<String> = []
        init(settings: FilterSettings, telemetry: TelemetryStore, listsManager: FilterListsManager, topicLists: TopicListsManager, slopBrain: SlopBrain, videoDownloader: VideoDownloader, onExternalLink: @escaping (URL) -> Void,
             onActivePost: @escaping (ActivePostContext?) -> Void, onQuickBlockPost: @escaping (ActivePostContext) -> Void, onCanGoBackChange: @escaping (Bool) -> Void, onSelectPinnedList: @escaping (String?, CGFloat) -> Void = { _, _ in },
             onVideoFullscreen: @escaping (Bool) -> Void = { _ in }, onPinnedTabBarHeight: @escaping (CGFloat) -> Void = { _ in }) {
            self.settings = settings
            self.telemetry = telemetry
            self.listsManager = listsManager
            self.topicLists = topicLists
            self.slopBrain = slopBrain
            self.videoDownloader = videoDownloader
            self.onExternalLink = onExternalLink
            self.onActivePost = onActivePost
            self.onQuickBlockPost = onQuickBlockPost
            self.onCanGoBackChange = onCanGoBackChange
            self.onSelectPinnedList = onSelectPinnedList
            self.onVideoFullscreen = onVideoFullscreen
            self.onPinnedTabBarHeight = onPinnedTabBarHeight
        }
        func reportCanGoBack(_ value: Bool? = nil) {
            let path = webView?.url?.path ?? ""
            let isHome = path == "/home" || path == "/"
            let rawCanGoBack = value ?? webView?.canGoBack ?? false
            let newVal = !popupWebViews.isEmpty || (rawCanGoBack && !isHome)
            guard newVal != lastCanGoBack else { return }
            lastCanGoBack = newVal
            DispatchQueue.main.async { self.onCanGoBackChange(newVal) }
        }
        private func removePopup(_ top: WKWebView) {
            let container = top.superview
            top.removeFromSuperview()
            if let container, container !== webView, container !== webView?.superview {
                container.removeFromSuperview()
            }
        }
        func closeAllPopups() { while let top = popupWebViews.popLast() { removePopup(top) }; reportCanGoBack() }
        func handleBack() {
            if let top = popupWebViews.last {
                if top.canGoBack { top.goBack() } else { popupWebViews.removeLast(); removePopup(top) }
                reportCanGoBack()
                return
            }
            if let webView, webView.canGoBack { webView.goBack() } else if let home = URL(string: "https://x.com/home") { webView?.load(URLRequest(url: home)) }
            reportCanGoBack()
        }
        func handleHome() {
            closeAllPopups()
            if let home = URL(string: "https://x.com/home") { webView?.load(URLRequest(url: home)) }
            reportCanGoBack()
        }
        func runBackgroundSearch(_ req: TopicSearchRequest, configJSON: String) {
            stopBackgroundSearch()
            guard let hostView = webView?.superview else { return }
            var comps = URLComponents(string: "https://x.com/search")
            comps?.queryItems = [
                URLQueryItem(name: "q", value: req.query),
                URLQueryItem(name: "f", value: req.products.contains("Latest") ? "live" : "top")
            ]
            guard let url = comps?.url else { return }
            let bgConfig = WKWebViewConfiguration()
            bgConfig.websiteDataStore = .default()
            bgConfig.allowsInlineMediaPlayback = false
            bgConfig.mediaTypesRequiringUserActionForPlayback = .all
            bgConfig.defaultWebpagePreferences.allowsContentJavaScript = true
            let osVersion = UIDevice.current.systemVersion
            bgConfig.applicationNameForUserAgent = "Version/\(osVersion) Mobile/15E148 Safari/604.1"
            let controller = WKUserContentController()
            let pendingDict: [String: Any] = [
                "requestId": req.id,
                "query": req.query,
                "startedAt": Int(Date().timeIntervalSince1970 * 1000)
            ]
            let pendingJSON = (try? JSONSerialization.data(withJSONObject: pendingDict)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
            let seedScript = "try { window.sessionStorage.setItem('__xgate_pending_search', JSON.stringify(\(pendingJSON))); } catch (_) {}"
            if let jsURL = Bundle.main.url(forResource: "x-gate-filter", withExtension: "js"),
               let js = try? String(contentsOf: jsURL, encoding: .utf8) {
                let script = "\(seedScript)\nwindow.__XGATE_CONFIG__ = \(configJSON);\n\(js)"
                controller.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
            }
            let handler = WeakScriptMessageHandler()
            handler.owner = self
            controller.add(handler, name: "xGate")
            bgConfig.userContentController = controller
            let harvesterFrame = webView?.bounds ?? CGRect(x: 0, y: 0, width: 390, height: 844)
            let harvester = WKWebView(frame: harvesterFrame, configuration: bgConfig)
            harvester.alpha = 0.01
            harvester.isUserInteractionEnabled = false
            harvester.isAccessibilityElement = false
            harvester.accessibilityElementsHidden = true
            if let mainWV = webView {
                hostView.insertSubview(harvester, belowSubview: mainWV)
            } else {
                hostView.addSubview(harvester)
            }
            searchWebView = harvester
            harvester.load(URLRequest(url: url))
            searchTimeoutTask?.cancel()
            searchTimeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled else { return }
                self?.stopBackgroundSearch()
            }
        }

        func stopBackgroundSearch() {
            searchTimeoutTask?.cancel()
            searchTimeoutTask = nil
            guard let harvester = searchWebView else { return }
            harvester.stopLoading()
            harvester.configuration.userContentController.removeScriptMessageHandler(forName: "xGate")
            harvester.removeFromSuperview()
            searchWebView = nil
        }

        @objc func refresh(_ sender: UIRefreshControl) { webView?.reload() }

        private func scoreValue(_ body: [String: Any]) -> Double? {
            if let d = body["score"] as? Double { return d }
            if let n = body["score"] as? NSNumber { return n.doubleValue }
            if let i = body["score"] as? Int { return Double(i) }
            return nil
        }
        private func flagValue(_ value: Any?) -> Int {
            if let b = value as? Bool { return b ? 1 : 0 }
            if let n = value as? NSNumber { return n.intValue }
            if let i = value as? Int { return i }
            return 0
        }
        private func recordBlockedEvent(_ body: [String: Any]) {
            let reason = body["reason"] as? String ?? "slop"
            let category = body["category"] as? String ?? reason
            let surface = body["surface"] as? String ?? "unknown"
            if settings.totalBlocked == 0 { reportedBlockedTweetIDs.removeAll() }
            let rawTid = (body["tweetId"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let entryId = (body["entryId"] as? String ?? "")
            let tweetID = rawTid.isEmpty ? entryId : rawTid
            let handle = body["handle"] as? String ?? ""
            let snippet = body["snippet"] as? String ?? ""
            let score = scoreValue(body)
            let isBlue = flagValue(body["isBlue"])
            let isReply = flagValue(body["isReply"])
            let isRepost = flagValue(body["isRepost"])
            let hasMedia = flagValue(body["hasMedia"])
            let normalizedCategory = category.lowercased()
            let normalizedReason = reason.lowercased()
            // User-preference filters (repost/quote/reply/blue-reply/muted) are
            // not heuristic slop: keep them out of slopBlocked and out of the
            // heuristic engine so Prune/search rates stay accurate.
            let filterReasons: Set<String> = ["repost", "quote", "reply", "blue-reply", "muted"]
            let isMuted = normalizedCategory == "muted" || normalizedReason == "muted"
            let isFilter = normalizedCategory == "filter" || filterReasons.contains(normalizedReason)
            let statsCategory = (isMuted || isFilter) ? "clutter" : category
            let decision: String
            let engine: String
            if isMuted {
                decision = "muted"
                engine = "js_filter"
            } else if isFilter {
                decision = "filtered_\(normalizedReason)"
                engine = "js_filter"
            } else if normalizedCategory == "slop" {
                decision = "slop"
                engine = "heuristic"
            } else {
                decision = category
                engine = normalizedCategory.contains("heuristic") ? "heuristic" : "js_filter"
            }
            if !tweetID.isEmpty {
                let reportKey = "\(tweetID)|\(decision)|\(reason)"
                if reportedBlockedTweetIDs.contains(reportKey) { return }
                reportedBlockedTweetIDs.insert(reportKey)
                if reportedBlockedTweetIDs.count >= 4000 {
                    reportedBlockedTweetIDs.removeAll(keepingCapacity: true)
                }
            }
            settings.record(category: statsCategory, count: 1, reason: reason,
                            handle: handle, snippet: snippet, tweetId: tweetID,
                            score: score, surface: surface)
            telemetry.log(TelemetryEvent(
                ts: xgateWebTelemetryTimestamp(),
                device: TelemetryStore.deviceModelIdentifier(),
                app_version: xgateWebTelemetryAppVersion(),
                surface: surface,
                tweet_id: tweetID,
                handle: handle,
                is_blue: isBlue,
                is_reply: isReply,
                is_repost: isRepost,
                has_media: hasMedia,
                snippet: snippet,
                decision: decision,
                engine: engine,
                score: score ?? 0,
                reason: reason,
                latency_ms: 0,
                user_action: ""
            ), settings: settings)
        }
        private func activePost(from value: Any?) -> ActivePostContext? {
            guard let dictionary = value as? [String: Any],
                  let data = try? JSONSerialization.data(withJSONObject: dictionary) else { return nil }
            return try? JSONDecoder().decode(ActivePostContext.self, from: data)
        }
        func handle(_ message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame,
                  let host = message.frameInfo.request.url?.host?.lowercased(),
                  host == "x.com" || host.hasSuffix(".x.com") || host == "twitter.com" || host.hasSuffix(".twitter.com") else { return }
            guard let body = message.body as? [String: Any] else { return }
            if message.webView === searchWebView {
                if (body["type"] as? String) == "topicSearchResult" {
                    Task { @MainActor in
                        topicLists.handleSearchResult(body)
                        stopBackgroundSearch()
                    }
                }
                return
            }
            switch body["type"] as? String {
            case "blocked", "xgate-blocked":
                recordBlockedEvent(body)
            case "xgate-stats":
                guard let events = body["events"] as? [[String: Any]] else { return }
                for event in events { recordBlockedEvent(event) }
            case "userFeedback":
                let action = body["action"] as? String ?? "revealed_fp"
                let tweetID = body["tweetId"] as? String ?? body["entryId"] as? String ?? ""
                let handle = body["handle"] as? String ?? ""
                let reason = body["reason"] as? String ?? ""
                let source = body["source"] as? String ?? ""
                let surface = body["surface"] as? String ?? "unknown"
                telemetry.log(TelemetryEvent(
                    ts: xgateWebTelemetryTimestamp(),
                    device: TelemetryStore.deviceModelIdentifier(),
                    app_version: xgateWebTelemetryAppVersion(),
                    surface: surface,
                    tweet_id: tweetID,
                    handle: handle,
                    is_blue: 0,
                    is_reply: 0,
                    is_repost: 0,
                    has_media: 0,
                    snippet: body["snippet"] as? String ?? "",
                    decision: "user_feedback",
                    engine: source.isEmpty ? "ui" : source,
                    score: 0,
                    reason: reason,
                    latency_ms: 0,
                    user_action: action
                ), settings: settings)
            case "activePost":
                if body["post"] == nil || body["post"] is NSNull {
                    onActivePost(nil)
                } else if let post = activePost(from: body["post"]) {
                    onActivePost(post)
                }
            case "quickBlockPost":
                guard let post = activePost(from: body["post"]) else { return }
                onQuickBlockPost(post)
            case "downloadVideo":
                if let url = body["url"] as? String, !url.isEmpty {
                    let tweetId = body["tweetId"] as? String ?? ""
                    let handle = body["handle"] as? String ?? ""
                    let label = body["label"] as? String ?? "HD"
                    Task { @MainActor in
                        await videoDownloader.downloadAndSave(
                            urlString: url,
                            tweetId: tweetId,
                            handle: handle,
                            label: label,
                            saveToPhotos: true
                        )
                    }
                }
            case "videoFullscreen":
                onVideoFullscreen(body["active"] as? Bool ?? false)
            case "pinnedTabGeometry":
                if let bottom = body["tabBarBottom"] as? Double, bottom > 0 {
                    onPinnedTabBarHeight(CGFloat(bottom))
                } else if let n = body["tabBarBottom"] as? NSNumber, n.doubleValue > 0 {
                    onPinnedTabBarHeight(CGFloat(n.doubleValue))
                }
            case "selectPinnedList":
                let rawListId = body["listId"] as? String
                let listId: String? = (rawListId?.isEmpty == true) ? nil : rawListId
                let tabBarBottom = (body["tabBarBottom"] as? Double).map { CGFloat($0) } ?? (body["tabBarBottom"] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 56
                onSelectPinnedList(listId, tabBarBottom)
            case "topicSearchResult":
                Task { @MainActor in topicLists.handleSearchResult(body) }
            case "xListsResult":
                Task { @MainActor in topicLists.handleXListActionResult(body) }
            case "organicBatch":
                guard let raw = body["tweets"] as? [[String: Any]],
                      let data = try? JSONSerialization.data(withJSONObject: raw),
                      let decoded = try? JSONDecoder().decode([OrganicTweet].self, from: data) else { return }
                var followersByID: [String: Int] = [:]
                for item in raw {
                    if let id = item["id"] as? String, let followers = item["followers"] as? Int {
                        followersByID[id] = followers
                    }
                }
                let tweets = decoded.map { tweet -> OrganicTweet in
                    var tweet = tweet
                    if tweet.followers == nil, let followers = followersByID[tweet.id] { tweet.followers = followers }
                    return tweet
                }
                settings.ingestOrganicTweets(tweets)
                activeBatchTask?.cancel()
                activeBatchTask = Task { @MainActor in
                    let verdicts = await slopBrain.classifyBatch(tweets, settings: settings, telemetry: telemetry)
                    guard !Task.isCancelled else { return }
                    if !verdicts.isEmpty { pushVerdicts(verdicts) }
                }
            default:
                if let events = body["events"] as? [[String: Any]] { settings.record(events); return }
                if let reason = body["reason"] as? String {
                    settings.record([["reason": reason, "entryId": body["entryId"] as? String ?? "", "snippet": body["snippet"] as? String ?? ""]])
                }
            }
        }

        private func pushVerdicts(_ verdicts: [SlopVerdict]) {
            guard let data = try? JSONEncoder().encode(verdicts),
                  let json = String(data: data, encoding: .utf8) else { return }
            webView?.evaluateJavaScript("window.__xgateApplyVerdicts && window.__xgateApplyVerdicts(\(json));") { _, _ in }
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            guard webView === self.webView else { return }
            activeBatchTask?.cancel()
            activeBatchTask = nil
        }
        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { reportCanGoBack() }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            reportCanGoBack()
            refreshControl?.endRefreshing()
            webView.scrollView.refreshControl?.endRefreshing()
            guard webView === self.webView else { return }
            let extra = listsManager.aggregatedJSRules()
            let json = settings.jsConfigJSON(extraBlockedURLs: extra.blockedURLs, extraCosmeticCSS: extra.cosmeticCSS, extraMutedHandles: extra.mutedHandles, extraMutedKeywords: extra.mutedKeywords, pinnedLists: topicLists.localOnlyPinnedLists.map { ["id": $0.id, "name": $0.name] })
            lastConfigJSON = json
            lastPushedRevision = listsManager.rulesRevision
            lastConfigRevision = settings.configRevision
            lastPinnedListsKey = topicLists.localOnlyPinnedLists.map { "\($0.id):\($0.name)" }.joined(separator: ",")
            webView.evaluateJavaScript("window.__xgateUpdateConfig && window.__xgateUpdateConfig(\(json));") { _, _ in }
            if !didInitialXListSync, let path = webView.url?.path, path == "/home" || path == "/" {
                didInitialXListSync = true
                topicLists.syncFromX()
            }
        }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            reportCanGoBack()
            refreshControl?.endRefreshing()
            webView.scrollView.refreshControl?.endRefreshing()
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            reportCanGoBack()
            refreshControl?.endRefreshing()
            webView.scrollView.refreshControl?.endRefreshing()
        }
        private var popupWebViews: [WKWebView] = []
        @objc private func closeTopPopup() {
            if let top = popupWebViews.popLast() { removePopup(top) }
            reportCanGoBack()
        }
        func webViewDidClose(_ webView: WKWebView) {
            popupWebViews.removeAll { $0 === webView }
            removePopup(webView)
            reportCanGoBack()
        }
        func isAllowedHost(_ url: URL) -> Bool {
            let host = url.host?.lowercased() ?? ""
            return [
                "x.com", "twitter.com",
                "google.com", "accounts.google.com", "accounts.youtube.com",
                "gstatic.com", "googleusercontent.com",
                "apple.com", "appleid.apple.com", "icloud.com",
                "challenges.cloudflare.com", "arkoselabs.com",
                "hcaptcha.com", "recaptcha.net"
            ].contains { host == $0 || host.hasSuffix("." + $0) }
        }
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else { decisionHandler(.allow); return }
            if ["about", "data", "blob"].contains(url.scheme) { decisionHandler(.allow); return }
            guard url.scheme == "http" || url.scheme == "https" else { decisionHandler(.allow); return }
            let host = url.host?.lowercased() ?? ""
            if (host == "video.twimg.com" || host.hasSuffix(".video.twimg.com")) && url.pathExtension.lowercased() == "mp4" {
                if webView !== self.webView {
                    popupWebViews.removeAll { $0 === webView }
                    removePopup(webView)
                    reportCanGoBack()
                }
                decisionHandler(.cancel)
                Task { @MainActor in await videoDownloader.downloadAndSave(urlString: url.absoluteString, tweetId: "", handle: "", label: "HD", saveToPhotos: true) }
                return
            }
            // Keep all OAuth redirects inside popup webviews intact.
            if webView !== self.webView { decisionHandler(.allow); return }
            let isTcoRedirect = (host == "t.co" || host.hasSuffix(".t.co")) && navigationAction.navigationType != .linkActivated
            let allowed = isAllowedHost(url) || isTcoRedirect
            if allowed && navigationAction.navigationType != .linkActivated { decisionHandler(.allow); return }
            if !allowed { onExternalLink(url); decisionHandler(.cancel); return }
            decisionHandler(.allow)
        }
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            let url = navigationAction.request.url
            let isInline = url == nil || url?.scheme == "about" || (url.map { isAllowedHost($0) } ?? false) || webView !== self.webView
            if isInline {
                let osVersion = UIDevice.current.systemVersion
                configuration.applicationNameForUserAgent = "Version/\(osVersion) Mobile/15E148 Safari/604.1"
                configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
                let container = UIView(frame: webView.superview?.bounds ?? webView.bounds)
                container.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                container.backgroundColor = .black
                let child = WKWebView(frame: container.bounds, configuration: configuration)
                child.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                child.uiDelegate = self
                child.navigationDelegate = self
                child.backgroundColor = .black
                child.allowsBackForwardNavigationGestures = true
                container.addSubview(child)
                let close = UIButton(type: .system)
                close.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
                close.tintColor = .white
                close.backgroundColor = UIColor.black.withAlphaComponent(0.6)
                close.layer.cornerRadius = 22
                close.translatesAutoresizingMaskIntoConstraints = false
                close.addTarget(self, action: #selector(closeTopPopup), for: .touchUpInside)
                container.addSubview(close)
                NSLayoutConstraint.activate([
                    close.topAnchor.constraint(equalTo: container.safeAreaLayoutGuide.topAnchor, constant: 6),
                    close.trailingAnchor.constraint(equalTo: container.safeAreaLayoutGuide.trailingAnchor, constant: -10),
                    close.widthAnchor.constraint(equalToConstant: 44),
                    close.heightAnchor.constraint(equalToConstant: 44)
                ])
                (webView.superview ?? webView).addSubview(container)
                popupWebViews.append(child)
                reportCanGoBack()
                // Do NOT call child.load(...) here — WebKit natively loads navigationAction.request preserving window.opener & OAuth state.
                return child
            }
            if let url { onExternalLink(url) }
            return nil
        }
    }
}