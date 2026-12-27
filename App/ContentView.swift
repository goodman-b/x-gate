import Foundation
import SwiftUI
import SafariServices

private let xgateAmber = Color(red: 1.0, green: 0.65, blue: 0.0)

struct ContentView: View {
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
    @State private var capsuleOffset: CGSize = .zero
    @State private var capsuleDragStart: CGSize = .zero
    @State private var activePost: ActivePostContext? = nil
    @State private var hidePostID: String? = nil
    @State private var fallbackShareTask: Task<Void, Never>? = nil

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

    private static let capsuleSize = CGSize(width: 172, height: 38)
    private static let capsuleTrailing: CGFloat = 14
    private static let capsuleBottom: CGFloat = 136
    private var capsuleWidth: CGFloat {
        var w = Self.capsuleSize.width
        if canGoBack { w += 62 }
        if activePost != nil { w += 42 }
        if let post = activePost, let videoUrl = post.videoUrl, !videoUrl.isEmpty { w += 42 }
        return w
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                Color.black.ignoresSafeArea()
                XWebView(settings: settings, telemetry: telemetry, listsManager: listsManager, topicLists: topicLists, slopBrain: slopBrain, videoDownloader: videoDownloader, navigateTarget: $navigateTarget,
                         reloadTrigger: $reloadTrigger, hidePostID: $hidePostID, backTrigger: $backTrigger, homeTrigger: $homeTrigger,
                         onActivePost: { activePost = $0 }, onQuickBlockPost: { activeSheet = .postAction($0) }, onCanGoBackChange: { canGoBack = $0 }) { url in activeSheet = .safari(url) }
                    .ignoresSafeArea(edges: .bottom)
                if let activeList = topicLists.pinnedLists.first(where: { $0.id == selectedPinnedListID }) {
                    NativeListTimelineBody(list: activeList, topicLists: topicLists, videoDownloader: videoDownloader, topInset: 54) { url in
                        selectedPinnedListID = nil
                        navigateTarget = url
                    }
                    .background(Color.black.ignoresSafeArea())
                    .transition(.opacity)
                }
                HStack(spacing: 7) {
                    if canGoBack {
                        Button { backTrigger += 1 } label: {
                            Text("‹ Back").font(.caption.bold())
                        }
                        .buttonStyle(.plain)
                        .contextMenu { Button("Go Home") { homeTrigger += 1 } }
                        .onLongPressGesture { homeTrigger += 1 }
                        .accessibilityLabel("Back")
                        Rectangle().fill(Color.white.opacity(0.24)).frame(width: 0.5, height: 14)
                    }
                    Button {
                        selectedTab = .live
                        activeSheet = .controlPlane()
                    } label: {
                        HStack(spacing: 7) {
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
                    .accessibilityIdentifier("openControlPlane")
                    .accessibilityLabel("xtrmntr Live controls, \(settings.totalBlocked) blocked")
                    Rectangle().fill(Color.white.opacity(0.24)).frame(width: 0.5, height: 14)
                    if activePost != nil {
                        Button {
                            if let post = activePost { activeSheet = .postAction(post) }
                        } label: {
                            Image(systemName: "nosign")
                                .font(.caption.bold())
                                .foregroundStyle(.red)
                                .frame(width: 22, height: 22)
                                .background(Circle().fill(Color.red.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                        .transition(.opacity.combined(with: .scale))
                        .accessibilityLabel("Inspect or hide this post")
                        Rectangle().fill(Color.white.opacity(0.24)).frame(width: 0.5, height: 14)
                            .transition(.opacity)
                    }
                    if let post = activePost, let videoUrl = post.videoUrl, !videoUrl.isEmpty {
                        Button {
                            Task { await videoDownloader.downloadAndSave(urlString: videoUrl, tweetId: post.id, handle: post.handle, label: post.videoLabel ?? "HD", saveToPhotos: true) }
                        } label: {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.caption.bold())
                                .foregroundStyle(.blue)
                                .frame(width: 22, height: 22)
                                .background(Circle().fill(Color.blue.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                        .transition(.opacity.combined(with: .scale))
                        .accessibilityLabel("Download video")
                        .accessibilityIdentifier("downloadVideo.capsule")
                        Rectangle().fill(Color.white.opacity(0.24)).frame(width: 0.5, height: 14)
                            .transition(.opacity)
                    }
                    Button {
                        selectedTab = .live
                        activeSheet = .controlPlane()
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "sparkles").font(.caption.bold())
                            if slopBrain.isClassifying {
                                ProgressView().scaleEffect(0.55).frame(width: 14, height: 14)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("AI controls")
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .fixedSize()
                .frame(height: Self.capsuleSize.height)
                .background(Capsule().fill(Color.black.opacity(0.5)))
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.45), radius: 12, y: 4)
                .animation(.snappy(duration: 0.2), value: activePost?.videoUrl)
                .offset(capsuleOffset)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 12)
                        .onChanged { value in
                            let proposed = CGSize(
                                width: capsuleDragStart.width + value.translation.width,
                                height: capsuleDragStart.height + value.translation.height
                            )
                            capsuleOffset = clampedCapsuleOffset(proposed, in: proxy)
                        }
                        .onEnded { _ in capsuleDragStart = capsuleOffset }
                )
                .padding(.trailing, Self.capsuleTrailing)
                .padding(.bottom, Self.capsuleBottom)
                .accessibilityElement(children: .contain)
                .accessibilityHint("Drag to reposition")
            }
            .onChange(of: proxy.size) { _, _ in
                capsuleOffset = clampedCapsuleOffset(capsuleOffset, in: proxy)
                capsuleDragStart = capsuleOffset
            }
            .onChange(of: activePost) { _, _ in
                capsuleOffset = clampedCapsuleOffset(capsuleOffset, in: proxy)
                capsuleDragStart = capsuleOffset
            }
        }
        .overlay(alignment: .top) {
            VStack(spacing: 8) {
                if !topicLists.pinnedLists.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            Button { selectedPinnedListID = nil } label: {
                                Label("Home", systemImage: "house.fill").font(.caption.bold())
                                    .foregroundStyle(selectedPinnedListID == nil ? .white : .secondary)
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                                    .background((selectedPinnedListID == nil ? Color.blue : Color.white).opacity(selectedPinnedListID == nil ? 0.9 : 0.07), in: Capsule())
                                    .overlay(Capsule().stroke(selectedPinnedListID == nil ? Color.blue : Color.white.opacity(0.15), lineWidth: 0.5))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("pinnedTimeline.home")
                            ForEach(topicLists.pinnedLists) { list in
                                Button { selectedPinnedListID = list.id } label: {
                                    Label(list.name, systemImage: "pin.fill").font(.caption.bold())
                                        .foregroundStyle(selectedPinnedListID == list.id ? .white : .secondary)
                                        .padding(.horizontal, 12).padding(.vertical, 8)
                                        .background((selectedPinnedListID == list.id ? Color.blue : Color.white).opacity(selectedPinnedListID == list.id ? 0.9 : 0.07), in: Capsule())
                                        .overlay(Capsule().stroke(selectedPinnedListID == list.id ? Color.blue : Color.white.opacity(0.15), lineWidth: 0.5))
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("pinnedTimeline.\(list.id)")
                            }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 6)
                    }
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.45), radius: 12, y: 4)
                }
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
        .onChange(of: topicLists.pinnedLists.map(\.id)) { _, _ in
            if let selectedPinnedListID, !topicLists.pinnedLists.contains(where: { $0.id == selectedPinnedListID }) {
                self.selectedPinnedListID = nil
            }
        }
        .onChange(of: homeTrigger) { _, _ in selectedPinnedListID = nil }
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

    private func clampedCapsuleOffset(_ proposed: CGSize, in proxy: GeometryProxy) -> CGSize {
        let baseLeft = proxy.size.width - Self.capsuleTrailing - capsuleWidth
        let baseTop = proxy.size.height - Self.capsuleBottom - Self.capsuleSize.height
        let baseRight = baseLeft + capsuleWidth
        let baseBottom = baseTop + Self.capsuleSize.height
        let minX = proxy.safeAreaInsets.leading + 8 - baseLeft
        let maxX = proxy.size.width - proxy.safeAreaInsets.trailing - 8 - baseRight
        let minY = proxy.safeAreaInsets.top + 8 - baseTop
        let maxY = proxy.size.height - proxy.safeAreaInsets.bottom - 8 - baseBottom
        return CGSize(
            width: min(max(proposed.width, min(minX, maxX)), max(minX, maxX)),
            height: min(max(proposed.height, min(minY, maxY)), max(minY, maxY))
        )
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