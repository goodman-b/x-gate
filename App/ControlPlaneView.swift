import Foundation
import SwiftUI
import UIKit

private func xgateControlTelemetryTimestamp() -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
    return formatter.string(from: Date())
}

private func xgateControlTelemetryAppVersion() -> String {
    let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
    let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
    return build.map { "\(version) (\($0))" } ?? version
}

struct IdentifiableURL: Identifiable {
    let id = UUID()
    let url: URL

    init(url: URL) {
        self.url = url
    }
}

struct ActivityShareSheet: UIViewControllerRepresentable {
    let url: URL
    var onComplete: (() -> Void)? = nil

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        vc.completionWithItemsHandler = { _, _, _, _ in DispatchQueue.main.async { onComplete?() } }
        return vc
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

private let xgateAmber = Color(red: 1.0, green: 0.65, blue: 0.0)

enum ControlTab: Int, CaseIterable, Identifiable {
    case live, filters, lists, aiBrain, digest
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .live: return "Live"
        case .filters: return "Filters"
        case .lists: return "Lists"
        case .aiBrain: return "AI Brain"
        case .digest: return "Digest"
        }
    }
}

private enum RuleExpiry: String, CaseIterable, Identifiable {
    case forever, h24, d7, d30
    var id: String { rawValue }
    var label: String {
        switch self {
        case .forever: return "Forever"
        case .h24: return "24h"
        case .d7: return "7d"
        case .d30: return "30d"
        }
    }
    var hours: Int? {
        switch self {
        case .forever: return nil
        case .h24: return 24
        case .d7: return 24 * 7
        case .d30: return 24 * 30
        }
    }
}

// MARK: - Shared dark card

struct FeatureInfoButton: View {
    let title: String
    let message: String
    @State private var showInfo = false
    var body: some View {
        Button { showInfo.toggle() } label: {
            Image(systemName: "info.circle")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(minWidth: 28, minHeight: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Info: \(title)")
        .popover(isPresented: $showInfo, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.subheadline.bold())
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: 280, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .preferredColorScheme(.dark)
            .presentationCompactAdaptation(.popover)
        }
    }
}

struct CardSection<Content: View>: View {
    var title: String?
    var icon: String?
    var info: String? = nil
    @ViewBuilder var content: () -> Content
    init(title: String? = nil, icon: String? = nil, info: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title; self.icon = icon; self.info = info; self.content = content
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                HStack(spacing: 8) {
                    if let icon { Image(systemName: icon).font(.subheadline.bold()).foregroundStyle(xListsBlue) }
                    Text(title).font(.headline).foregroundStyle(.white)
                    Spacer(minLength: 4)
                    if let info { FeatureInfoButton(title: title, message: info) }
                }
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(xListsCard, in: RoundedRectangle(cornerRadius: xListsRadius))
        .overlay(RoundedRectangle(cornerRadius: xListsRadius).stroke(xListsHairline, lineWidth: 0.5))
    }
}

private struct IconToggle: View {
    let icon: String; let title: String; let subtitle: String
    @Binding var isOn: Bool
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.subheadline).foregroundStyle(.secondary)
                .frame(width: 32, height: 32)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.85)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(2).minimumScaleFactor(0.9)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: $isOn).labelsHidden().tint(.green)
        }
        .accessibilityLabel(title).accessibilityHint(subtitle)
    }
}

private func xgateRelative(_ date: Date?) -> String {
    guard let date else { return "Not fetched yet" }
    return RelativeDateTimeFormatter().localizedString(for: date, relativeTo: Date())
}

private func xgateRuleCount(_ count: Int) -> String {
    guard count >= 1_000 else { return "\(count) rules" }
    let rounded = (Double(count) / 100).rounded() / 10
    let value = rounded.rounded(.towardZero) == rounded
        ? String(Int(rounded))
        : String(format: "%.1f", rounded)
    return "\(value)k rules"
}

private func xgateListStatus(_ sub: FilterListSubscription) -> (label: String, tint: Color) {
    if let error = sub.lastError, !error.isEmpty { return ("Error", .red) }
    if !sub.enabled { return ("Paused", xgateAmber) }
    if sub.lastUpdated == nil { return ("Pending", xgateAmber) }
    return ("Active", .green)
}

// MARK: - Control Plane

struct ControlPlaneView: View {
    @ObservedObject var settings: FilterSettings
    @ObservedObject var telemetry: TelemetryStore
    @ObservedObject var listsManager: FilterListsManager
    @ObservedObject var topicLists: TopicListsManager
    @ObservedObject var slopBrain: SlopBrain
    @ObservedObject var feedCurator: FeedCurator
    let videoDownloader: VideoDownloader
    @Binding var selectedTab: ControlTab
    var reload: () -> Void
    var onOpenURL: (URL) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @FocusState private var isInputFocused: Bool
    @State private var isTestingSync = false
    @State private var actionedEventIDs: [String: String] = [:]
    @State private var addHandleNotes: [String: String] = [:]
    @State private var duplicateAddNote = ""
    @State private var nativeFeedList: TopicFollowList?
    @State private var judgeResult = ""

    var body: some View {
        NavigationStack {
            TabView(selection: $selectedTab) {
                liveTab.tabItem { Label("Live", systemImage: "waveform") }.tag(ControlTab.live)
                filtersTab.tabItem { Label("Filters", systemImage: "line.3.horizontal.decrease.circle") }.tag(ControlTab.filters)
                listsTab.tabItem { Label("Lists", systemImage: "list.bullet.rectangle") }.tag(ControlTab.lists)
                aiBrainTab.tabItem { Label("AI Brain", systemImage: "brain") }.tag(ControlTab.aiBrain)
                digestTab.tabItem { Label("Digest", systemImage: "sparkles") }.tag(ControlTab.digest)
            }
            .navigationTitle(selectedTab.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { isInputFocused = false }
                }
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("Home") {
                        if let url = URL(string: "https://x.com/home") { onOpenURL(url) }
                        dismiss()
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(xListsBlue)
    }

    // MARK: - Live

    @State private var shareFileURL: URL?
    @State private var shareSheetItem: IdentifiableURL?

    private func presentShareSheet(_ url: URL?) {
        guard let url else { return }
        shareFileURL = url
        shareSheetItem = IdentifiableURL(url: url)
    }

    private struct PresetInfo { let preset: FilterPreset; let icon: String; let caption: String; let tint: Color }
    private var presetInfos: [PresetInfo] {
        [
            .init(preset: .balanced, icon: "shield.lefthalf.filled", caption: "Ads & obvious slop", tint: .blue),
            .init(preset: .strict, icon: "shield.fill", caption: "Max slop & clutter", tint: .orange),
            .init(preset: .purist, icon: "leaf.fill", caption: "Following only", tint: .green),
            .init(preset: .bypass, icon: "pause.circle.fill", caption: "Pause filtering", tint: xgateAmber),
        ]
    }

    private var isFullyLocal: Bool {
        !settings.isJudgeConfigured && settings.byoBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && settings.telemetryEndpointURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    @ViewBuilder private var fullyLocalBadge: some View {
        if isFullyLocal {
            Text("100% Local \u{00B7} On-Device").font(.caption2.bold()).foregroundStyle(.green)
                .padding(.horizontal, 8).padding(.vertical, 4).background(Color.green.opacity(0.15), in: Capsule())
                .overlay(Capsule().stroke(Color.green.opacity(0.4), lineWidth: 0.5))
        }
    }

    private var liveTab: some View {
        ScrollView {
            VStack(spacing: 14) {
                // Hero
                HStack(spacing: 14) {
                    Image(systemName: settings.enabled ? "shield.checkered" : "pause.circle.fill")
                        .font(.system(size: 26)).foregroundStyle(settings.enabled ? .green : xgateAmber)
                        .frame(width: 44, height: 44)
                        .background((settings.enabled ? Color.green : xgateAmber).opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(settings.enabled ? "xtrmntr Active" : "Bypassed")
                            .font(.headline).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
                        Text("\(listsManager.totalActiveRules) list rules · \(slopBrain.activeBackendLabel)")
                            .font(.caption).foregroundStyle(.secondary)
                            .lineLimit(2)
                        fullyLocalBadge
                        if slopBrain.isClassifying { ProgressView().scaleEffect(0.7) }
                    }
                    Spacer(minLength: 8)
                    Button { reload() } label: {
                        Image(systemName: "arrow.clockwise").font(.subheadline.bold())
                            .frame(width: 36, height: 36)
                            .background(Color(white: 0.18), in: Circle())
                    }
                    .accessibilityLabel("Reload feed")
                }
                .padding(16)
                .background(xListsCard, in: RoundedRectangle(cornerRadius: xListsRadius))
                .overlay(RoundedRectangle(cornerRadius: xListsRadius).stroke(xListsHairline, lineWidth: 0.5))

                // Presets 2x2
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 10)], spacing: 10) {
                    ForEach(presetInfos, id: \.preset) { info in
                        let active = settings.activePreset == info.preset
                        Button { settings.applyPreset(info.preset) } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                Image(systemName: info.icon).font(.title3)
                                    .foregroundStyle(active ? info.tint : Color.secondary)
                                    .frame(width: 34, height: 34)
                                    .background((active ? info.tint.opacity(0.15) : Color.white.opacity(0.06)), in: RoundedRectangle(cornerRadius: 10))
                                Text(info.preset.displayName).font(.headline).foregroundStyle(.white)
                                    .lineLimit(1).minimumScaleFactor(0.85)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(info.caption).font(.caption).foregroundStyle(.secondary)
                                    .lineLimit(2).minimumScaleFactor(0.9)
                                    .frame(maxWidth: .infinity, minHeight: 28, alignment: .topLeading)
                            }
                            .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: xListsRadius).fill(active ? info.tint.opacity(0.12) : xListsCard))
                            .overlay(RoundedRectangle(cornerRadius: xListsRadius).stroke(active ? info.tint.opacity(0.65) : xListsHairline, lineWidth: active ? 1 : 0.5))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .animation(.snappy(duration: 0.2), value: settings.activePreset)

                // KPI 4 tiles
                CardSection(title: "This Session", icon: "chart.bar") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                        kpiTile("Ads", settings.adsBlocked, .red)
                        kpiTile("Clutter", settings.clutterBlocked, .blue)
                        kpiTile("Slop", settings.slopBlocked, .orange)
                        kpiTile("AI Slop", settings.aiSlopBlocked, .purple)
                    }
                    HStack {
                        Text("Trackers: \(settings.trackersBlocked) · Lifetime: \(settings.lifetimeTotalBlocked)")
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        Spacer()
                        Button("Clear") { settings.clearStats() }.font(.caption.bold()).foregroundStyle(.secondary)
                    }
                }

                CardSection(title: "Telemetry & Evaluation", icon: "chart.bar.doc.horizontal", info: "On-device counts of logged decisions, sync status, and false positives/negatives. Nothing leaves your phone unless you set a sync endpoint.") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                        kpiTile("Logged", telemetry.summary.totalEvents, .blue)
                        kpiTile("Pending", telemetry.unsyncedCount, telemetry.unsyncedCount > 0 ? xgateAmber : .green)
                        kpiTile("AI ms", telemetryAILatencyText, .purple)
                        kpiTile("FP / FN", "\(telemetry.summary.falsePositives) / \(telemetry.summary.falseNegatives)", .orange)
                    }
                    if surfaceMetrics.isEmpty {
                        Text("No telemetry events yet").font(.caption).foregroundStyle(.secondary)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(surfaceMetrics) { surface in
                                    Text("\(surface.label) \(surface.count)")
                                        .font(.caption2.bold()).foregroundStyle(xListsBlue).monospacedDigit()
                                        .padding(.horizontal, 9).padding(.vertical, 5)
                                        .background(Color.white.opacity(0.08), in: Capsule())
                                        .overlay(Capsule().stroke(xListsHairline, lineWidth: 0.5))
                                }
                                if searchEventCount > 0 {
                                    Text(String(format: "Search slop %.0f%%", telemetry.summary.searchSlopRate * 100))
                                        .font(.caption2.bold()).foregroundStyle(.secondary).monospacedDigit()
                                        .padding(.horizontal, 9).padding(.vertical, 5)
                                        .background(Color.white.opacity(0.08), in: Capsule())
                                        .overlay(Capsule().stroke(xListsHairline, lineWidth: 0.5))
                                }
                            }
                        }
                    }
                    HStack(spacing: 10) {
                        Button { presentShareSheet(telemetry.exportPortableJSONFile()) } label: {
                            Label("JSON", systemImage: "square.and.arrow.up")
                                .font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.85)
                                .frame(maxWidth: .infinity, minHeight: 38)
                        }
                        .buttonStyle(XListCompactSecondaryButtonStyle())
                        Button { presentShareSheet(telemetry.exportJSONLFile()) } label: {
                            Label("JSONL", systemImage: "doc.text")
                                .font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.85)
                                .frame(maxWidth: .infinity, minHeight: 38)
                        }
                        .buttonStyle(XListCompactSecondaryButtonStyle())
                    }
                    DisclosureGroup("Remote Sync & Options") {
                        VStack(alignment: .leading, spacing: 12) {
                            Toggle("Collect Local Telemetry", isOn: $settings.telemetryEnabled)
                            Toggle("Include Post Snippets", isOn: $settings.telemetryIncludeSnippets)
                            TextField("Endpoint URL (ClickHouse :8123 or Webhook)", text: $settings.telemetryEndpointURL)
                                .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                                .focused($isInputFocused)
                                .xListDarkField()
                            TextField("Username (optional)", text: $settings.telemetryUser)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                                .focused($isInputFocused)
                                .xListDarkField()
                            SecureField("", text: $settings.telemetrySecret, prompt: Text("Password / Token (Keychain)").foregroundColor(.white.opacity(0.65)))
                                .xListDarkField().focused($isInputFocused)
                            Toggle("Auto-Sync Every 15 Events", isOn: $settings.telemetryAutoSync)
                            HStack(spacing: 10) {
                                Button("Test") {
                                    guard !isTestingSync && !telemetry.isSyncing else { return }
                                    isTestingSync = true
                                    Task {
                                        let status = await telemetry.testEndpoint(settings: settings)
                                        telemetry.lastSyncStatus = status
                                        isTestingSync = false
                                    }
                                }
                                .buttonStyle(XListCompactSecondaryButtonStyle())
                                .disabled(isTestingSync || telemetry.isSyncing)
                                Button {
                                    Task { _ = await telemetry.syncNow(settings: settings) }
                                } label: {
                                    HStack(spacing: 6) {
                                        if telemetry.isSyncing { ProgressView().tint(.white).scaleEffect(0.7) }
                                        Text("Sync Now")
                                    }
                                    .font(.caption.bold())
                                }
                                .buttonStyle(XListCompactPrimaryButtonStyle()).disabled(isTestingSync || telemetry.isSyncing)
                                Button("Clear") { telemetry.clearLocalLog() }
                                    .buttonStyle(XListCompactSecondaryButtonStyle())
                            }
                            Text(telemetry.lastSyncStatus)
                                .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.top, 4)
                    }
                }

                // X-Ray feed
                CardSection(title: "X-Ray Intercept Feed", icon: "eye", info: "Recent posts stripped or collapsed by the filters, newest first. Tap an entry to inspect why it was caught.") {
                    if settings.recentEvents.isEmpty {
                        Text("Nothing stripped yet").font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(settings.recentEvents.prefix(60)) { event in
                        xrayCard(event)
                    }
                }
            }
            .padding(16)
            .padding(.bottom, verticalSizeClass == .compact ? 24 : 76)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.black)
        .sheet(item: $shareSheetItem) { item in ActivityShareSheet(url: item.url, onComplete: { shareSheetItem = nil }) }
    }

    private func kpiTile(_ label: String, _ value: Int, _ tint: Color) -> some View {
        kpiTile(label, "\(value)", tint)
    }

    private func kpiTile(_ label: String, _ value: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Circle().fill(tint).frame(width: 6, height: 6)
                Text(label).font(.caption2).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            Text(value)
                .font(.system(size: 17, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.65)
        }
        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
        .padding(.vertical, 9).padding(.horizontal, 8)
        .background(xListsCardInset, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(xListsHairline, lineWidth: 0.5))
    }

    private var telemetryAILatencyText: String {
        let ms = telemetry.summary.appleAIAvgLatencyMs > 0 ? telemetry.summary.appleAIAvgLatencyMs : telemetry.summary.avgLatencyMs
        return ms > 0 ? "\(Int(ms)) ms" : "—"
    }

    private struct SurfaceMetric: Identifiable {
        let id: String
        let label: String
        let count: Int
    }

    private var surfaceMetrics: [SurfaceMetric] {
        let labels = [
            "home_for_you": "For You",
            "home_following": "Following",
            "search": "Search",
            "tweet_detail": "Detail",
            "profile": "Profile"
        ]
        return telemetry.summary.bySurface
            .filter { $0.value > 0 }
            .sorted { $0.key < $1.key }
            .map {
                SurfaceMetric(
                    id: $0.key,
                    label: labels[$0.key] ?? $0.key.replacingOccurrences(of: "_", with: " ").capitalized,
                    count: $0.value
                )
            }
    }

    private var searchEventCount: Int {
        var count = 0
        for (surface, value) in telemetry.summary.bySurface where surface.lowercased().contains("search") {
            count += value
        }
        return count
    }

    private func eventCategory(_ event: BlockedEvent) -> (String, Color) {
        let category = event.category.lowercased()
        let reason = event.reason.lowercased()
        if category.contains("ai") || reason.contains("ai_slop") || reason.contains("ai-slop") {
            return ("AI", .purple)
        }
        if category == "ad" || category == "ads" || reason == "ad" || reason == "ads" {
            return ("AD", .red)
        }
        if category.contains("clutter") || reason.contains("clutter") { return ("CLUTTER", .blue) }
        if category.contains("tracker") || category.contains("telemetry") || reason.contains("list") {
            return ("LIST", .teal)
        }
        return ("SLOP", .orange)
    }

    private func xrayCard(_ event: BlockedEvent) -> some View {
        let (label, tint) = eventCategory(event)
        let handle = event.handle.drop(while: { $0 == "@" })
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text(label).font(.caption2.bold()).foregroundStyle(tint).fixedSize()
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(tint.opacity(0.15), in: Capsule())
                    .overlay(Capsule().stroke(tint.opacity(0.28), lineWidth: 0.5))
                Text(handle.isEmpty ? "—" : "@\(handle)")
                    .font(.subheadline.bold()).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.8).layoutPriority(1)
                Spacer(minLength: 4)
                Text(event.timestamp, style: .time).font(.caption2).foregroundStyle(.secondary).fixedSize()
            }
            if !event.snippet.isEmpty {
                Text(event.snippet).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            }
            if !handle.isEmpty {
                if let status = actionedEventIDs[event.id.uuidString] {
                    Text(status).font(.caption.bold()).foregroundStyle(status.hasPrefix("Allowed") ? .green : .red)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background((status.hasPrefix("Allowed") ? Color.green : Color.red).opacity(0.15), in: Capsule())
                        .overlay(Capsule().stroke((status.hasPrefix("Allowed") ? Color.green : Color.red).opacity(0.3), lineWidth: 0.5))
                } else {
                HStack(spacing: 10) {
                    Button {
                        logUserFeedback(action: "allowed_fp", tweetID: event.tweetId, handle: event.handle,
                                        snippet: event.snippet, reason: "manual_allow", surface: event.surface)
                        settings.allowAuthor(event.handle)
                        actionedEventIDs[event.id.uuidString] = "Allowed ✓"
                    } label: {
                        Text("Allow").font(.caption.bold()).foregroundStyle(.green)
                            .frame(minWidth: 72, minHeight: 30)
                            .background(Color.green.opacity(0.15), in: Capsule())
                            .overlay(Capsule().stroke(Color.green.opacity(0.3), lineWidth: 0.5))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    Button {
                        logUserFeedback(action: "manual_mute", tweetID: event.tweetId, handle: event.handle,
                                        snippet: event.snippet, reason: "manual_mute", surface: event.surface)
                        settings.muteAuthor(event.handle)
                        actionedEventIDs[event.id.uuidString] = "Muted ✓"
                    } label: {
                        Text("Mute").font(.caption.bold()).foregroundStyle(.red)
                            .frame(minWidth: 72, minHeight: 30)
                            .background(Color.red.opacity(0.15), in: Capsule())
                            .overlay(Capsule().stroke(Color.red.opacity(0.3), lineWidth: 0.5))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }
                }
            }
        }
        .padding(12)
        .background(xListsCardInset, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(xListsHairline, lineWidth: 0.5))
    }

    private func logUserFeedback(action: String, tweetID: String, handle: String, snippet: String,
                                 reason: String, surface: String) {
        telemetry.log(TelemetryEvent(
            ts: xgateControlTelemetryTimestamp(),
            device: TelemetryStore.deviceModelIdentifier(),
            app_version: xgateControlTelemetryAppVersion(),
            surface: surface,
            tweet_id: tweetID,
            handle: handle,
            is_blue: 0,
            is_reply: 0,
            is_repost: 0,
            has_media: 0,
            snippet: snippet,
            decision: "user_feedback",
            engine: "ui",
            score: 0,
            reason: reason,
            latency_ms: 0,
            user_action: action
        ), settings: settings)
    }

    // MARK: - Filters

    @State private var newPattern = ""
    @State private var newKind: MuteRuleKind = .word
    @State private var newScope: MuteRuleScope = .text
    @State private var newExpiry: RuleExpiry = .forever
    @State private var importStatus = ""
    @State private var toast: String?

    private func showToast(_ message: String) {
        toast = message
        Task { try? await Task.sleep(nanoseconds: 2_000_000_000); if toast == message { toast = nil } }
    }

    private var filtersTab: some View {
        ScrollView {
            VStack(spacing: 14) {
                CardSection(title: "Core Protection", icon: "shield.fill", info: "The master switches that remove ads, clutter, trackers, and tracking link parameters from your timeline.") {
                    IconToggle(icon: "power", title: "Enabled", subtitle: "Master switch", isOn: $settings.enabled)
                    IconToggle(icon: "nosign", title: "Strip Ads", subtitle: "Promoted posts", isOn: $settings.stripAds)
                    IconToggle(icon: "sparkles", title: "Strip Clutter", subtitle: "Prompts & rails", isOn: $settings.stripClutter)
                    IconToggle(icon: "dot.radiowaves.left.and.right", title: "Strip Telemetry", subtitle: "Trackers & pings", isOn: $settings.stripTelemetry)
                    IconToggle(icon: "link", title: "Clean Links", subtitle: "Remove tracking params", isOn: $settings.cleanLinks)
                }
                CardSection(title: "Timeline & Feed UX", icon: "list.bullet", info: "Control what kind of posts appear, including reposts, quotes, replies, and Grok upsells.") {
                    IconToggle(icon: "person.2", title: "Default to Following", subtitle: "Open Following first", isOn: $settings.defaultFollowing)
                    IconToggle(icon: "clock", title: "Chronological Following", subtitle: "Latest first", isOn: $settings.chronologicalFollowing)
                    IconToggle(icon: "arrow.2.squarepath", title: "Hide Reposts", subtitle: "Retweets", isOn: $settings.hideReposts)
                    IconToggle(icon: "quote.bubble", title: "Hide Quotes", subtitle: "Quote posts", isOn: $settings.hideQuotes)
                    IconToggle(icon: "bubble.left", title: "Hide Replies", subtitle: "Reply chains", isOn: $settings.hideReplies)
                    IconToggle(icon: "checkmark.seal", title: "Hide Blue-Check Replies", subtitle: "Verified reply spam", isOn: $settings.hideBlueCheckReplies)
                    IconToggle(icon: "theatermasks", title: "Hide Parody Accounts", subtitle: "Parody / impersonation", isOn: $settings.hideParodyAccounts)
                    IconToggle(icon: "eye.slash", title: "Hide Vanity Metrics", subtitle: "View counts", isOn: $settings.hideVanityMetrics)
                    IconToggle(icon: "sparkle", title: "Hide Grok & Premium", subtitle: "Upsells & Grok", isOn: $settings.hideGrokAndPremium)
                    IconToggle(icon: "nosign", title: "In-Feed Quick Block (⊘)", subtitle: "Show a subtle block button on timeline posts", isOn: $settings.showInFeedQuickBlock)
                    HStack(spacing: 8) {
                        Image(systemName: "eye.slash").font(.caption).foregroundStyle(.secondary)
                        Text("Hidden posts: \(settings.hiddenTweetIds.count)")
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        Spacer()
                        Button("Clear") { settings.clearHiddenTweets() }
                            .font(.caption.bold())
                            .disabled(settings.hiddenTweetIds.isEmpty)
                    }
                }
                CardSection(title: "Video Playback & Downloads", icon: "play.rectangle.fill", info: "Pick the video quality cap and show a download button on video posts. Downloads save the highest MP4 available.") {
                    Picker("Video Quality", selection: $settings.videoQuality) {
                        ForEach(VideoQualityPreference.allCases) { Text($0.shortLabel).tag($0) }
                    }
                    .pickerStyle(.segmented).tint(xListsBlue)
                    Text(settings.videoQuality.detail).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Toggle("In-Feed Download Button (↓)", isOn: $settings.showVideoDownloadButton)
                    Text("Downloads always save the highest available MP4 quality.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                CardSection(title: "Heuristic Slop Scorer", icon: "gauge", info: "On-device scoring that flags low-effort engagement bait without any AI model or network call.") {
                    IconToggle(icon: "wand.and.stars", title: "Heuristic Slop", subtitle: "On-device scoring", isOn: $settings.heuristicSlopEnabled)
                    HStack {
                        Text("Threshold").font(.subheadline).foregroundStyle(.white)
                        Spacer()
                        Text("\(Int(settings.heuristicSlopThreshold))").font(.caption.bold()).monospacedDigit()
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Color.white.opacity(0.08), in: Capsule()).foregroundStyle(.secondary)
                    }
                    Slider(value: $settings.heuristicSlopThreshold, in: 30...95, step: 1)
                        .tint(xListsBlue)
                    Picker("Action", selection: $settings.slopAction) {
                        ForEach(SlopAction.allCases) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(.segmented).tint(xListsBlue)
                }
                CardSection(title: "Structured Mute Rules", icon: "mappin.slash", info: "Mute words, phrases, patterns, or accounts for a set time. Rules apply instantly to the live feed.") {
                    ForEach(settings.mutedRules) { rule in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(rule.pattern).font(.caption.bold()).foregroundStyle(.white).lineLimit(1)
                                Text("\(rule.kind.rawValue) · \(rule.scope.rawValue)").font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(rule.expiresAtMs != nil ? "Expiring" : "Forever").font(.caption2.bold())
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .background(Color.white.opacity(0.08), in: Capsule()).foregroundStyle(.secondary)
                            Button("Delete", role: .destructive) { settings.removeRule(id: rule.id) }.font(.caption.bold())
                        }
                        .padding(10).background(xListsCardInset, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(xListsHairline, lineWidth: 0.5))
                    }
                    TextField("Pattern", text: $newPattern)
                        .xListDarkField()
                        .focused($isInputFocused)
                    Picker("Kind", selection: $newKind) { ForEach(MuteRuleKind.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) } }
                    Picker("Scope", selection: $newScope) { ForEach(MuteRuleScope.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) } }
                    Picker("Expiry", selection: $newExpiry) { ForEach(RuleExpiry.allCases) { Text($0.label).tag($0) } }
                    Button("Add Rule") {
                        let trimmed = newPattern.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        let expiry = newExpiry.hours.map { Int64((Date().addingTimeInterval(TimeInterval($0 * 3600)).timeIntervalSince1970 * 1000).rounded()) }
                        settings.addRule(MuteRule(pattern: trimmed, kind: newKind, scope: newScope, expiresAtMs: expiry, enabled: true))
                        newPattern = ""; showToast("Rule added")
                    }
                    .buttonStyle(XListPrimaryButtonStyle())
                    .disabled(newPattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                CardSection(title: "VIPs, Keywords & Handles", icon: "person.crop.circle", info: "VIP handles are never filtered. Muted keywords and handles are hidden everywhere in the feed.") {
                    Text("VIP handles (never filtered)").font(.caption).foregroundStyle(.secondary)
                    TextEditor(text: $settings.vipHandlesText).frame(minHeight: 50)
                        .padding(8).background(xListsCardInset, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(xListsHairline, lineWidth: 0.5))
                    Text("Muted keywords").font(.caption).foregroundStyle(.secondary)
                    TextEditor(text: $settings.mutedKeywordsText).frame(minHeight: 50)
                        .padding(8).background(xListsCardInset, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(xListsHairline, lineWidth: 0.5))
                    Text("Muted handles").font(.caption).foregroundStyle(.secondary)
                    TextEditor(text: $settings.mutedHandlesText).frame(minHeight: 50)
                        .padding(8).background(xListsCardInset, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(xListsHairline, lineWidth: 0.5))
                }
                CardSection(title: "JSON Export / Import", icon: "doc.text", info: "Back up or restore your filter settings as JSON. API keys stay in the Keychain and are never exported.") {
                    HStack(spacing: 10) {
                        Button("Export to Clipboard") { UIPasteboard.general.string = settings.exportConfigJSON(); showToast("Exported to clipboard") }
                            .buttonStyle(XListCompactSecondaryButtonStyle())
                        Button("Import from Clipboard") {
                            if let text = UIPasteboard.general.string {
                                let ok = settings.importConfigJSON(text)
                                importStatus = ok ? "Imported" : "Import failed"
                                showToast(ok ? "Config imported" : "Import failed")
                            } else { importStatus = "Clipboard is empty"; showToast("Clipboard is empty") }
                        }
                        .buttonStyle(XListCompactSecondaryButtonStyle())
                    }
                    if !importStatus.isEmpty { Text(importStatus).font(.caption).foregroundStyle(.secondary) }
                }
            }
            .padding(16)
            .padding(.bottom, verticalSizeClass == .compact ? 24 : 76)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.black)
        .overlay(alignment: .bottom) {
            if let toast {
                Text(toast).font(.caption.bold()).foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.2)))
                    .padding(.bottom, 60)
                    .transition(.opacity)
            }
        }
    }

    // MARK: - Lists

    @State private var showAddList = false
    @State private var listsSegment = "Follow Lists"
    @State private var pruneScopeListID: String? = nil

    private var listsTab: some View {
        ScrollView {
            VStack(spacing: 14) {
                Picker("Lists", selection: $listsSegment) {
                    Text("My Lists").tag("Follow Lists")
                    Text("Discover").tag("Discover")
                    Text("Prune").tag("Prune")
                    Text("Blocklists").tag("Ad Blocklists")
                }
                .pickerStyle(.segmented).tint(xListsBlue)
                if listsSegment == "Follow Lists" {
                    XListsHomeView(topicLists: topicLists, settings: settings, onOpenURL: onOpenURL,
                                   onOpenNativeFeed: { nativeFeedList = $0 },
                                   onAuditList: auditList,
                                   onDismissControlPlane: { dismiss() })
                } else if listsSegment == "Discover" {
                    XListsDiscoverView(topicLists: topicLists, settings: settings, onOpenURL: onOpenURL,
                                       onDismissControlPlane: { dismiss() })
                } else if listsSegment == "Prune" {
                    XListsPruneView(topicLists: topicLists, settings: settings, telemetry: telemetry,
                                    pruneScopeListID: $pruneScopeListID, onOpenURL: onOpenURL,
                                    onDismissControlPlane: { dismiss() })
                } else {
                    adBlocklistsView
                }
            }
            .padding(16)
            .padding(.bottom, verticalSizeClass == .compact ? 24 : 76)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.black)
        .onAppear { if topicLists.lastXListsSyncAt == nil { topicLists.syncFromX() } }
        .sheet(isPresented: $showAddList) { AddCustomListSheet(listsManager: listsManager) }
        .sheet(item: $nativeFeedList) { list in NativeListFeedView(list: list, topicLists: topicLists, videoDownloader: videoDownloader, onOpenURL: onOpenURL) }
    }

    private func auditList(_ list: TopicFollowList) {
        pruneScopeListID = list.id
        topicLists.loadMembersFromX(for: list)
        topicLists.loadTimelineFromX(for: list)
        listsSegment = "Prune"
    }

    private var adBlocklistsView: some View {
        VStack(spacing: 14) {
                CardSection(title: "Protection Status", icon: "shield.checkered", info: "Ad-block and mute lists that compile into WebKit rules so ads and trackers are blocked before they render.") {
                    HStack(spacing: 12) {
                        Image(systemName: "bolt.horizontal.circle.fill").font(.title2).foregroundStyle(.blue)
                            .frame(width: 40, height: 40)
                            .background(Color.blue.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("GraphQL inline ad engine").font(.subheadline.bold()).foregroundStyle(.white)
                                .lineLimit(1).minimumScaleFactor(0.85)
                            Text("Inline X ads are filtered before rendering; lists add network and cosmetic rules.")
                                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                    Divider().background(Color.white.opacity(0.08))
                    HStack(alignment: .top, spacing: 8) {
                        Circle().fill(listsManager.isRefreshing ? xgateAmber : .green)
                            .frame(width: 8, height: 8).padding(.top, 4)
                        Text("\(listsManager.totalActiveRules) active list rules · \(listsManager.compiledDomainCount) domains compiled in WebKit")
                            .font(.caption.bold()).foregroundStyle(.white.opacity(0.85)).lineLimit(2)
                    }
                    if !listsManager.lastStatus.isEmpty {
                        Text(listsManager.lastStatus).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Button {
                        Task { await listsManager.refreshAllEnabled() }
                    } label: {
                        HStack(spacing: 8) {
                            if listsManager.isRefreshing {
                                ProgressView().tint(.white).scaleEffect(0.7)
                            } else {
                                Image(systemName: "arrow.clockwise").font(.subheadline.bold())
                            }
                            Text("Update All Lists").font(.subheadline.bold())
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(XListPrimaryButtonStyle())
                    .disabled(listsManager.isRefreshing)
                }

                CardSection(title: "Built-In Catalog", icon: "star") {
                    ForEach(listsManager.subscriptions.filter { $0.isBuiltIn }) { sub in
                        listCard(sub)
                    }
                }

                CardSection(title: "Custom Lists", icon: "plus.circle") {
                    ForEach(listsManager.subscriptions.filter { !$0.isBuiltIn }) { sub in
                        listCard(sub, isCustom: true)
                    }
                    if listsManager.subscriptions.filter({ !$0.isBuiltIn }).isEmpty {
                        Text("No custom lists yet").font(.caption).foregroundStyle(.secondary)
                    }
                    Button { showAddList = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "plus.circle.fill").font(.title2).foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Add Custom List URL").font(.subheadline.bold()).foregroundStyle(.white)
                                Text("Fetch an adblock or X mutes list from an HTTP(S) URL.")
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                        .padding(14)
                        .background(xListsCardInset, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(xListsHairline, lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                }
            }
    }

    private func listCard(_ sub: FilterListSubscription, isCustom: Bool = false) -> some View {
        let status = xgateListStatus(sub)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(sub.name).font(.subheadline.bold()).foregroundStyle(.white)
                        .lineLimit(2).minimumScaleFactor(0.85)
                    Text(sub.kind == .adblock ? "Ad & tracker list" : "X mutes & slop list")
                        .font(.caption2.bold()).foregroundStyle(.secondary)
                    Text(sub.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                }
                .layoutPriority(1)
                Spacer(minLength: 4)
                Text(xgateRuleCount(sub.ruleCount)).font(.caption2.bold()).monospacedDigit()
                    .fixedSize().padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color.white.opacity(0.08), in: Capsule())
                    .overlay(Capsule().stroke(xListsHairline, lineWidth: 0.5))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Circle().fill(status.tint).frame(width: 7, height: 7)
                Text(status.label).font(.caption2.bold()).foregroundStyle(status.tint).fixedSize()
                Text("· \(xgateRelative(sub.lastUpdated))").font(.caption2).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                Button { Task { await listsManager.refresh(id: sub.id) } } label: {
                    Image(systemName: "arrow.clockwise").font(.caption.bold())
                        .frame(width: 36, height: 36)
                        .background(Color.white.opacity(0.07), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(listsManager.isRefreshing)
                .accessibilityLabel("Refresh \(sub.name)")
                if isCustom {
                    Button(role: .destructive) { Task { await listsManager.removeCustomList(id: sub.id) } } label: {
                        Image(systemName: "trash").font(.caption.bold())
                            .frame(width: 36, height: 36)
                            .background(Color.red.opacity(0.1), in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Delete \(sub.name)")
                }
                Toggle("", isOn: Binding(get: { sub.enabled }, set: { _ in
                    Task { await listsManager.toggle(id: sub.id) }
                }))
                .labelsHidden().tint(.green)
                .accessibilityLabel("Enable \(sub.name)")
            }
            if let error = sub.lastError, !error.isEmpty {
                Text(error).font(.caption2).foregroundStyle(.red).lineLimit(2)
            }
        }
        .padding(12)
        .background(xListsCardInset, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(xListsHairline, lineWidth: 0.5))
    }

    // MARK: - AI Brain

    @State private var showAdvancedAI = false
    @State private var fleetResult = ""
    @State private var byoResult = ""
    @State private var testingFleet = false
    @State private var testingBYO = false

    private struct EngineInfo {
        let mode: AIEngineMode
        let icon: String
        let subtitle: String
    }

    private var engineInfos: [EngineInfo] {
        [
            .init(mode: .auto, icon: "wand.and.stars", subtitle: "Apple Intelligence (On-Device) · Custom Judge/BYO if configured"),
            .init(mode: .fleetJudge, icon: "server.rack", subtitle: "Uses your configured custom judge endpoint."),
            .init(mode: .appleIntelligence, icon: "apple.logo", subtitle: "Private on-device classification · no network calls."),
            .init(mode: .byoOpenAI, icon: "cpu", subtitle: "Uses your OpenAI-compatible model and API key."),
            .init(mode: .off, icon: "gauge", subtitle: "Keeps only the on-device heuristic scorer."),
        ]
    }

    private var aiBrainTab: some View {
        ScrollView {
            VStack(spacing: 14) {
                CardSection(title: "On-Device Apple Intelligence", icon: "apple.logo", info: "Apple Intelligence runs entirely on your device with no API keys. Use it to judge slop privately and offline.") {
                    fullyLocalBadge
                    Text("Private, offline slop classification with no API keys.")
                        .font(.footnote).foregroundStyle(.secondary)
                    HStack {
                        Text(slopBrain.appleIntelligenceStatus).font(.caption.bold())
                            .lineLimit(2).minimumScaleFactor(0.85).layoutPriority(1)
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background((slopBrain.appleIntelligenceStatus.hasPrefix("Available") ? Color.green : xgateAmber).opacity(0.15), in: Capsule())
                            .foregroundStyle(slopBrain.appleIntelligenceStatus.hasPrefix("Available") ? Color.green : xgateAmber)
                        Spacer()
                        Button {
                            slopBrain.refreshAppleIntelligenceStatus()
                        } label: {
                            Label("Refresh", systemImage: "arrow.clockwise")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(xListsBlue)
                                .frame(minWidth: 44, minHeight: 36)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Sensitivity").font(.subheadline.weight(.medium)).foregroundStyle(.white)
                            Spacer()
                            Text("\(Int((settings.aiSlopThreshold * 100).rounded()))%")
                                .font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
                        }
                        Slider(value: $settings.aiSlopThreshold, in: 0.50...0.95, step: 0.01)
                            .tint(xListsBlue)
                            .accessibilityLabel("AI sensitivity threshold")
                        HStack {
                            Text("Strict").font(.caption2).foregroundStyle(.tertiary)
                            Spacer()
                            Text("Relaxed").font(.caption2).foregroundStyle(.tertiary)
                        }
                    }
                }
                CardSection(title: "Engine", icon: "brain", info: "Choose how slop is judged: on-device Apple Intelligence, a custom judge, your own model, or heuristics only.") {
                    VStack(spacing: 10) {
                        ForEach(engineInfos, id: \.mode) { info in
                            let active = settings.aiEngine == info.mode
                            Button { settings.aiEngine = info.mode } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: info.icon).font(.title3)
                                        .foregroundStyle(active ? xListsBlue : Color.secondary)
                                        .frame(width: 38, height: 38)
                                        .background((active ? xListsBlue.opacity(0.15) : Color.white.opacity(0.06)), in: RoundedRectangle(cornerRadius: 11))
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(info.mode == .fleetJudge ? "Custom Judge" : info.mode.displayName)
                                            .font(.subheadline.bold()).foregroundStyle(.white)
                                            .lineLimit(2).minimumScaleFactor(0.85)
                                        Text(info.subtitle).font(.caption).foregroundStyle(.secondary)
                                            .fixedSize(horizontal: false, vertical: true).lineLimit(3)
                                    }
                                    Spacer(minLength: 4)
                                    Image(systemName: active ? "checkmark.circle.fill" : "circle")
                                        .font(.title3).foregroundStyle(active ? xListsBlue : Color.white.opacity(0.25))
                                }
                                .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
                                .padding(12)
                                .background(RoundedRectangle(cornerRadius: 14).fill(active ? xListsBlue.opacity(0.14) : xListsCardInset))
                                .overlay(RoundedRectangle(cornerRadius: 14).stroke(active ? xListsBlue : xListsHairline, lineWidth: active ? 1 : 0.5))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .accessibilityLabel("AI engine")
                    .animation(.snappy(duration: 0.2), value: settings.aiEngine)
                }
                VStack(spacing: 14) {
                    Button {
                        showAdvancedAI.toggle()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: showAdvancedAI ? "chevron.down" : "chevron.right")
                                .font(.caption.bold()).foregroundStyle(.secondary)
                            Text("Advanced · External AI & APIs")
                                .font(.subheadline.bold())
                                .foregroundStyle(.white)
                            Spacer(minLength: 8)
                        }
                        .padding(16)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("advancedAI.disclosure")
                    .accessibilityLabel("Advanced · External AI & APIs")
                    .accessibilityValue(showAdvancedAI ? "expanded" : "collapsed")
                    .background(xListsCard, in: RoundedRectangle(cornerRadius: xListsRadius))
                    .overlay(RoundedRectangle(cornerRadius: xListsRadius).stroke(xListsHairline, lineWidth: 0.5))
                    if showAdvancedAI {
                        VStack(spacing: 14) {
                CardSection(title: "Custom Judge", icon: "server.rack", info: "Point xtrmntr at a local or self-hosted judge server, or JEV Cloud, to classify posts with a dedicated model.") {
                    HStack(spacing: 8) {
                        ForEach(JudgeProviderPreset.allCases) { preset in
                            let active = settings.judgeProvider == preset
                            Button { settings.applyJudgePreset(preset) } label: {
                                Text(preset.displayName).font(.caption2.bold()).foregroundStyle(active ? .white : .secondary)
                                    .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, minHeight: 36)
                                    .background((active ? xListsBlue : Color.white).opacity(active ? 0.22 : 0.07), in: RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(active ? xListsBlue : xListsHairline, lineWidth: active ? 1.2 : 0.5))
                            }.buttonStyle(.plain).accessibilityIdentifier("judgePreset.\(preset.rawValue)")
                        }
                    }
                    .animation(.snappy(duration: 0.2), value: settings.judgeProvider)
                    TextField(settings.judgeProvider.defaultURL.isEmpty ? "http://host:8611/v1/systemone" : settings.judgeProvider.defaultURL, text: $settings.fleetJudgeURL)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().xListDarkField().focused($isInputFocused)
                    TextField(settings.judgeProvider.defaultModel, text: $settings.judgeModel)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().xListDarkField().focused($isInputFocused)
                    SecureField("API Key (Keychain \u{2014} required for JEV Cloud, optional for local)", text: $settings.judgeAPIKey).xListDarkField().focused($isInputFocused)
                    HStack {
                        Button(testingFleet ? "Testing\u{2026}" : "Test Judge") {
                            testingFleet = true
                            Task { judgeResult = await slopBrain.testFleetJudge(settings: settings); fleetResult = judgeResult; testingFleet = false }
                        }.buttonStyle(XListCompactSecondaryButtonStyle()).disabled(testingFleet)
                        if !judgeResult.isEmpty { Text(judgeResult).font(.caption.bold()).monospacedDigit().foregroundStyle(judgeResult.hasPrefix("OK") || judgeResult.hasPrefix("HTTP 2") ? .green : .red) }
                    }
                    Text(settings.isJudgeConfigured ? "Configured: \(settings.effectiveJudgeModel) @ \(settings.effectiveJudgeURL)" : "Not configured \u{2014} Auto falls back to BYO Model, then Heuristic.").font(.caption2).foregroundStyle(.secondary)
                }
                CardSection(title: "BYO Model", icon: "cpu", info: "Bring your own OpenAI-compatible model. Leave the URL blank to stay 100% on-device.") {
                    HStack(spacing: 8) {
                        ForEach(BYOProviderPreset.allCases) { preset in
                            let active = settings.byoProvider == preset
                            Button { settings.applyBYOPreset(preset) } label: {
                                Text(preset == .local ? "Local" : preset.displayName)
                                    .font(.caption2.bold()).foregroundStyle(active ? .white : .secondary)
                                    .lineLimit(1).minimumScaleFactor(0.7)
                                    .frame(maxWidth: .infinity, minHeight: 36)
                                    .background((active ? xListsBlue : Color.white).opacity(active ? 0.22 : 0.07), in: RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(active ? xListsBlue : xListsHairline, lineWidth: active ? 1.2 : 0.5))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .animation(.snappy(duration: 0.2), value: settings.byoProvider)
                    TextField("https://api.openai.com/v1", text: $settings.byoBaseURL)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().xListDarkField()
                        .focused($isInputFocused)
                    TextField("gpt-4.1-mini", text: $settings.byoModel)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().xListDarkField()
                        .focused($isInputFocused)
                    SecureField("Optional — leave blank for on-device AI", text: $settings.byoAPIKey).xListDarkField().focused($isInputFocused)
                    HStack {
                        Button(testingBYO ? "Testing…" : "Test BYO") {
                            testingBYO = true
                            Task {
                                byoResult = await slopBrain.testBYO(baseURL: settings.byoBaseURL, apiKey: settings.byoAPIKey, provider: settings.byoProvider)
                                testingBYO = false
                            }
                        }
                        .buttonStyle(XListCompactSecondaryButtonStyle()).disabled(testingBYO)
                        if !byoResult.isEmpty {
                            Text(byoResult).font(.caption.bold()).monospacedDigit()
                                .foregroundStyle(byoResult.hasPrefix("HTTP 2") ? .green : .red)
                        }
                    }
                }
                        }
                    }
                }
                CardSection(title: "Slop Taste Prompt", icon: "text.quote", info: "Describe what counts as slop for you. The AI judge uses this prompt to tune its decisions.") {
                    TextEditor(text: $settings.aiSlopPrompt).frame(minHeight: 90)
                        .padding(8).background(xListsCardInset, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(xListsHairline, lineWidth: 0.5))
                    Button("Clear AI Cache") { slopBrain.clearCache() }.buttonStyle(XListCompactSecondaryButtonStyle())
                }
            }
            .padding(16)
            .padding(.bottom, verticalSizeClass == .compact ? 24 : 76)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.black)
        .onAppear {
            if settings.aiEngine == .fleetJudge || settings.aiEngine == .byoOpenAI
                || settings.isJudgeConfigured || !settings.byoBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                showAdvancedAI = true
            }
        }
    }

    // MARK: - Digest

    private var digestTab: some View {
        ScrollView {
            VStack(spacing: 14) {
                CardSection(title: "Digest Engine", icon: "sparkles", info: "Curates the posts you have scrolled into themed digests using your selected AI engine.") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Circle().fill(feedCurator.activeEngineLabel.isEmpty ? Color.secondary : xListsBlue)
                                .frame(width: 7, height: 7)
                            Text(feedCurator.activeEngineLabel.isEmpty ? "Not run yet" : feedCurator.activeEngineLabel)
                                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        }
                        Text("Digest curates the Home and Search posts you've scrolled using your AI Brain engine.")
                            .font(.footnote).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                CardSection(title: "Topics", icon: "tag", info: "Comma-separated topics for the digest. Curate Feed groups recent posts under these topics.") {
                    TextEditor(text: $settings.curatorTopicsText).frame(minHeight: 60)
                        .padding(8).background(xListsCardInset, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(xListsHairline, lineWidth: 0.5))
                    Button {
                        Task { await feedCurator.curate(tweets: settings.feedBuffer, settings: settings) }
                    } label: {
                        HStack(spacing: 8) {
                            if feedCurator.isCurating { ProgressView().tint(.white) }
                            Text("Curate Feed (\(settings.feedBuffer.count) posts)")
                                .lineLimit(1).minimumScaleFactor(0.85)
                        }
                    }
                    .buttonStyle(XListPrimaryButtonStyle())
                    .disabled(feedCurator.isCurating || settings.feedBuffer.isEmpty)
                    let statusText = [feedCurator.statusMessage,
                                      settings.feedBuffer.isEmpty ? "Scroll your feed first to collect posts." : ""]
                        .filter { !$0.isEmpty }.joined(separator: " ")
                    if !statusText.isEmpty {
                        Text(statusText).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                ForEach(feedCurator.sections) { section in
                    CardSection(title: section.topic, icon: "newspaper") {
                        ForEach(section.picks) { pick in
                            Button {
                                if let url = URL(string: pick.url) { onOpenURL(url) }
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    RoundedRectangle(cornerRadius: 1.5).fill(xListsBlue).frame(width: 3)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("@\(pick.handle.drop(while: { $0 == "@" }))").font(.caption.bold()).foregroundStyle(.white)
                                        Text(pick.whyItMatters).font(.subheadline.weight(.medium)).foregroundStyle(.white).lineLimit(2)
                                        if !pick.snippet.isEmpty { Text(pick.snippet).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                                }
                                .padding(10)
                                .background(xListsCardInset, in: RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(xListsHairline, lineWidth: 0.5))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(16)
            .padding(.bottom, verticalSizeClass == .compact ? 24 : 76)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.black)
    }
}

// MARK: - Post Actions

struct PostActionSheet: View {
    let post: ActivePostContext
    @ObservedObject var settings: FilterSettings
    let telemetry: TelemetryStore
    let videoDownloader: VideoDownloader
    var onHidePost: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var muteDuration: MuteDuration = .forever
    @State private var mutedCandidates: Set<String> = []

    private enum MuteDuration: String, CaseIterable, Identifiable {
        case forever, d7, d30
        var id: String { rawValue }
        var label: String {
            switch self {
            case .forever: return "Forever"
            case .d7: return "7d"
            case .d30: return "30d"
            }
        }
        var hours: Int? {
            switch self {
            case .forever: return nil
            case .d7: return 24 * 7
            case .d30: return 24 * 30
            }
        }
    }

    private static let stopWords: Set<String> = [
        "about", "after", "again", "against", "all", "also", "and", "any", "are", "because", "been",
        "before", "being", "between", "both", "but", "can", "could", "did", "does", "doing", "down",
        "during", "each", "few", "for", "from", "further", "had", "has", "have", "having", "her", "here",
        "hers", "him", "his", "how", "into", "its", "just", "more", "most", "other", "our", "out", "over",
        "own", "same", "she", "should", "some", "such", "than", "that", "the", "their", "them", "then",
        "there", "these", "they", "this", "those", "through", "too", "under", "until", "very", "was",
        "were", "what", "when", "where", "which", "while", "who", "why", "will", "with", "you", "your",
        "not", "now", "new", "like", "get", "got", "one", "two", "via", "amp", "http", "https"
    ]

    private var displayHandle: String {
        let handle = post.handle.drop(while: { $0 == "@" })
        return handle.isEmpty ? "unknown" : String(handle)
    }

    private func logUserFeedback(action: String, reason: String) {
        telemetry.log(TelemetryEvent(
            ts: xgateControlTelemetryTimestamp(),
            device: TelemetryStore.deviceModelIdentifier(),
            app_version: xgateControlTelemetryAppVersion(),
            surface: "unknown",
            tweet_id: post.id,
            handle: post.handle,
            is_blue: 0,
            is_reply: 0,
            is_repost: 0,
            has_media: 0,
            snippet: post.text,
            decision: "user_feedback",
            engine: "ui",
            score: 0,
            reason: reason,
            latency_ms: 0,
            user_action: action
        ), settings: settings)
    }

    private var keywordCandidates: [String] {
        Self.extractKeywordCandidates(from: post.text)
    }

    private var slopTasteHint: String {
        let terms = keywordCandidates.prefix(4).joined(separator: ", ")
        let source = post.handle.isEmpty ? "" : " from @\(displayHandle)"
        if !terms.isEmpty { return "Flag similar slop containing: \(terms)\(source)" }
        let cleaned = post.text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return "Flag similar slop to: \"\(String(cleaned.prefix(140)))\""
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    CardSection(title: "Post", icon: "quote.bubble") {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("@\(displayHandle)")
                                .font(.subheadline.bold()).foregroundStyle(.white).lineLimit(1)
                            Text(post.text)
                                .font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }

                    if let videoUrl = post.videoUrl, !videoUrl.isEmpty {
                        Button {
                            Task { await videoDownloader.downloadAndSave(urlString: videoUrl, tweetId: post.id, handle: post.handle, label: post.videoLabel ?? "HD", saveToPhotos: true) }
                            dismiss()
                        } label: {
                            Label("Save Video (\(post.videoLabel ?? "HD"))", systemImage: "arrow.down.circle.fill")
                        }
                        .buttonStyle(XListPrimaryButtonStyle())
                    }

                    Button {
                        logUserFeedback(action: "manual_fn", reason: "manual_hide")
                        settings.hideTweet(id: post.id, handle: post.handle, snippet: post.text)
                        onHidePost(post.id)
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "nosign").font(.title2.bold()).foregroundStyle(.red)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Hide This Post").font(.headline).foregroundStyle(.red)
                                Text("Remove it from your timeline and future responses")
                                    .font(.caption).foregroundStyle(.red.opacity(0.75)).lineLimit(2)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(RoundedRectangle(cornerRadius: xListsRadius).fill(Color.red.opacity(0.10)))
                        .overlay(RoundedRectangle(cornerRadius: xListsRadius).stroke(Color.red.opacity(0.22), lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)

                    CardSection(title: "Mute @\(displayHandle)", icon: "speaker.slash") {
                        Picker("Duration", selection: $muteDuration) {
                            ForEach(MuteDuration.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented).tint(xListsBlue)
                        Button {
                            logUserFeedback(action: "manual_mute", reason: "manual_mute")
                            settings.muteAuthor(post.handle, expiresInHours: muteDuration.hours)
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                            dismiss()
                        } label: {
                            Text("Mute")
                        }
                        .buttonStyle(XListDestructiveButtonStyle())
                        .disabled(post.handle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    CardSection(title: "Tap-to-Mute Keywords", icon: "textformat") {
                        if keywordCandidates.isEmpty {
                            Text("No clean keyword candidates in this post")
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 8)], spacing: 8) {
                                ForEach(keywordCandidates, id: \.self) { candidate in
                                    let muted = isKeywordMuted(candidate)
                                    Button { muteKeyword(candidate) } label: {
                                        HStack(spacing: 4) {
                                            Text(candidate).lineLimit(1)
                                            if muted { Image(systemName: "checkmark").font(.caption2.bold()) }
                                        }
                                    }
                                    .buttonStyle(XListChipButtonStyle(tint: muted ? .green : .gray))
                                    .disabled(muted)
                                }
                            }
                        }
                        Text("Tap a word, hashtag, or domain to mute similar text")
                            .font(.caption2).foregroundStyle(.secondary)
                    }

                    CardSection(title: "Train AI Slop Taste", icon: "brain") {
                        Button { settings.appendSlopTasteHint(slopTasteHint) } label: {
                            Label {
                                Text("Flag similar as Slop")
                            } icon: {
                                Image(systemName: "flag.fill").foregroundStyle(.orange)
                            }
                        }
                        .buttonStyle(XListSecondaryButtonStyle())
                        Button {
                            logUserFeedback(action: "allowed_fp", reason: "manual_allow")
                            settings.allowAuthor(post.handle)
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                            dismiss()
                        } label: {
                            Label {
                                Text("Always Allow @\(displayHandle)").lineLimit(1).minimumScaleFactor(0.8)
                            } icon: {
                                Image(systemName: "checkmark.seal").foregroundStyle(.green)
                            }
                        }
                        .buttonStyle(XListSecondaryButtonStyle())
                        .disabled(post.handle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(16)
                .padding(.bottom, verticalSizeClass == .compact ? 24 : 76)
            }
            .scrollDismissesKeyboard(.interactively)
        .background(Color.black)
            .navigationTitle("Post Actions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
        .presentationDetents(verticalSizeClass == .compact ? [.large] : [.medium, .large])
    }

    private func isKeywordMuted(_ candidate: String) -> Bool {
        mutedCandidates.contains(candidate) || settings.mutedRules.contains {
            $0.kind == .word && $0.scope == .text && $0.pattern.caseInsensitiveCompare(candidate) == .orderedSame
        }
    }

    private func muteKeyword(_ candidate: String) {
        guard !isKeywordMuted(candidate) else { return }
        settings.addRule(MuteRule(pattern: candidate, kind: .word, scope: .text))
        mutedCandidates.insert(candidate)
    }

    private static func extractKeywordCandidates(from text: String) -> [String] {
        let punctuation = CharacterSet(charactersIn: "\"'“”‘’.,!?;:]()[]{}<>«»…")
        var seen: Set<String> = []
        var candidates: [String] = []
        for raw in text.split(whereSeparator: { $0.isWhitespace }) {
            var token = String(raw).trimmingCharacters(in: punctuation)
            if token.hasPrefix("http://") || token.hasPrefix("https://") {
                guard let host = URL(string: token)?.host else { continue }
                token = host
            } else if !token.hasPrefix("#"), token.contains("."), let host = URL(string: "https://\(token)")?.host {
                token = host
            }
            if token.hasPrefix("www.") { token = String(token.dropFirst(4)) }
            if token.hasPrefix("@") { continue }
            let normalized = token.lowercased()
            let word = normalized.drop(while: { $0 == "#" })
            guard token.count >= 4,
                  token.rangeOfCharacter(from: .letters) != nil,
                  !stopWords.contains(String(word)),
                  !seen.contains(normalized) else { continue }
            seen.insert(normalized)
            candidates.append(token)
            if candidates.count == 8 { break }
        }
        return candidates
    }
}

// MARK: - Add Custom List

struct AddCustomListSheet: View {
    @ObservedObject var listsManager: FilterListsManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var name = ""
    @State private var url = ""
    @State private var kind: FilterListKind = .adblock
    @State private var error = ""
    @State private var adding = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    CardSection(title: "Add Custom List", icon: "plus.circle") {
                        TextField("Name", text: $name).xListDarkField()
                        TextField("URL (https://…)", text: $url)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().xListDarkField()
                        Picker("Kind", selection: $kind) {
                            ForEach(FilterListKind.allCases) { Text($0.displayName).tag($0) }
                        }
                        .pickerStyle(.segmented).tint(xListsBlue)
                        Text("Adblock: ||domain^, hosts files, twitter-ads.txt. X Mutes: @handle lines or keywords.")
                            .font(.caption).foregroundStyle(.secondary)
                        if !error.isEmpty { Text(error).font(.caption.bold()).foregroundStyle(.red) }
                        Button {
                            adding = true
                            Task {
                                if let msg = await listsManager.addCustomList(name: name, url: url, kind: kind) {
                                    error = msg; adding = false
                                } else { dismiss() }
                            }
                        } label: {
                            HStack(spacing: 8) {
                                if adding { ProgressView().tint(.white) }
                                Text(adding ? "Fetching…" : "Add & Fetch")
                            }
                        }
                        .buttonStyle(XListPrimaryButtonStyle())
                        .disabled(adding || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(16)
                .padding(.bottom, verticalSizeClass == .compact ? 24 : 76)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.black)
            .navigationTitle("New List")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
    }
}
// MARK: - Native Clean List Feed

struct NativeListTimelineBody: View {
    let list: TopicFollowList
    @ObservedObject var topicLists: TopicListsManager
    @ObservedObject var videoDownloader: VideoDownloader
    var topInset: CGFloat = 0
    var onOpenURL: (URL) -> Void
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var tweets: [NativeFeedTweet] { topicLists.tweets(for: list.id) }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                HStack {
                    Text(list.name).font(.headline).foregroundStyle(.white)
                    Spacer()
                    Button { topicLists.loadTimelineFromX(for: list) } label: {
                        Image(systemName: "arrow.clockwise").font(.subheadline.bold())
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(xListsBlue)
                    .accessibilityLabel("Refresh \(list.name)")
                }
                if topicLists.isLoadingNativeFeed && tweets.isEmpty {
                    ProgressView("Loading native feed\u{2026}").padding()
                }
                if let err = topicLists.nativeFeedError, !err.isEmpty, tweets.isEmpty {
                    Text(err).font(.caption).foregroundStyle(xgateAmber).padding()
                }
                if tweets.isEmpty && !topicLists.isLoadingNativeFeed {
                    Text("No posts yet. The feed loads live from X (Latest) for \(list.handles.count) accounts.").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(tweets) { tweet in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Text(tweet.displayName).font(.subheadline.bold()).foregroundStyle(.white).lineLimit(1)
                            Text("@\(tweet.handle)").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            if !tweet.createdAt.isEmpty { Text(formattedCreatedAt(tweet.createdAt)).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                        }
                        Button { if let url = URL(string: tweet.url) { onOpenURL(url) } } label: {
                            Group {
                                if tweet.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    Text("Media post").font(.subheadline).foregroundStyle(.secondary)
                                } else {
                                    Text(tweet.text).font(.subheadline).foregroundStyle(.white)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }.buttonStyle(.plain)
                        HStack(spacing: 14) {
                            if tweet.likes > 0 { Label("\(tweet.likes)", systemImage: "heart").font(.caption2).foregroundStyle(.secondary) }
                            if tweet.retweets > 0 { Label("\(tweet.retweets)", systemImage: "arrow.2.squarepath").font(.caption2).foregroundStyle(.secondary) }
                            if tweet.views > 0 { Label("\(tweet.views)", systemImage: "eye").font(.caption2).foregroundStyle(.secondary) }
                            if tweet.likes == 0 && tweet.retweets == 0 && tweet.views == 0 {
                                Text("Tap post to open in X").font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let videoUrl = tweet.videoUrl, !videoUrl.isEmpty {
                                Button { Task { await videoDownloader.downloadAndSave(urlString: videoUrl, tweetId: tweet.id, handle: tweet.handle, label: tweet.videoLabel ?? "HD", saveToPhotos: true) } } label: {
                                    Image(systemName: "arrow.down.circle.fill").font(.title3).foregroundStyle(xListsBlue)
                                        .frame(minWidth: 44, minHeight: 44)
                                        .contentShape(Rectangle())
                                }.buttonStyle(.plain).accessibilityLabel("Download video").accessibilityIdentifier("downloadVideo.nativeFeed")
                            }
                        }
                    }
                    .padding(12)
                    .background(xListsCardInset, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(xListsHairline, lineWidth: 0.5))
                }
            }
            .frame(maxWidth: 760)
            .padding(16)
            .padding(.top, topInset)
            .safeAreaPadding(.bottom, 16)
            .frame(maxWidth: .infinity)
        }
        .background(Color.black)
        .refreshable { topicLists.loadTimelineFromX(for: list) }
        .onAppear {
            if topicLists.cachedFeedsByListID[list.id]?.isEmpty != false { topicLists.loadTimelineFromX(for: list) }
        }
        .onChange(of: list.id) { _, newId in
            if topicLists.cachedFeedsByListID[newId]?.isEmpty != false { topicLists.loadTimelineFromX(for: list) }
        }
    }

    private func formattedCreatedAt(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        var date: Date?
        if trimmed.allSatisfy(\.isNumber), let num = Double(trimmed), num > 1_000_000_000 {
            date = Date(timeIntervalSince1970: num > 10_000_000_000 ? num / 1000.0 : num)
        } else {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "EEE MMM dd HH:mm:ss Z yyyy"
            date = f.date(from: trimmed) ?? ISO8601DateFormatter().date(from: trimmed)
        }
        guard let d = date else { return trimmed }
        let secs = max(0, Int(Date().timeIntervalSince(d)))
        if secs < 60 { return "now" }
        if secs < 3600 { return "\(secs / 60)m" }
        if secs < 86400 { return "\(secs / 3600)h" }
        if secs < 86400 * 7 { return "\(secs / 86400)d" }
        let out = DateFormatter()
        out.dateFormat = "MMM d"
        return out.string(from: d)
    }
}

struct NativeListFeedView: View {
    let list: TopicFollowList
    @ObservedObject var topicLists: TopicListsManager
    @ObservedObject var videoDownloader: VideoDownloader
    var onOpenURL: (URL) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            NativeListTimelineBody(list: list, topicLists: topicLists, videoDownloader: videoDownloader, onOpenURL: onOpenURL)
                .navigationTitle(list.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
    }
}
