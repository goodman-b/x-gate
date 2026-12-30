import Foundation
import SwiftUI
import UIKit
import SafariServices

private let xgateAmber = Color(red: 1.0, green: 0.65, blue: 0.0)

private struct CapsuleWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct ContentView: View {
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var settings = FilterSettings()
    @ObservedObject private var telemetry = TelemetryStore.shared
    @StateObject private var slopBrain = SlopBrain()
    @StateObject private var feedCurator = FeedCurator()
    @StateObject private var listsManager = FilterListsManager()
    @StateObject private var topicLists = TopicListsManager()
    @StateObject private var videoDownloader = VideoDownloader()
    @State private var activeSheet: ActiveSheet?
    @State private var reloadTrigger = 0
    @State private var selectedTab: ControlTab = .live
    @State private var navigateTarget: URL?
    @State private var canGoBack = false
    @State private var backTrigger = 0
    @State private var homeTrigger = 0
    @State private var selectedPinnedListID: String? = nil
    @State private var pinnedTabBarHeight: CGFloat = 56
    @State private var capsuleOffset: CGSize = .zero
    @State private var capsuleDragStart: CGSize = .zero
    @State private var isDraggingCapsule = false
    @State private var lastDragEndedAt: Date = .distantPast
    @State private var activePost: ActivePostContext? = nil
    @State private var hidePostID: String? = nil
    @State private var fallbackShareTask: Task<Void, Never>? = nil
    @State private var isVideoFullscreen = false
    @State private var measuredCapsuleWidth: CGFloat = 0
    @State private var islandDockedRight = true

    enum ActiveSheet: Identifiable, Equatable {
        case controlPlane(UUID)
        case postAction(ActivePostContext, UUID)
        case share(URL, UUID)
        case safari(URL, UUID)
        static func controlPlane() -> ActiveSheet { .controlPlane(UUID()) }
        static func postAction(_ post: ActivePostContext) -> ActiveSheet { .postAction(post, UUID()) }
        static func share(_ url: URL) -> ActiveSheet { .share(url, UUID()) }
        static func safari(_ url: URL) -> ActiveSheet { .safari(url, UUID()) }
        var id: String {
            switch self {
            case .controlPlane(let uuid): return "controlPlane-\(uuid.uuidString)"
            case .postAction(let post, let uuid): return "postAction-\(post.id)-\(uuid.uuidString)"
            case .share(let url, let uuid): return "share-\(url.absoluteString)-\(uuid.uuidString)"
            case .safari(let url, let uuid): return "safari-\(url.absoluteString)-\(uuid.uuidString)"
            }
        }
    }

    private static let capsuleSize = CGSize(width: 166, height: 44)
    private static let capsuleTrailing: CGFloat = 14
    private func capsuleBottom(in proxy: GeometryProxy) -> CGFloat {
        (verticalSizeClass == .compact || proxy.size.height < 500) ? 74 : 136
    }
    private var capsuleWidth: CGFloat {
        // Estimate for edge-snap / clamping: 10pt horizontal padding each side +
        // 34pt hit zones + 4pt spacing + 0.5pt dividers for the three always-on
        // primary buttons (Live, Lists, AI Brain), plus conditional buttons.
        var w = Self.capsuleSize.width
        if canGoBack || selectedPinnedListID != nil { w += 56 } // Back + divider
        if activePost != nil { w += 44 } // divider + post-action pill
        if let post = activePost, let videoUrl = post.videoUrl, !videoUrl.isEmpty { w += 44 } // divider + download pill
        return w
    }
    private var effectiveCapsuleWidth: CGFloat {
        measuredCapsuleWidth > 0 ? measuredCapsuleWidth : capsuleWidth
    }

    private func runIslandAction(_ action: () -> Void) {
        guard !isDraggingCapsule, Date().timeIntervalSince(lastDragEndedAt) >= 0.28 else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        action()
    }

    private func islandDivider() -> some View {
        Rectangle().fill(Color.white.opacity(0.24)).frame(width: 0.5, height: 16)
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                Color.black.ignoresSafeArea()
                XWebView(settings: settings, telemetry: telemetry, listsManager: listsManager, topicLists: topicLists, slopBrain: slopBrain, videoDownloader: videoDownloader, navigateTarget: $navigateTarget,
                         reloadTrigger: $reloadTrigger, hidePostID: $hidePostID, backTrigger: $backTrigger, homeTrigger: $homeTrigger, selectedPinnedListID: $selectedPinnedListID,
                         onActivePost: { activePost = $0 }, onSelectPinnedList: { id, height in selectedPinnedListID = id; pinnedTabBarHeight = height }, onQuickBlockPost: { activeSheet = .postAction($0) }, onCanGoBackChange: { canGoBack = $0 },
                         onVideoFullscreen: { active in isVideoFullscreen = active },
                         onPinnedTabBarHeight: { h in if h > 0 { pinnedTabBarHeight = h } }) { url in activeSheet = .safari(url) }
                    .ignoresSafeArea(edges: .bottom)
                if let activeList = topicLists.localOnlyPinnedLists.first(where: { $0.id == selectedPinnedListID }) {
                    NativeListTimelineBody(list: activeList, topicLists: topicLists, videoDownloader: videoDownloader, topInset: 8) { url in
                        selectedPinnedListID = nil
                        navigateTarget = url
                    }
                    .background(Color.black.ignoresSafeArea(edges: .bottom))
                    .padding(.top, max(56, pinnedTabBarHeight))
                    .transition(.opacity)
                }
                if !isVideoFullscreen { floatingIsland(in: proxy) }
            }
            .animation(.easeOut(duration: 0.18), value: isVideoFullscreen)
            .onPreferenceChange(CapsuleWidthKey.self) { width in
                if abs(width - measuredCapsuleWidth) > 0.5 { measuredCapsuleWidth = width }
            }
            .onChange(of: measuredCapsuleWidth) { _, _ in
                capsuleOffset = dockedCapsuleOffset(capsuleOffset, in: proxy)
                capsuleDragStart = capsuleOffset
            }
            .onAppear {
                if UserDefaults.standard.object(forKey: "xgate.islandOffsetX") != nil,
                   UserDefaults.standard.object(forKey: "xgate.islandOffsetY") != nil {
                    let restored = CGSize(width: UserDefaults.standard.double(forKey: "xgate.islandOffsetX"),
                                          height: UserDefaults.standard.double(forKey: "xgate.islandOffsetY"))
                    let dockedRight = UserDefaults.standard.object(forKey: "xgate.floatingIslandDockedRight") != nil
                        ? UserDefaults.standard.bool(forKey: "xgate.floatingIslandDockedRight")
                        : true
                    islandDockedRight = dockedRight
                    let baseLeft = proxy.size.width - Self.capsuleTrailing - effectiveCapsuleWidth
                    let leftOffset = Self.capsuleTrailing - baseLeft
                    let snapped = CGSize(width: dockedRight ? 0 : leftOffset, height: restored.height)
                    capsuleOffset = dockedCapsuleOffset(snapped, in: proxy)
                    capsuleDragStart = capsuleOffset
                }
            }
            .onChange(of: proxy.size) { _, _ in
                capsuleOffset = dockedCapsuleOffset(capsuleOffset, in: proxy)
                capsuleDragStart = capsuleOffset
            }
            .onChange(of: activePost) { _, _ in
                capsuleOffset = clampedCapsuleOffset(capsuleOffset, in: proxy)
                capsuleDragStart = capsuleOffset
            }
            .onChange(of: canGoBack) { _, _ in
                capsuleOffset = clampedCapsuleOffset(capsuleOffset, in: proxy)
                capsuleDragStart = capsuleOffset
            }
            .onChange(of: selectedPinnedListID) { _, _ in
                capsuleOffset = clampedCapsuleOffset(capsuleOffset, in: proxy)
                capsuleDragStart = capsuleOffset
            }
        }
        .overlay(alignment: .top) { toastOverlay }
        .animation(.snappy(duration: 0.25), value: videoDownloader.toastMessage)
        .onChange(of: videoDownloader.fallbackShareURL) { _, url in
            fallbackShareTask?.cancel()
            fallbackShareTask = nil
            guard let url else { return }
            fallbackShareTask = Task {
                try? await Task.sleep(for: .seconds(0.35))
                guard !Task.isCancelled, activeSheet == nil else { return }
                activeSheet = .share(url)
            }
        }
        .onChange(of: activeSheet) { _, _ in
            fallbackShareTask?.cancel()
            fallbackShareTask = nil
        }
        .onChange(of: topicLists.localOnlyPinnedLists.map(\.id)) { _, _ in
            if let selectedPinnedListID, !topicLists.localOnlyPinnedLists.contains(where: { $0.id == selectedPinnedListID }) {
                self.selectedPinnedListID = nil
            }
        }
        .onChange(of: homeTrigger) { _, _ in selectedPinnedListID = nil }
        .onChange(of: scenePhase) { _, newPhase in
            let active = (newPhase == .active)
            slopBrain.isAppActive = active
            if !active {
                slopBrain.cancelActiveBatch()
                telemetry.flushPendingWrites()
                settings.flushDeferredCounters()
            }
        }
        .task {
            slopBrain.refreshAppleIntelligenceStatus()
            if listsManager.subscriptions.contains(where: { $0.enabled && $0.lastUpdated == nil }) {
                await listsManager.refreshAllEnabled()
            } else {
                await listsManager.recompileWebKitRules()
            }
        }
        .sheet(item: $activeSheet, onDismiss: { videoDownloader.clearFallbackShare(); videoDownloader.fallbackShareURL = nil }) { sheet in
            switch sheet {
            case .controlPlane(_):
                ControlPlaneView(settings: settings, telemetry: telemetry, listsManager: listsManager, topicLists: topicLists, slopBrain: slopBrain, feedCurator: feedCurator, videoDownloader: videoDownloader,
                                 selectedTab: $selectedTab,
                                 reload: { reloadTrigger += 1 },
                                 onOpenURL: { url in navigateTarget = url })
            case .postAction(let post, _):
                PostActionSheet(post: post, settings: settings, telemetry: telemetry, videoDownloader: videoDownloader, onHidePost: { id in hidePostID = id })
            case .share(let url, _):
                ActivityShareSheet(url: url, onComplete: { activeSheet = nil; videoDownloader.clearFallbackShare(); videoDownloader.fallbackShareURL = nil })
            case .safari(let url, _):
                SafariView(url: url)
            }
        }
    }

    @ViewBuilder
    private func floatingIsland(in proxy: GeometryProxy) -> some View {
        HStack(spacing: 4) {
            if canGoBack || selectedPinnedListID != nil {
                Button {
                    runIslandAction {
                        if selectedPinnedListID != nil { selectedPinnedListID = nil } else { backTrigger += 1 }
                    }
                } label: {
                    Text("‹ Back").font(.caption.bold())
                }
                .buttonStyle(.plain)
                .frame(minWidth: 34, minHeight: 36).contentShape(Rectangle())
                .contextMenu { Button("Go Home") { runIslandAction { homeTrigger += 1 } } }
                .onLongPressGesture { runIslandAction { homeTrigger += 1 } }
                .accessibilityLabel("Back")
                islandDivider()
            }
            Button {
                runIslandAction { selectedTab = .live; activeSheet = .controlPlane() }
            } label: {
                HStack(spacing: 4) {
                    Circle()
                        .fill(settings.enabled ? Color.green : xgateAmber)
                        .frame(width: 7, height: 7)
                        .shadow(color: (settings.enabled ? Color.green : xgateAmber).opacity(0.7), radius: 4)
                    Text("🛡️").font(.caption)
                    Text("\(settings.totalBlocked)")
                        .font(.caption.bold()).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.75)
                }
            }
            .buttonStyle(.plain)
            .frame(minWidth: 34, minHeight: 36).contentShape(Rectangle())
            .accessibilityIdentifier("openControlPlane")
            .accessibilityLabel("xtrmntr Live controls, \(settings.totalBlocked) blocked")
            islandDivider()
            Button {
                runIslandAction { selectedTab = .lists; activeSheet = .controlPlane() }
            } label: {
                Image(systemName: "list.bullet.rectangle").font(.caption.bold())
            }
            .buttonStyle(.plain)
            .frame(minWidth: 34, minHeight: 36).contentShape(Rectangle())
            .accessibilityIdentifier("openListsTab")
            .accessibilityLabel("Follow Lists and Prune")
            islandDivider()
            Button {
                runIslandAction { selectedTab = .aiBrain; activeSheet = .controlPlane() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles").font(.caption.bold())
                    if slopBrain.isClassifying {
                        ProgressView().scaleEffect(0.55).frame(width: 14, height: 14)
                    }
                }
            }
            .buttonStyle(.plain)
            .frame(minWidth: 34, minHeight: 36).contentShape(Rectangle())
            .accessibilityIdentifier("openAIBrainTab")
            .accessibilityLabel("AI controls")
            if activePost != nil {
                islandDivider()
                    .transition(.opacity)
                Button {
                    runIslandAction { if let post = activePost { activeSheet = .postAction(post) } }
                } label: {
                    Image(systemName: "nosign")
                        .font(.caption.bold())
                        .foregroundStyle(.red)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Color.red.opacity(0.14)))
                }
                .buttonStyle(.plain)
                .frame(minWidth: 34, minHeight: 36).contentShape(Rectangle())
                .transition(.opacity.combined(with: .scale))
                .accessibilityLabel("Inspect or hide this post")
            }
            if let post = activePost, let videoUrl = post.videoUrl, !videoUrl.isEmpty {
                islandDivider()
                    .transition(.opacity)
                Button {
                    runIslandAction {
                        Task { await videoDownloader.downloadAndSave(urlString: videoUrl, tweetId: post.id, handle: post.handle, label: post.videoLabel ?? "HD", saveToPhotos: true) }
                    }
                } label: {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.caption.bold())
                        .foregroundStyle(.blue)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Color.blue.opacity(0.14)))
                }
                .buttonStyle(.plain)
                .frame(minWidth: 34, minHeight: 36).contentShape(Rectangle())
                .transition(.opacity.combined(with: .scale))
                .accessibilityLabel("Download video")
                .accessibilityIdentifier("downloadVideo.capsule")
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .fixedSize()
        .frame(height: Self.capsuleSize.height)
        .background(Capsule().fill(Color.black.opacity(0.5)))
        .background(.ultraThinMaterial, in: Capsule())
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: CapsuleWidthKey.self, value: geo.size.width)
            }
        )
        .overlay(Capsule().stroke(Color.white.opacity(isDraggingCapsule ? 0.55 : 0.22), lineWidth: isDraggingCapsule ? 1 : 0.5))
        .shadow(color: isDraggingCapsule ? Color.white.opacity(0.25) : .black.opacity(0.45), radius: isDraggingCapsule ? 16 : 12, y: 4)
        .animation(.snappy(duration: 0.2), value: activePost?.videoUrl)
        .scaleEffect(isDraggingCapsule ? 1.04 : 1.0)
        .offset(capsuleOffset)
        .simultaneousGesture(
            DragGesture(minimumDistance: 14)
                .onChanged { value in
                    if !isDraggingCapsule {
                        isDraggingCapsule = true
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                    let proposed = CGSize(
                        width: capsuleDragStart.width + value.translation.width,
                        height: capsuleDragStart.height + value.translation.height
                    )
                    capsuleOffset = clampedCapsuleOffset(proposed, in: proxy)
                }
                .onEnded { value in
                    let proposed = CGSize(
                        width: capsuleDragStart.width + value.translation.width,
                        height: capsuleDragStart.height + value.translation.height
                    )
                    let clamped = clampedCapsuleOffset(proposed, in: proxy)
                    // PiP-style horizontal edge snap: symmetric 14pt margin on nearest screen edge.
                    let baseLeft = proxy.size.width - Self.capsuleTrailing - effectiveCapsuleWidth
                    let centerX = baseLeft + clamped.width + effectiveCapsuleWidth / 2
                    let leftOffset = Self.capsuleTrailing - baseLeft
                    let rightOffset: CGFloat = 0
                    let dockRight = centerX >= proxy.size.width / 2
                    let snapped = CGSize(width: dockRight ? rightOffset : leftOffset, height: clamped.height)
                    islandDockedRight = dockRight
                    isDraggingCapsule = false
                    lastDragEndedAt = Date()
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                        capsuleOffset = snapped
                        capsuleDragStart = snapped
                    }
                    UserDefaults.standard.set(snapped.width, forKey: "xgate.islandOffsetX")
                    UserDefaults.standard.set(snapped.height, forKey: "xgate.islandOffsetY")
                    UserDefaults.standard.set(islandDockedRight, forKey: "xgate.floatingIslandDockedRight")
                }
        )
        .padding(.trailing, Self.capsuleTrailing)
        .padding(.bottom, capsuleBottom(in: proxy))
        .accessibilityElement(children: .contain)
        .accessibilityHint("Drag to reposition")
    }

    @ViewBuilder
    private var toastOverlay: some View {
        VStack(spacing: 8) {
            if let msg = videoDownloader.toastMessage {
                HStack(spacing: 8) {
                    if videoDownloader.isDownloading {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: videoDownloader.toastIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(videoDownloader.toastIsError ? Color.red : Color.green)
                    }
                    Text(msg).font(.caption.bold()).foregroundStyle(.white).lineLimit(2)
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Color.black.opacity(0.55), in: Capsule())
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.45), radius: 12, y: 4)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .padding(.top, 12)
    }

    private func clampedCapsuleOffset(_ proposed: CGSize, in proxy: GeometryProxy) -> CGSize {
        let baseLeft = proxy.size.width - Self.capsuleTrailing - effectiveCapsuleWidth
        let baseTop = proxy.size.height - capsuleBottom(in: proxy) - Self.capsuleSize.height
        let baseRight = baseLeft + effectiveCapsuleWidth
        let baseBottom = baseTop + Self.capsuleSize.height
        let minX = Self.capsuleTrailing - baseLeft
        let maxX = proxy.size.width - Self.capsuleTrailing - baseRight
        let minY = (verticalSizeClass == .compact || proxy.size.height < 500 ? CGFloat(16) : CGFloat(60)) - baseTop
        let maxY = proxy.size.height - 12 - baseBottom
        return CGSize(
            width: min(max(proposed.width, min(minX, maxX)), max(minX, maxX)),
            height: min(max(proposed.height, min(minY, maxY)), max(minY, maxY))
        )
    }

    private func dockedCapsuleOffset(_ proposed: CGSize, in proxy: GeometryProxy) -> CGSize {
        let clamped = clampedCapsuleOffset(proposed, in: proxy)
        let baseLeft = proxy.size.width - Self.capsuleTrailing - effectiveCapsuleWidth
        let snappedX: CGFloat = islandDockedRight ? 0 : Self.capsuleTrailing - baseLeft
        return clampedCapsuleOffset(CGSize(width: snappedX, height: clamped.height), in: proxy)
    }
}

struct SafariURL: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

struct SafariView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}