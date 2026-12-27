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
            .frame(width: 280, alignment: .leading)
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
                    if let icon { Image(systemName: icon).font(.subheadline.bold()).foregroundStyle(.blue) }
                    Text(title).font(.headline).foregroundStyle(.white)
                    Spacer(minLength: 4)
                    if let info { FeatureInfoButton(title: title, message: info) }
                }
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.11)))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }
}

private struct IconToggle: View {
    let icon: String; let title: String; let subtitle: String; let tint: Color
    @Binding var isOn: Bool
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.subheadline).foregroundStyle(tint)
                .frame(width: 32, height: 32)
                .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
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
        .tint(.blue)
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
                        .font(.system(size: 34)).foregroundStyle(settings.enabled ? .green : xgateAmber)
                        .shadow(color: (settings.enabled ? Color.green : xgateAmber).opacity(0.55), radius: 10)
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
                .background(RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.11)))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.08)))

                // Presets 2x2
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(presetInfos, id: \.preset) { info in
                        let active = settings.activePreset == info.preset
                        Button { settings.applyPreset(info.preset) } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                Image(systemName: info.icon).font(.title3).foregroundStyle(info.tint)
                                    .frame(width: 34, height: 34)
                                    .background(info.tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
                                Text(info.preset.displayName).font(.headline).foregroundStyle(.white)
                                    .lineLimit(1).minimumScaleFactor(0.85)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(info.caption).font(.caption).foregroundStyle(.secondary)
                                    .lineLimit(2).minimumScaleFactor(0.9)
                                    .frame(maxWidth: .infinity, minHeight: 28, alignment: .topLeading)
                            }
                            .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 16).fill(active ? info.tint.opacity(0.18) : Color(white: 0.11)))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(active ? info.tint : Color.white.opacity(0.08), lineWidth: active ? 1.5 : 1))
                            .shadow(color: active ? info.tint.opacity(0.2) : .clear, radius: active ? 9 : 0, y: active ? 3 : 0)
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
                        Button("Clear", role: .destructive) { settings.clearStats() }.font(.caption.bold())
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
                                        .font(.caption2.bold()).foregroundStyle(.blue).monospacedDigit()
                                        .padding(.horizontal, 9).padding(.vertical, 5)
                                        .background(Color.blue.opacity(0.13), in: Capsule())
                                        .overlay(Capsule().stroke(Color.blue.opacity(0.25), lineWidth: 0.5))
                                }
                                if searchEventCount > 0 {
                                    Text(String(format: "Search slop %.0f%%", telemetry.summary.searchSlopRate * 100))
                                        .font(.caption2.bold()).foregroundStyle(.purple).monospacedDigit()
                                        .padding(.horizontal, 9).padding(.vertical, 5)
                                        .background(Color.purple.opacity(0.13), in: Capsule())
                                        .overlay(Capsule().stroke(Color.purple.opacity(0.25), lineWidth: 0.5))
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
                        .buttonStyle(.bordered)
                        Button { presentShareSheet(telemetry.exportJSONLFile()) } label: {
                            Label("JSONL", systemImage: "doc.text")
                                .font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.85)
                                .frame(maxWidth: .infinity, minHeight: 38)
                        }
                        .buttonStyle(.bordered)
                    }
                    DisclosureGroup("Remote Sync & Options") {
                        VStack(alignment: .leading, spacing: 12) {
                            Toggle("Collect Local Telemetry", isOn: $settings.telemetryEnabled)
                            Toggle("Include Post Snippets", isOn: $settings.telemetryIncludeSnippets)
                            TextField("Endpoint URL (ClickHouse :8123 or Webhook)", text: $settings.telemetryEndpointURL)
                                .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                                .focused($isInputFocused)
                                .textFieldStyle(.roundedBorder)
                            TextField("Username (optional)", text: $settings.telemetryUser)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                                .focused($isInputFocused)
                                .textFieldStyle(.roundedBorder)
                            SecureField("", text: $settings.telemetrySecret, prompt: Text("Password / Token (Keychain)").foregroundColor(.white.opacity(0.65)))
                                .textFieldStyle(.roundedBorder).focused($isInputFocused)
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
                                .buttonStyle(.bordered)
                                .disabled(isTestingSync || telemetry.isSyncing)
                                Button {
                                    Task { _ = await telemetry.syncNow(settings: settings) }
                                } label: {
                                    HStack(spacing: 6) {
                                        if telemetry.isSyncing { ProgressView().scaleEffect(0.7) }
                                        Text("Sync Now")
                                    }
                                    .font(.caption.bold()).frame(maxWidth: .infinity, minHeight: 34)
                                }
                                .buttonStyle(.borderedProminent).disabled(isTestingSync || telemetry.isSyncing)
                                Button("Clear", role: .destructive) { telemetry.clearLocalLog() }
                                    .buttonStyle(.bordered)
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
            .padding(.bottom, 76)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.black)
        .sheet(item: $shareSheetItem) { item in ActivityShareSheet(url: item.url, onComplete: { shareSheetItem = nil }) }
    }

    private func kpiTile(_ label: String, _ value: Int, _ tint: Color) -> some View {
        kpiTile(label, "\(value)", tint)
    }

    private func kpiTile(_ label: String, _ value: String, _ tint: Color) -> some View {
        VStack(spacing: 5) {
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .monospaced))
                .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.65)
            Text(label).font(.caption2.bold()).foregroundStyle(tint)
                .lineLimit(1).minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, minHeight: 64)
        .padding(.vertical, 10).padding(.horizontal, 2)
        .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(tint.opacity(0.16)))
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
        .background(Color(white: 0.055), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.07)))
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
                    IconToggle(icon: "power", title: "Enabled", subtitle: "Master switch", tint: .green, isOn: $settings.enabled)
                    IconToggle(icon: "nosign", title: "Strip Ads", subtitle: "Promoted posts", tint: .red, isOn: $settings.stripAds)
                    IconToggle(icon: "sparkles", title: "Strip Clutter", subtitle: "Prompts & rails", tint: .blue, isOn: $settings.stripClutter)
                    IconToggle(icon: "dot.radiowaves.left.and.right", title: "Strip Telemetry", subtitle: "Trackers & pings", tint: .teal, isOn: $settings.stripTelemetry)
                    IconToggle(icon: "link", title: "Clean Links", subtitle: "Remove tracking params", tint: .purple, isOn: $settings.cleanLinks)
                }
                CardSection(title: "Timeline & Feed UX", icon: "list.bullet", info: "Control what kind of posts appear, including reposts, quotes, replies, and Grok upsells.") {
                    IconToggle(icon: "person.2", title: "Default to Following", subtitle: "Open Following first", tint: .blue, isOn: $settings.defaultFollowing)
                    IconToggle(icon: "clock", title: "Chronological Following", subtitle: "Latest first", tint: .blue, isOn: $settings.chronologicalFollowing)
                    IconToggle(icon: "arrow.2.squarepath", title: "Hide Reposts", subtitle: "Retweets", tint: .orange, isOn: $settings.hideReposts)
                    IconToggle(icon: "quote.bubble", title: "Hide Quotes", subtitle: "Quote posts", tint: .orange, isOn: $settings.hideQuotes)
                    IconToggle(icon: "bubble.left", title: "Hide Replies", subtitle: "Reply chains", tint: .orange, isOn: $settings.hideReplies)
                    IconToggle(icon: "checkmark.seal", title: "Hide Blue-Check Replies", subtitle: "Verified reply spam", tint: .orange, isOn: $settings.hideBlueCheckReplies)
                    IconToggle(icon: "theatermasks", title: "Hide Parody Accounts", subtitle: "Parody / impersonation", tint: .orange, isOn: $settings.hideParodyAccounts)
                    IconToggle(icon: "eye.slash", title: "Hide Vanity Metrics", subtitle: "View counts", tint: .gray, isOn: $settings.hideVanityMetrics)
                    IconToggle(icon: "sparkle", title: "Hide Grok & Premium", subtitle: "Upsells & Grok", tint: .purple, isOn: $settings.hideGrokAndPremium)
                    IconToggle(icon: "nosign", title: "In-Feed Quick Block (⊘)", subtitle: "Show a subtle block button on timeline posts", tint: .red, isOn: $settings.showInFeedQuickBlock)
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
                    HStack(spacing: 8) {
                        ForEach(VideoQualityPreference.allCases) { pref in
                            let selected = settings.videoQuality == pref
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                settings.videoQuality = pref
                            } label: {
                                Text(pref.shortLabel).font(.caption.bold())
                                    .foregroundStyle(selected ? .white : .secondary)
                                    .lineLimit(1).minimumScaleFactor(0.85)
                                    .frame(maxWidth: .infinity, minHeight: 36)
                                    .background((selected ? Color.blue : Color.white).opacity(selected ? 0.9 : 0.07), in: Capsule())
                                    .overlay(Capsule().stroke(selected ? Color.blue : Color.white.opacity(0.1), lineWidth: selected ? 1.2 : 0.7))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .animation(.snappy(duration: 0.2), value: settings.videoQuality)
                    Text(settings.videoQuality.detail).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Toggle("In-Feed Download Button (↓)", isOn: $settings.showVideoDownloadButton)
                    Text("Downloads always save the highest available MP4 quality.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                CardSection(title: "Heuristic Slop Scorer", icon: "gauge", info: "On-device scoring that flags low-effort engagement bait without any AI model or network call.") {
                    IconToggle(icon: "wand.and.stars", title: "Heuristic Slop", subtitle: "On-device scoring", tint: .orange, isOn: $settings.heuristicSlopEnabled)
                    HStack {
                        Text("Threshold").font(.subheadline).foregroundStyle(.white)
                        Spacer()
                        Text("\(Int(settings.heuristicSlopThreshold))").font(.caption.bold()).monospacedDigit()
                            .padding(.horizontal, 8).padding(.vertical, 4).background(Color.orange.opacity(0.15), in: Capsule()).foregroundStyle(.orange)
                    }
                    Slider(value: $settings.heuristicSlopThreshold, in: 30...95, step: 1)
                    Picker("Action", selection: $settings.slopAction) {
                        ForEach(SlopAction.allCases) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(.segmented)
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
                                .background(Color.blue.opacity(0.15), in: Capsule()).foregroundStyle(.blue)
                            Button("Delete", role: .destructive) { settings.removeRule(id: rule.id) }.font(.caption.bold())
                        }
                        .padding(10).background(Color(white: 0.07), in: RoundedRectangle(cornerRadius: 10))
                    }
                    TextField("Pattern", text: $newPattern)
                        .textFieldStyle(.roundedBorder)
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
                    .buttonStyle(.borderedProminent)
                    .disabled(newPattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                CardSection(title: "VIPs, Keywords & Handles", icon: "person.crop.circle", info: "VIP handles are never filtered. Muted keywords and handles are hidden everywhere in the feed.") {
                    Text("VIP handles (never filtered)").font(.caption).foregroundStyle(.secondary)
                    TextEditor(text: $settings.vipHandlesText).frame(minHeight: 50)
                        .padding(8).background(Color(white: 0.07), in: RoundedRectangle(cornerRadius: 10))
                    Text("Muted keywords").font(.caption).foregroundStyle(.secondary)
                    TextEditor(text: $settings.mutedKeywordsText).frame(minHeight: 50)
                        .padding(8).background(Color(white: 0.07), in: RoundedRectangle(cornerRadius: 10))
                    Text("Muted handles").font(.caption).foregroundStyle(.secondary)
                    TextEditor(text: $settings.mutedHandlesText).frame(minHeight: 50)
                        .padding(8).background(Color(white: 0.07), in: RoundedRectangle(cornerRadius: 10))
                }
                CardSection(title: "JSON Export / Import", icon: "doc.text", info: "Back up or restore your filter settings as JSON. API keys stay in the Keychain and are never exported.") {
                    HStack {
                        Button("Export to Clipboard") { UIPasteboard.general.string = settings.exportConfigJSON(); showToast("Exported to clipboard") }
                            .buttonStyle(.bordered)
                        Button("Import from Clipboard") {
                            if let text = UIPasteboard.general.string {
                                let ok = settings.importConfigJSON(text)
                                importStatus = ok ? "Imported" : "Import failed"
                                showToast(ok ? "Config imported" : "Import failed")
                            } else { importStatus = "Clipboard is empty"; showToast("Clipboard is empty") }
                        }
                        .buttonStyle(.bordered)
                    }
                    if !importStatus.isEmpty { Text(importStatus).font(.caption).foregroundStyle(.secondary) }
                }
            }
            .padding(16)
            .padding(.bottom, 76)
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
    @State private var newListName = ""
    @State private var newListHandle = ""
    @State private var listAddHandles: [String: String] = [:]
    @State private var newListPrivate: Bool = true
    @State private var pruneScopeListID: String? = nil
    @State private var pendingDeleteList: TopicFollowList? = nil

    private var listsTab: some View {
        ScrollView {
            VStack(spacing: 14) {
                Picker("Lists", selection: $listsSegment) {
                    Text("X Lists").tag("Follow Lists")
                    Text("Prune").tag("Prune")
                    Text("Blocklists").tag("Ad Blocklists")
                }
                .pickerStyle(.segmented)
                if listsSegment == "Follow Lists" {
                    followListsView
                } else if listsSegment == "Prune" {
                    pruneTimelinesView
                } else {
                    adBlocklistsView
                }
            }
            .padding(16)
            .padding(.bottom, 76)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.black)
        .onAppear { if topicLists.lastXListsSyncAt == nil { topicLists.syncFromX() } }
        .sheet(isPresented: $showAddList) { AddCustomListSheet(listsManager: listsManager) }
        .sheet(item: $nativeFeedList) { list in NativeListFeedView(list: list, topicLists: topicLists, videoDownloader: videoDownloader, onOpenURL: onOpenURL) }
    }

    private var followListsView: some View {
        VStack(spacing: 14) {
            CardSection(title: "My X Lists", icon: "list.bullet.rectangle.portrait", info: "Your real X Lists synced with your X account. Pin a list to add it directly to X's top timelines, manage members, or audit for slop in Prune.") {
                HStack(spacing: 8) {
                    Button("Sync from X") { topicLists.syncFromX() }.buttonStyle(.bordered).accessibilityIdentifier("syncXListsButton")
                    if topicLists.isSyncingXLists { ProgressView().scaleEffect(0.8) }
                    if let s = topicLists.xListsStatus, !s.isEmpty { Text(s).font(.caption.bold()).foregroundStyle(.green).padding(.horizontal, 8).padding(.vertical, 4).background(Color.green.opacity(0.15), in: Capsule()) }
                    if let e = topicLists.xListsError, !e.isEmpty { Text(e).font(.caption.bold()).foregroundStyle(xgateAmber) }
                }
                TextField("New X List name", text: $newListName).textFieldStyle(.roundedBorder)
                        .focused($isInputFocused)
                HStack(spacing: 8) {
                    TextField("@handle (optional)", text: $newListHandle)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder).focused($isInputFocused)
                    Button("+ Create on X") {
                        let name = newListName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !name.isEmpty else { return }
                        topicLists.createListOnX(name: name, topic: topicLists.discoverTopic, handles: newListHandle.isEmpty ? [] : [newListHandle], isPrivate: newListPrivate, pin: true)
                        newListName = ""; newListHandle = ""
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(newListName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Toggle("Private X List", isOn: $newListPrivate).font(.caption.bold())
                if topicLists.lists.isEmpty {
                    Text("No X Lists yet — tap Sync from X or create one above.").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(topicLists.lists) { list in
                    followListCard(list)
                }
            }
            if !duplicateAddNote.isEmpty {
                Text(duplicateAddNote).font(.caption.bold()).foregroundStyle(xgateAmber)
            }
            CardSection(title: "Discover Accounts by Topic", icon: "magnifyingglass", info: "Search live X for real accounts posting about a topic, then save the best ones straight to a real X List pinned to your X timelines.") {
                TextField("Topic (e.g. local LLMs, SwiftUI, robotics)", text: $topicLists.discoverTopic)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder).focused($isInputFocused)
                HStack(spacing: 10) {
                    Button {
                        if let url = topicLists.searchURLForTopic(topicLists.discoverTopic) { onOpenURL(url); dismiss() }
                    } label: {
                        Label("Scan X", systemImage: "magnifyingglass")
                            .font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.85).frame(maxWidth: .infinity, minHeight: 38)
                    }
                    .buttonStyle(.bordered)
                    .disabled(topicLists.searchURLForTopic(topicLists.discoverTopic) == nil)
                    Button {
                        topicLists.discoverTopicLive(query: topicLists.discoverTopic, settings: settings, fallback: settings.feedBuffer)
                    } label: {
                        HStack(spacing: 6) { if topicLists.isSearchingTopic { ProgressView().scaleEffect(0.7) }; Text("Discover") }
                            .font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.85).frame(maxWidth: .infinity, minHeight: 38)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(topicLists.isSearchingTopic || topicLists.discoverTopic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if topicLists.isSearchingTopic {
                    HStack(spacing: 8) { ProgressView().scaleEffect(0.8); Text("Searching live X for \u{201C}\(topicLists.discoverTopic)\u{201D} (Top + People)\u{2026}") }.font(.caption).foregroundStyle(.secondary)
                }
                if let err = topicLists.searchError, !err.isEmpty { Text(err).font(.caption).foregroundStyle(xgateAmber) }
                if !topicLists.discoveredAccounts.isEmpty {
                    Button("Create X List & Pin (\(topicLists.discoveredAccounts.count))") {
                        topicLists.createListOnX(name: topicLists.lastDiscoveryTopic.isEmpty ? "Curated" : topicLists.lastDiscoveryTopic, topic: topicLists.lastDiscoveryTopic, handles: topicLists.discoveredAccounts.map(\.handle), isPrivate: true, pin: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("createXListFromDiscover")
                    Text("Discovered Accounts").font(.subheadline.bold()).foregroundStyle(.white)
                    ForEach(topicLists.discoveredAccounts) { account in discoveredAccountCard(account) }
                } else if !topicLists.isSearchingTopic && topicLists.lastDiscoveryTopic.isEmpty == false && topicLists.suggestions.isEmpty {
                    Text("No accounts matched. Tip: add a keyword, e.g. \u{201C}\(topicLists.discoverTopic) benchmarks\u{201D}.").font(.caption).foregroundStyle(.secondary)
                }
                if topicLists.suggestions.isEmpty {
                    Text("Tap Discover for a live X search, or Scan X to collect posts first")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if !topicLists.suggestions.isEmpty && topicLists.suggestions.allSatisfy({ $0.matchedTerms.isEmpty }) && !topicLists.lastDiscoveryTopic.isEmpty {
                    Text("No exact keyword matches in collected posts — showing top clean high-signal authors. Tap Scan X Search first to collect posts on this topic.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if !topicLists.suggestions.isEmpty {
                    Text("Suggested Accounts").font(.subheadline.bold()).foregroundStyle(.white)
                    ForEach(topicLists.suggestions) { suggestion in
                        suggestionCard(suggestion)
                    }
                }
            }
        }
    }

    private func suggestionCard(_ suggestion: AccountSuggestion) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("@\(suggestion.handle)").font(.subheadline.bold()).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
                Spacer()
                Text(String(format: "%.1f", suggestion.signalScore)).font(.caption2.bold()).monospacedDigit()
                    .padding(.horizontal, 7).padding(.vertical, 3).background(Color.blue.opacity(0.15), in: Capsule()).foregroundStyle(.blue)
            }
            Text("\(suggestion.displayName) · \(suggestion.organicCount) post\(suggestion.organicCount == 1 ? "" : "s")").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            if !suggestion.bio.isEmpty { Text(suggestion.bio).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            if !suggestion.matchedTerms.isEmpty {
                Text("Matches: \(suggestion.matchedTerms.joined(separator: ", "))").font(.caption2).foregroundStyle(.teal)
            }
            if !suggestion.sampleText.isEmpty { Text(suggestion.sampleText).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            HStack(spacing: 8) {
                if let url = topicLists.profileURL(for: suggestion.handle) {
                    Button { onOpenURL(url); dismiss() } label: { Text("Profile").font(.caption.bold()).frame(maxWidth: .infinity, minHeight: 30) }
                        .buttonStyle(.bordered)
                }
                Menu {
                    if topicLists.lists.isEmpty {
                        Button("+ New X List for \(topicLists.lastDiscoveryTopic.isEmpty ? "topic" : topicLists.lastDiscoveryTopic)") {
                            topicLists.createListOnX(name: topicLists.lastDiscoveryTopic.isEmpty ? "Follow List" : topicLists.lastDiscoveryTopic, topic: topicLists.lastDiscoveryTopic, handles: [suggestion.handle], isPrivate: true, pin: true)
                        }
                    } else {
                        ForEach(topicLists.lists) { list in
                            Button(list.name) {
                                if !topicLists.addHandleOnX(suggestion.handle, to: list.id) { duplicateAddNote = "Already in list" } else { duplicateAddNote = "" }
                            }
                        }
                        Divider()
                        Button("+ New X List for \(topicLists.lastDiscoveryTopic.isEmpty ? "topic" : topicLists.lastDiscoveryTopic)") {
                            topicLists.createListOnX(name: topicLists.lastDiscoveryTopic.isEmpty ? "Follow List" : topicLists.lastDiscoveryTopic, topic: topicLists.lastDiscoveryTopic, handles: [suggestion.handle], isPrivate: true, pin: true)
                        }
                    }
                } label: {
                    Text("+ Add to X List").font(.caption.bold()).frame(maxWidth: .infinity, minHeight: 30)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(12).background(Color(white: 0.07), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.07)))
    }

    private func discoveredAccountCard(_ account: DiscoveredAccount) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("@\(account.handle)").font(.subheadline.bold()).foregroundStyle(.white)
                if account.verified { Image(systemName: "checkmark.seal.fill").foregroundStyle(.blue).font(.caption) }
                Spacer()
                Text(TopicListsManager.formatFollowerCount(account.followers)).font(.caption2.bold()).monospacedDigit().padding(.horizontal, 7).padding(.vertical, 3).background(Color.blue.opacity(0.15), in: Capsule()).foregroundStyle(.blue)
            }
            Text(account.displayName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            if !account.bio.isEmpty { Text(account.bio).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            Text(account.whyFollow).font(.caption).foregroundStyle(.teal).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                if let url = topicLists.profileURL(for: account.handle) {
                    Button { onOpenURL(url); dismiss() } label: { Text("Open Profile").font(.caption.bold()).frame(maxWidth: .infinity, minHeight: 30) }.buttonStyle(.bordered)
                }
                Menu {
                    if topicLists.lists.isEmpty { Button("+ New X List for \(topicLists.lastDiscoveryTopic)") { topicLists.createListOnX(name: topicLists.lastDiscoveryTopic.isEmpty ? "Follow List" : topicLists.lastDiscoveryTopic, topic: topicLists.lastDiscoveryTopic, handles: [account.handle], isPrivate: true, pin: true) } }
                    else { ForEach(topicLists.lists) { list in Button(list.name) { if !topicLists.addHandleOnX(account.handle, to: list.id) { duplicateAddNote = "Already in list" } else { duplicateAddNote = "" } } }; Divider(); Button("+ New X List") { topicLists.createListOnX(name: topicLists.lastDiscoveryTopic.isEmpty ? "Follow List" : topicLists.lastDiscoveryTopic, topic: topicLists.lastDiscoveryTopic, handles: [account.handle], isPrivate: true, pin: true) } }
                } label: { Text("+ Add to X List").font(.caption.bold()).frame(maxWidth: .infinity, minHeight: 30) }.buttonStyle(.borderedProminent)
            }
        }.padding(12).background(Color(white: 0.07), in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.07)))
    }

    private func followListCard(_ list: TopicFollowList) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(list.name).font(.subheadline.bold()).foregroundStyle(.white).lineLimit(1)
                if list.isPrivate { Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.secondary) }
                Spacer()
                Button { topicLists.setPinnedOnX(!list.isPinned, for: list.id) } label: {
                    Label(list.isPinned ? "Pinned" : "Pin on X", systemImage: list.isPinned ? "pin.fill" : "pin")
                        .font(.caption.bold())
                }
                .buttonStyle(.bordered)
                .tint(list.isPinned ? xgateAmber : .blue)
                .accessibilityIdentifier("pinListButton")
                .accessibilityLabel(list.isPinned ? "Unpin from X top For you | Following bar" : "Pin into X top For you | Following bar")
                .help(list.isPinned ? "Pinned into X's top For you | Following bar" : "Pin into X's top For you | Following bar")
                Button(role: .destructive) { if list.isSyncedToX { pendingDeleteList = list } else { topicLists.deleteList(id: list.id) } } label: {
                    Image(systemName: "trash").font(.caption.bold())
                }
                .accessibilityLabel("Delete \(list.name)")
                .confirmationDialog("Delete this X List?", isPresented: Binding(get: { pendingDeleteList?.id == list.id }, set: { if !$0 { pendingDeleteList = nil } }), titleVisibility: .visible) {
                    Button("Delete from X", role: .destructive) { if let l = pendingDeleteList { topicLists.deleteListOnX(id: l.id) }; pendingDeleteList = nil }
                    Button("Cancel", role: .cancel) { pendingDeleteList = nil }
                }
            }
            HStack(spacing: 6) {
                if list.isSyncedToX {
                    Text("On X").font(.caption2.bold()).foregroundStyle(.teal).padding(.horizontal, 7).padding(.vertical, 3).background(Color.teal.opacity(0.15), in: Capsule())
                } else {
                    Text("Local").font(.caption2.bold()).foregroundStyle(.secondary).padding(.horizontal, 7).padding(.vertical, 3).background(Color.white.opacity(0.1), in: Capsule())
                    Button("Push to X") { topicLists.pushLocalListToX(list) }.font(.caption2.bold()).buttonStyle(.bordered)
                }
                Text("\(list.displayMemberCount) member\(list.displayMemberCount == 1 ? "" : "s")").font(.caption2.bold())
                    .padding(.horizontal, 7).padding(.vertical, 3).background(Color.blue.opacity(0.15), in: Capsule()).foregroundStyle(.blue)
                if TimelineAuditor.auditList(list, tweets: topicLists.tweets(for: list.id), settings: settings).contains(where: { $0.verdict == .noisy }) {
                    Text("Prune").font(.caption2.bold()).foregroundStyle(.red)
                        .padding(.horizontal, 7).padding(.vertical, 3).background(Color.red.opacity(0.15), in: Capsule())
                }
                Spacer()
            }
            if list.isSyncedToX && list.handles.isEmpty && list.memberCount > 0 {
                Button { topicLists.loadMembersFromX(for: list) } label: {
                    HStack { if topicLists.loadingMembersListIDs.contains(list.id) { ProgressView().scaleEffect(0.7) }; Text("Load Members from X") }.font(.caption.bold()).frame(maxWidth: .infinity, minHeight: 34)
                }.buttonStyle(.bordered).disabled(topicLists.loadingMembersListIDs.contains(list.id))
            }
            if !list.handles.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(list.handles, id: \.self) { handle in
                            HStack(spacing: 4) {
                                Text("@\(handle)").font(.caption.bold()).foregroundStyle(.white)
                                Button { topicLists.removeHandleOnX(handle, from: list.id) } label: {
                                    Image(systemName: "xmark").font(.caption2.bold()).foregroundStyle(.secondary)
                                }
                            }
                            .padding(.horizontal, 9).padding(.vertical, 6)
                            .background(Color.white.opacity(0.08), in: Capsule())
                        }
                    }
                }
            }
            HStack(spacing: 8) {
                TextField("+ @handle", text: Binding(get: { listAddHandles[list.id] ?? "" }, set: { listAddHandles[list.id] = $0 }))
                    .textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder).focused($isInputFocused)
                Button("Add") {
                    if let value = listAddHandles[list.id], !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        if topicLists.addHandleOnX(value, to: list.id) {
                            addHandleNotes[list.id] = nil; listAddHandles[list.id] = ""
                        } else {
                            addHandleNotes[list.id] = "Already in list"
                        }
                    }
                }.buttonStyle(.bordered)
                if let note = addHandleNotes[list.id] {
                    Text(note).font(.caption.bold()).foregroundStyle(xgateAmber)
                }
            }
            Button { nativeFeedList = list } label: {
                Label("Native Feed", systemImage: "list.bullet.rectangle.portrait")
                    .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 42)
            }
            .buttonStyle(.borderedProminent).tint(.blue)
            .accessibilityIdentifier("nativeFeedButton")
            .disabled(list.handles.isEmpty && list.memberCount == 0)
            Button {
                if let url = topicLists.liveFeedURL(for: list) { onOpenURL(url); dismiss() }
            } label: {
                Label("Open Timeline on X", systemImage: "safari")
                    .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 42)
            }
            .buttonStyle(.bordered)
            .disabled(topicLists.liveFeedURL(for: list) == nil)
            Button {
                pruneScopeListID = list.id
                topicLists.loadMembersFromX(for: list)
                topicLists.loadTimelineFromX(for: list)
                listsSegment = "Prune"
            } label: {
                Label("Prune / Audit", systemImage: "scissors")
                    .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 42)
            }
            .buttonStyle(.bordered)
        }
        .padding(12).background(Color(white: 0.07), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.07)))
    }

    @State private var showCleanInPrune = false
    @State private var pruneRefreshToken = 0

    private var pruneAudit: [AuditedAccount] {
        let _ = pruneRefreshToken
        if let list = topicLists.lists.first(where: { $0.id == pruneScopeListID }) {
            return TimelineAuditor.auditList(list, tweets: topicLists.tweets(for: list.id), settings: settings)
        }
        let recent: [TelemetryEvent] = settings.recentEvents.map { event in
            TelemetryEvent(ts: "", device: "", app_version: "", surface: event.surface,
                           tweet_id: event.tweetId, handle: event.handle, is_blue: 0, is_reply: 0,
                           is_repost: 0, has_media: 0, snippet: event.snippet, decision: event.category,
                           engine: "ui", score: event.score ?? 0, reason: event.reason, latency_ms: 0)
        }
        // Merge real persisted TelemetryStore events (apple_ai / heuristic) with
        // in-memory recent events, deduped by tweet_id + decision.
        var seen = Set<String>()
        var events: [TelemetryEvent] = []
        for event in telemetry.allEventsSnapshot() + recent {
            if !event.tweet_id.isEmpty {
                let key = "\(event.tweet_id)|\(event.decision)"
                guard seen.insert(key).inserted else { continue }
            }
            events.append(event)
        }
        return TimelineAuditor.audit(events: events, feedBuffer: settings.feedBuffer, lists: topicLists.lists, settings: settings)
    }

    private var pruneTimelinesView: some View {
        let audit = pruneAudit
        let noisy = audit.filter { $0.verdict == .noisy }
        let watch = audit.filter { $0.verdict == .watch }
        let clean = audit.filter { $0.verdict == .clean }
        return VStack(spacing: 14) {
            CardSection(title: "Timeline Hygiene", icon: "scissors", info: "Reviews accounts from your Following feed and Follow Lists using on-device telemetry & heuristics. Mute locally, prune from a list, or jump straight to their profile to unfollow on X.") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Button("Home & Following") { pruneScopeListID = nil }.font(.caption.bold()).padding(.horizontal, 10).padding(.vertical, 6).background(pruneScopeListID == nil ? Color.blue : Color.white.opacity(0.08), in: Capsule()).foregroundStyle(pruneScopeListID == nil ? .white : .secondary)
                        ForEach(topicLists.lists) { list in
                            Button(list.name) {
                                pruneScopeListID = list.id
                                if topicLists.cachedFeedsByListID[list.id]?.isEmpty != false { topicLists.loadTimelineFromX(for: list) }
                                if list.handles.isEmpty { topicLists.loadMembersFromX(for: list) }
                            }.font(.caption.bold()).padding(.horizontal, 10).padding(.vertical, 6).background(pruneScopeListID == list.id ? Color.blue : Color.white.opacity(0.08), in: Capsule()).foregroundStyle(pruneScopeListID == list.id ? .white : .secondary)
                        }
                    }
                }
                if let scoped = topicLists.lists.first(where: { $0.id == pruneScopeListID }), topicLists.isLoadingNativeFeed || topicLists.loadingMembersListIDs.contains(scoped.id) {
                    HStack(spacing: 8) { ProgressView().scaleEffect(0.8); Text("Loading \(scoped.name) from X…").font(.caption).foregroundStyle(.secondary) }
                }
                HStack(spacing: 8) {
                    pruneStat("Noisy", noisy.count, .red)
                    pruneStat("Watch", watch.count, xgateAmber)
                    pruneStat("Clean", clean.count, .green)
                    Spacer()
                    Button("Refresh Audit") { pruneRefreshToken += 1 }.buttonStyle(.bordered)
                }
                if audit.isEmpty {
                    Text("Scroll your Following or For You feed to analyze accounts locally.").font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(noisy + watch) { account in pruneAccountRow(account) }
                    Toggle("Show Clean high-signal accounts", isOn: $showCleanInPrune)
                    if showCleanInPrune { ForEach(clean) { account in pruneAccountRow(account) } }
                }
            }
        }
    }

    private func pruneStat(_ label: String, _ count: Int, _ tint: Color) -> some View {
        VStack(spacing: 2) {
            Text("\(count)").font(.headline.bold()).foregroundStyle(.white).monospacedDigit()
            Text(label).font(.caption2.bold()).foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
    }

    private func pruneAccountRow(_ account: AuditedAccount) -> some View {
        let badge: String = account.verdict == .clean ? "Clean · \(account.postsSeen) post\(account.postsSeen == 1 ? "" : "s")" : "\(account.slopCount)/\(account.postsSeen) slop"
        let tint: Color = account.verdict == .noisy ? .red : account.verdict == .watch ? xgateAmber : .green
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("@\(account.handle)").font(.subheadline.bold()).foregroundStyle(.white)
                Text(badge).font(.caption2.bold()).foregroundStyle(tint)
                    .padding(.horizontal, 7).padding(.vertical, 3).background(tint.opacity(0.15), in: Capsule())
                if account.isMuted { Text("Muted").font(.caption2.bold()).foregroundStyle(.secondary) }
                if account.isVIP { Text("VIP").font(.caption2.bold()).foregroundStyle(.green) }
                Spacer()
            }
            if !account.topReasons.isEmpty { Text(account.topReasons.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary) }
            if !account.inListNames.isEmpty { Text("In: \(account.inListNames.joined(separator: ", "))").font(.caption).foregroundStyle(.teal) }
            if !account.sampleSnippet.isEmpty { Text(account.sampleSnippet).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button("Mute") { settings.muteAuthor(account.handle) }.buttonStyle(.bordered).font(.caption.bold())
                    Button("Unfollow") { if let url = URL(string: "https://x.com/\(account.handle)") { onOpenURL(url) }; dismiss() }.buttonStyle(.bordered).font(.caption.bold())
                    if !account.inListIDs.isEmpty {
                        Button("Prune") { if let scoped = pruneScopeListID { topicLists.removeHandleOnX(account.handle, from: scoped) } else { for id in account.inListIDs { topicLists.removeHandleOnX(account.handle, from: id) } } }.buttonStyle(.bordered).font(.caption.bold())
                    }
                    Button("VIP") { settings.addVIP(account.handle) }.buttonStyle(.bordered).font(.caption.bold())
                    if account.verdict == .clean {
                        Menu {
                            ForEach(topicLists.lists) { list in Button(list.name) { topicLists.addHandleOnX(account.handle, to: list.id) } }
                            Divider()
                            Button("+ New X List") { topicLists.createListOnX(name: "High Signal", topic: "", handles: [account.handle], isPrivate: true, pin: true) }
                        } label: { Text("+ Add to X List").font(.caption.bold()) }.buttonStyle(.borderedProminent)
                    }
                }
            }
        }
        .padding(12).background(Color(white: 0.07), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.07)))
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
                                ProgressView().scaleEffect(0.7)
                            } else {
                                Image(systemName: "arrow.clockwise").font(.subheadline.bold())
                            }
                            Text("Update All Lists").font(.subheadline.bold())
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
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
                            Image(systemName: "plus.circle.fill").font(.title2).foregroundStyle(.blue)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Add Custom List URL").font(.subheadline.bold()).foregroundStyle(.white)
                                Text("Fetch an adblock or X mutes list from an HTTP(S) URL.")
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.blue)
                        }
                        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                        .padding(14)
                        .background(Color.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(
                            Color.blue.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [6, 4])
                        ))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
            .padding(.bottom, 76)
    }

    private func listCard(_ sub: FilterListSubscription, isCustom: Bool = false) -> some View {
        let status = xgateListStatus(sub)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(sub.name).font(.subheadline.bold()).foregroundStyle(.white)
                        .lineLimit(2).minimumScaleFactor(0.85)
                    Text(sub.kind == .adblock ? "Ad & tracker list" : "X mutes & slop list")
                        .font(.caption2.bold()).foregroundStyle(.blue)
                    Text(sub.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                }
                .layoutPriority(1)
                Spacer(minLength: 4)
                Text(xgateRuleCount(sub.ruleCount)).font(.caption2.bold()).monospacedDigit()
                    .fixedSize().padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color.blue.opacity(0.14), in: Capsule())
                    .overlay(Capsule().stroke(Color.blue.opacity(0.25), lineWidth: 0.5))
                    .foregroundStyle(.blue)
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
        .background(Color(white: 0.07), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.07)))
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
        let tint: Color
        let subtitle: String
    }

    private var engineInfos: [EngineInfo] {
        [
            .init(mode: .auto, icon: "wand.and.stars", tint: .blue, subtitle: "Apple Intelligence (On-Device) · Custom Judge/BYO if configured"),
            .init(mode: .fleetJudge, icon: "server.rack", tint: .teal, subtitle: "Uses your configured custom judge endpoint."),
            .init(mode: .appleIntelligence, icon: "apple.logo", tint: .blue, subtitle: "On-Device Apple Intelligence · Zero API Keys · 100% Private."),
            .init(mode: .byoOpenAI, icon: "cpu", tint: .purple, subtitle: "Uses your OpenAI-compatible model and API key."),
            .init(mode: .off, icon: "gauge", tint: .orange, subtitle: "Keeps only the on-device heuristic scorer."),
        ]
    }

    private var aiBrainTab: some View {
        ScrollView {
            VStack(spacing: 14) {
                CardSection(title: "On-Device Apple Intelligence", icon: "apple.logo", info: "Apple Intelligence runs entirely on your device with no API keys. Use it to judge slop privately and offline.") {
                    Text("On-Device Apple Intelligence · Zero API Keys · 100% Private")
                        .font(.subheadline.bold()).foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                    fullyLocalBadge
                    HStack {
                        Text(slopBrain.appleIntelligenceStatus).font(.caption.bold())
                            .lineLimit(2).minimumScaleFactor(0.85).layoutPriority(1)
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background((slopBrain.appleIntelligenceStatus.hasPrefix("Available") ? Color.green : xgateAmber).opacity(0.15), in: Capsule())
                            .foregroundStyle(slopBrain.appleIntelligenceStatus.hasPrefix("Available") ? Color.green : xgateAmber)
                        Spacer()
                        Button("Refresh") { slopBrain.refreshAppleIntelligenceStatus() }.font(.caption.bold())
                    }
                    Picker("Engine", selection: $settings.aiEngine) {
                        ForEach(AIEngineMode.allCases) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .accessibilityLabel("AI engine")
                    HStack {
                        Text("Sensitivity").font(.subheadline).foregroundStyle(.white)
                        Spacer()
                        Text("\(Int((settings.aiSlopThreshold * 100).rounded()))%").font(.caption.bold()).monospacedDigit()
                            .padding(.horizontal, 8).padding(.vertical, 4).background(Color.purple.opacity(0.15), in: Capsule()).foregroundStyle(.purple)
                    }
                    Slider(value: $settings.aiSlopThreshold, in: 0.50...0.95, step: 0.01)
                    .accessibilityLabel("AI sensitivity threshold")
                }
                CardSection(title: "Engine", icon: "brain", info: "Choose how slop is judged: on-device Apple Intelligence, a custom judge, your own model, or heuristics only.") {
                    VStack(spacing: 10) {
                        ForEach(engineInfos, id: \.mode) { info in
                            let active = settings.aiEngine == info.mode
                            Button { settings.aiEngine = info.mode } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: info.icon).font(.title3).foregroundStyle(info.tint)
                                        .frame(width: 38, height: 38)
                                        .background(info.tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 11))
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(info.mode == .fleetJudge ? "Custom Judge" : info.mode.displayName)
                                            .font(.subheadline.bold()).foregroundStyle(.white)
                                            .lineLimit(2).minimumScaleFactor(0.85)
                                        Text(info.subtitle).font(.caption).foregroundStyle(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                            .lineLimit(3).minimumScaleFactor(0.9)
                                            .frame(maxWidth: .infinity, minHeight: 28, alignment: .topLeading)
                                    }
                                    Spacer(minLength: 4)
                                    Image(systemName: active ? "checkmark.circle.fill" : "circle")
                                        .font(.title3).foregroundStyle(active ? info.tint : Color.white.opacity(0.25))
                                }
                                .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
                                .padding(12)
                                .background(RoundedRectangle(cornerRadius: 16).fill(active ? info.tint.opacity(0.18) : Color(white: 0.07)))
                                .overlay(RoundedRectangle(cornerRadius: 16).stroke(active ? info.tint : Color.white.opacity(0.08), lineWidth: active ? 1.5 : 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .animation(.snappy(duration: 0.2), value: settings.aiEngine)
                }
                Button {
                    showAdvancedAI.toggle()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: showAdvancedAI ? "chevron.down" : "chevron.right")
                            .font(.caption.bold())
                        Text("Advanced · External AI & APIs")
                            .font(.subheadline.bold())
                            .foregroundStyle(.white)
                        Spacer(minLength: 8)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("advancedAI.disclosure")
                .accessibilityLabel("Advanced · External AI & APIs")
                .accessibilityValue(showAdvancedAI ? "expanded" : "collapsed")
                if showAdvancedAI {
                    VStack(spacing: 14) {
                CardSection(title: "Custom Judge", icon: "server.rack", info: "Point xtrmntr at a local or self-hosted judge server, or JEV Cloud, to classify posts with a dedicated model.") {
                    HStack(spacing: 8) {
                        ForEach(JudgeProviderPreset.allCases) { preset in
                            let active = settings.judgeProvider == preset
                            Button { settings.applyJudgePreset(preset) } label: {
                                Text(preset.displayName).font(.caption2.bold()).foregroundStyle(active ? .white : .secondary)
                                    .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, minHeight: 36)
                                    .background((active ? Color.teal : Color.white).opacity(active ? 0.24 : 0.07), in: RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(active ? Color.teal : Color.white.opacity(0.1), lineWidth: active ? 1.2 : 0.7))
                            }.buttonStyle(.plain).accessibilityIdentifier("judgePreset.\(preset.rawValue)")
                        }
                    }
                    .animation(.snappy(duration: 0.2), value: settings.judgeProvider)
                    TextField(settings.judgeProvider.defaultURL.isEmpty ? "http://host:8611/v1/systemone" : settings.judgeProvider.defaultURL, text: $settings.fleetJudgeURL)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder).focused($isInputFocused)
                    TextField(settings.judgeProvider.defaultModel, text: $settings.judgeModel)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder).focused($isInputFocused)
                    SecureField("API Key (Keychain \u{2014} required for JEV Cloud, optional for local)", text: $settings.judgeAPIKey).textFieldStyle(.roundedBorder).focused($isInputFocused)
                    HStack {
                        Button(testingFleet ? "Testing\u{2026}" : "Test Judge") {
                            testingFleet = true
                            Task { judgeResult = await slopBrain.testFleetJudge(settings: settings); fleetResult = judgeResult; testingFleet = false }
                        }.buttonStyle(.bordered).disabled(testingFleet)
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
                                    .background((active ? Color.purple : Color.white).opacity(active ? 0.24 : 0.07), in: RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(active ? Color.purple : Color.white.opacity(0.1), lineWidth: active ? 1.2 : 0.7))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .animation(.snappy(duration: 0.2), value: settings.byoProvider)
                    TextField("https://api.openai.com/v1", text: $settings.byoBaseURL)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder)
                        .focused($isInputFocused)
                    TextField("gpt-4.1-mini", text: $settings.byoModel)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder)
                        .focused($isInputFocused)
                    SecureField("Optional — leave blank for on-device AI", text: $settings.byoAPIKey).textFieldStyle(.roundedBorder).focused($isInputFocused)
                    HStack {
                        Button(testingBYO ? "Testing…" : "Test BYO") {
                            testingBYO = true
                            Task {
                                byoResult = await slopBrain.testBYO(baseURL: settings.byoBaseURL, apiKey: settings.byoAPIKey, provider: settings.byoProvider)
                                testingBYO = false
                            }
                        }
                        .buttonStyle(.bordered).disabled(testingBYO)
                        if !byoResult.isEmpty {
                            Text(byoResult).font(.caption.bold()).monospacedDigit()
                                .foregroundStyle(byoResult.hasPrefix("HTTP 2") ? .green : .red)
                        }
                    }
                }
                }
                }
                CardSection(title: "Slop Taste Prompt", icon: "text.quote", info: "Describe what counts as slop for you. The AI judge uses this prompt to tune its decisions.") {
                    TextEditor(text: $settings.aiSlopPrompt).frame(minHeight: 90)
                        .padding(8).background(Color(white: 0.07), in: RoundedRectangle(cornerRadius: 10))
                    Button("Clear AI Cache") { slopBrain.clearCache() }.buttonStyle(.bordered)
                }
            }
            .padding(16)
            .padding(.bottom, 76)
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
                    HStack(spacing: 8) {
                        Text(feedCurator.activeEngineLabel.isEmpty ? "Not run yet" : feedCurator.activeEngineLabel)
                            .font(.caption.bold()).padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Color.blue.opacity(0.15), in: Capsule()).foregroundStyle(.blue)
                        Text("Digest curates the Home/Search posts you have scrolled using your selected AI Brain engine.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                CardSection(title: "Topics", icon: "tag", info: "Comma-separated topics for the digest. Curate Feed groups recent posts under these topics.") {
                    TextEditor(text: $settings.curatorTopicsText).frame(minHeight: 60)
                        .padding(8).background(Color(white: 0.07), in: RoundedRectangle(cornerRadius: 10))
                    Button {
                        Task { await feedCurator.curate(tweets: settings.feedBuffer, settings: settings) }
                    } label: {
                        HStack { if feedCurator.isCurating { ProgressView().tint(.white) }; Text("Curate Feed (\(settings.feedBuffer.count) posts)") }
                            .font(.headline).foregroundStyle(.white).frame(maxWidth: .infinity).padding(.vertical, 13)
                            .background(LinearGradient(colors: [.blue, .purple], startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 14))
                    }
                    .disabled(feedCurator.isCurating)
                    if !feedCurator.statusMessage.isEmpty { Text(feedCurator.statusMessage).font(.caption).foregroundStyle(.secondary) }
                }
                ForEach(Array(feedCurator.sections.enumerated()), id: \.element.id) { index, section in
                    let tint: Color = [.blue, .orange, .green, .purple, .teal][index % 5]
                    CardSection(title: section.topic, icon: "newspaper") {
                        ForEach(section.picks) { pick in
                            Button {
                                if let url = URL(string: pick.url) { onOpenURL(url) }
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    RoundedRectangle(cornerRadius: 2).fill(tint).frame(width: 4)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("@\(pick.handle.drop(while: { $0 == "@" }))").font(.caption.bold()).foregroundStyle(.white)
                                        Text(pick.whyItMatters).font(.subheadline).foregroundStyle(.white).lineLimit(2)
                                        if !pick.snippet.isEmpty { Text(pick.snippet).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                                }
                                .padding(10).background(Color(white: 0.07), in: RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(16)
            .padding(.bottom, 76)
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
                                .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent).tint(.blue)
                    }

                    Button {
                        logUserFeedback(action: "manual_fn", reason: "manual_hide")
                        settings.hideTweet(id: post.id, handle: post.handle, snippet: post.text)
                        onHidePost(post.id)
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "nosign").font(.title2.bold())
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Hide This Post").font(.headline).foregroundStyle(.red)
                                Text("Remove it from your timeline and future responses")
                                    .font(.caption).foregroundStyle(.red.opacity(0.75)).lineLimit(2)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right").font(.caption.bold())
                        }
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Color.red.opacity(0.14)))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.red.opacity(0.35), lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    CardSection(title: "Mute @\(displayHandle)", icon: "speaker.slash") {
                        Picker("Duration", selection: $muteDuration) {
                            ForEach(MuteDuration.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        Button {
                            logUserFeedback(action: "manual_mute", reason: "manual_mute")
                            settings.muteAuthor(post.handle, expiresInHours: muteDuration.hours)
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                            dismiss()
                        } label: {
                            Text("Mute").font(.subheadline.bold())
                                .frame(maxWidth: .infinity, minHeight: 40)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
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
                                            Text(candidate).lineLimit(1).minimumScaleFactor(0.7)
                                            if muted { Image(systemName: "checkmark").font(.caption2.bold()) }
                                        }
                                        .font(.caption.bold())
                                        .foregroundStyle(muted ? Color.green : Color.white)
                                        .padding(.horizontal, 11).padding(.vertical, 7)
                                        .background((muted ? Color.green : Color.white).opacity(muted ? 0.16 : 0.07), in: Capsule())
                                        .overlay(Capsule().stroke((muted ? Color.green : Color.white).opacity(muted ? 0.35 : 0.12), lineWidth: 0.7))
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(muted)
                                }
                            }
                        }
                        Text("Tap a word, hashtag, or domain to mute similar text")
                            .font(.caption2).foregroundStyle(.secondary)
                    }

                    CardSection(title: "Train AI Slop Taste", icon: "brain") {
                        Button { settings.appendSlopTasteHint(slopTasteHint) } label: {
                            Label("Flag similar as Slop", systemImage: "flag.fill")
                                .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 40)
                        }
                        .buttonStyle(.bordered)
                        .tint(.orange)
                        Button {
                            logUserFeedback(action: "allowed_fp", reason: "manual_allow")
                            settings.allowAuthor(post.handle)
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                            dismiss()
                        } label: {
                            Label("Always Allow @\(displayHandle)", systemImage: "checkmark.seal")
                                .font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity, minHeight: 40)
                        }
                        .buttonStyle(.bordered)
                        .tint(.green)
                        .disabled(post.handle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(16)
                .padding(.bottom, 76)
            }
            .scrollDismissesKeyboard(.interactively)
        .background(Color.black)
            .navigationTitle("Post Actions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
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
                        TextField("Name", text: $name).textFieldStyle(.roundedBorder)
                        TextField("URL (https://…)", text: $url)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder)
                        Picker("Kind", selection: $kind) {
                            ForEach(FilterListKind.allCases) { Text($0.displayName).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        Text("Adblock: ||domain^, hosts files, twitter-ads.txt. X Mutes: @handle lines or keywords.")
                            .font(.caption).foregroundStyle(.secondary)
                        if !error.isEmpty { Text(error).font(.caption.bold()).foregroundStyle(.red) }
                        Button(adding ? "Fetching…" : "Add & Fetch") {
                            adding = true
                            Task {
                                if let msg = await listsManager.addCustomList(name: name, url: url, kind: kind) {
                                    error = msg; adding = false
                                } else { dismiss() }
                            }
                        }
                        .buttonStyle(.borderedProminent).frame(maxWidth: .infinity)
                        .disabled(adding || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(16)
                .padding(.bottom, 76)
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

    private var tweets: [NativeFeedTweet] { topicLists.tweets(for: list.id) }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                HStack {
                    Text(list.name).font(.headline).foregroundStyle(.white)
                    Spacer()
                    Button { topicLists.loadTimelineFromX(for: list) } label: {
                        Image(systemName: "arrow.clockwise").font(.subheadline.bold())
                    }
                    .buttonStyle(.plain)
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
                            if !tweet.createdAt.isEmpty { Text(tweet.createdAt).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                        }
                        Button { if let url = URL(string: tweet.url) { onOpenURL(url) } } label: {
                            Text(tweet.text).font(.subheadline).foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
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
                                    Image(systemName: "arrow.down.circle.fill").font(.title3).foregroundStyle(.blue)
                                }.buttonStyle(.plain).accessibilityLabel("Download video").accessibilityIdentifier("downloadVideo.nativeFeed")
                            }
                        }
                    }.padding(12).background(Color(white: 0.07), in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.07)))
                }
            }.padding(16).padding(.top, topInset)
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
