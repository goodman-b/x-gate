import SwiftUI

// MARK: - Shared palette / helpers

let xListsBlue = Color(red: 0.11, green: 0.61, blue: 0.94)
let xListsAmber = Color(red: 1.0, green: 0.65, blue: 0.0)
let xListsCard = Color(white: 0.11)
let xListsCardInset = Color.white.opacity(0.05)
let xListsHairline = Color.white.opacity(0.08)
let xListsRadius: CGFloat = 16

func xListSectionLabel(_ text: String) -> some View {
    Text(text)
        .font(.caption.weight(.semibold))
        .tracking(0.5)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
}

// MARK: - Button styles (never .bordered / .borderedProminent for stacked actions)

struct XListPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .tint(.white) // makes every nested ProgressView white
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(
                LinearGradient(colors: [Color(red: 0.13, green: 0.66, blue: 0.97), xListsBlue],
                               startPoint: .top, endPoint: .bottom),
                in: RoundedRectangle(cornerRadius: 12)
            )
            .opacity(!isEnabled ? 0.40 : (configuration.isPressed ? 0.85 : 1))
            .scaleEffect(isEnabled && configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct XListDestructiveButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .tint(.white)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Color(red: 0.88, green: 0.25, blue: 0.25),
                        in: RoundedRectangle(cornerRadius: 12))
            .opacity(!isEnabled ? 0.40 : (configuration.isPressed ? 0.85 : 1))
            .scaleEffect(isEnabled && configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct XListSecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .tint(.white)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(xListsHairline, lineWidth: 0.5))
            .opacity(!isEnabled ? 0.40 : (configuration.isPressed ? 0.80 : 1))
            .scaleEffect(isEnabled && configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Inline buttons (Discover CTA, Add, Test, JSON export…) — no full-width expansion.
struct XListCompactPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white).tint(.white)
            .frame(minHeight: 38)
            .padding(.horizontal, 14)
            .background(xListsBlue, in: RoundedRectangle(cornerRadius: 11))
            .opacity(!isEnabled ? 0.40 : (configuration.isPressed ? 0.85 : 1))
            .scaleEffect(isEnabled && configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct XListCompactSecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white).tint(.white)
            .frame(minHeight: 38)
            .padding(.horizontal, 14)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(xListsHairline, lineWidth: 0.5))
            .opacity(!isEnabled ? 0.40 : (configuration.isPressed ? 0.80 : 1))
    }
}

struct XListChipButtonStyle: ButtonStyle {
    let tint: Color
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.caption.weight(.semibold))
            .foregroundStyle(tint == .gray ? Color.white.opacity(0.85) : .white)
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .background((tint == .gray ? Color.white : tint).opacity(0.10),
                        in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10)
                .stroke(tint == .gray ? xListsHairline : tint.opacity(0.28), lineWidth: 0.5))
            .opacity(!isEnabled ? 0.40 : (configuration.isPressed ? 0.75 : 1))
            .scaleEffect(isEnabled && configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

struct XListDarkFieldModifier: ViewModifier {
    var minHeight: CGFloat = 44
    func body(content: Content) -> some View {
        content
            .foregroundStyle(.white)
            .tint(xListsBlue)
            .padding(.horizontal, 12)
            .frame(minHeight: minHeight)
            .background(xListsCardInset, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(xListsHairline, lineWidth: 0.5))
    }
}

extension View {
    func xListDarkField(minHeight: CGFloat = 44) -> some View {
        modifier(XListDarkFieldModifier(minHeight: minHeight))
    }
}

// MARK: - Notice banner

struct XListsBanner: View {
    let topicLists: TopicListsManager
    var body: some View {
        if let error = topicLists.xListsError, !error.isEmpty {
            banner(text: error, tint: .red, icon: "exclamationmark.triangle.fill")
        } else if let notice = topicLists.xListsNotice, !notice.isEmpty {
            banner(text: notice, tint: xListsAmber, icon: "info.circle.fill")
        }
    }

    private func banner(text: String, tint: Color, icon: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon).font(.footnote).foregroundStyle(tint).padding(.top, 1)
            Text(text).font(.footnote).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button { topicLists.xListsError = nil; topicLists.xListsNotice = nil } label: {
                Image(systemName: "xmark").font(.caption.bold()).foregroundStyle(.secondary)
                    .frame(width: 24, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(10)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(tint.opacity(0.25), lineWidth: 0.5))
    }
}

// MARK: - 1. XListsHomeView

struct XListsHomeView: View {
    @ObservedObject var topicLists: TopicListsManager
    var settings: FilterSettings
    var onOpenURL: (URL) -> Void
    var onOpenNativeFeed: (TopicFollowList) -> Void
    var onAuditList: (TopicFollowList) -> Void
    var onDismissControlPlane: () -> Void

    @State private var filterText = ""
    @State private var selectedList: TopicFollowList?
    @State private var showNewList = false
    @State private var pendingDeleteList: TopicFollowList?
    @State private var isSelecting = false
    @State private var selectedForDelete: Set<String> = []
    @State private var confirmBulkDelete = false

    var body: some View {
        let noisyListIDs = computeNoisyListIDs()
        let pinned = filtered(topicLists.pinnedXLists)
        let unpinned = filtered(topicLists.unpinnedXLists)
        let drafts = filtered(topicLists.localDraftLists)
        let visibleListCount = pinned.count + unpinned.count + drafts.count
        return VStack(alignment: .leading, spacing: 14) {
            topBar
            XListsBanner(topicLists: topicLists)
            if topicLists.lists.count > 5 { filterBar }
            if isSelecting {
                HStack(spacing: 10) {
                    Button(selectedForDelete.count == visibleListCount ? "Deselect All" : "Select All") {
                        if selectedForDelete.count == visibleListCount {
                            selectedForDelete = []
                        } else {
                            selectedForDelete = Set((pinned + unpinned + drafts).map(\.id))
                        }
                    }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(xListsBlue)
                    .frame(minHeight: 44).contentShape(Rectangle())

                    Button("Delete Selected (\(selectedForDelete.count))") { confirmBulkDelete = true }
                        .buttonStyle(XListDestructiveButtonStyle())
                        .disabled(selectedForDelete.isEmpty)
                }
            }
            if topicLists.lists.isEmpty {
                emptyState
            } else if pinned.isEmpty && unpinned.isEmpty && drafts.isEmpty && !filterText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").font(.title2).foregroundStyle(.secondary)
                    Text("No lists matching \"\(filterText)\"").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                }
                .padding(20).frame(maxWidth: .infinity)
                .background(xListsCard, in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(xListsHairline, lineWidth: 0.5))
            } else {
                if !pinned.isEmpty {
                    xListSectionLabel(filterText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "PINNED ON X · \(topicLists.pinnedXLists.count)/5" : "PINNED ON X · \(pinned.count) matching")
                    listGroup(pinned, noisy: noisyListIDs, isDraft: false)
                }
                if !unpinned.isEmpty {
                    xListSectionLabel("ALL X LISTS")
                    listGroup(unpinned, noisy: noisyListIDs, isDraft: false)
                }
                if !drafts.isEmpty {
                    xListSectionLabel("LOCAL DRAFTS")
                    listGroup(drafts, noisy: noisyListIDs, isDraft: true)
                }
            }
        }
        .confirmationDialog("Delete \(selectedForDelete.count) X Lists?", isPresented: $confirmBulkDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                for id in selectedForDelete {
                    if let l = topicLists.lists.first(where: { $0.id == id }) {
                        if l.isSyncedToX { topicLists.deleteListOnX(id: id) } else { topicLists.deleteList(id: id) }
                    }
                }
                selectedForDelete = []; isSelecting = false
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(item: $selectedList) { list in
            XListDetailSheet(listID: list.id, topicLists: topicLists,
                             onOpenNativeFeed: onOpenNativeFeed,
                             onAuditList: onAuditList,
                             onOpenURL: onOpenURL,
                             onDismissControlPlane: onDismissControlPlane)
        }
        .sheet(isPresented: $showNewList) {
            NewXListSheet(topicLists: topicLists)
        }
    }

    private func computeNoisyListIDs() -> Set<String> {
        var ids = Set<String>()
        for list in topicLists.lists {
            if TimelineAuditor.auditList(list, tweets: topicLists.tweets(for: list.id), settings: settings)
                .contains(where: { $0.verdict == .noisy }) {
                ids.insert(list.id)
            }
        }
        return ids
    }

    private func filtered(_ lists: [TopicFollowList]) -> [TopicFollowList] {
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return lists }
        return lists.filter {
            $0.name.localizedCaseInsensitiveContains(q) || $0.ownerHandle.localizedCaseInsensitiveContains(q)
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text("\(topicLists.lists.count) Lists").font(.headline.bold()).foregroundStyle(.white)
                    if topicLists.isSyncingXLists { ProgressView().tint(xListsBlue).scaleEffect(0.7) }
                }
                Text("\(topicLists.pinnedXLists.count) of 5 pinned on X\(topicLists.lastXListsSyncAt != nil ? " · Synced" : "")").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if isSelecting {
                Button {
                    withAnimation(.easeOut(duration: 0.15)) {
                        isSelecting = false
                        selectedForDelete = []
                    }
                } label: {
                    Text("Cancel").font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 44, minHeight: 36).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                if topicLists.lists.count > 1 {
                    Button {
                        withAnimation(.easeOut(duration: 0.15)) { isSelecting = true }
                    } label: {
                        Text("Select").font(.subheadline.weight(.semibold))
                            .foregroundStyle(xListsBlue)
                            .frame(minWidth: 44, minHeight: 36).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Button { topicLists.syncFromX() } label: {
                    Image(systemName: "arrow.clockwise").font(.subheadline.bold()).foregroundStyle(.white)
                        .frame(width: 34, height: 34).background(Color.white.opacity(0.08), in: Circle())
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(topicLists.isSyncingXLists)
                .accessibilityIdentifier("syncXListsButton")
                .accessibilityLabel("Sync from X")
                Button { showNewList = true } label: {
                    Label("New", systemImage: "plus")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 12).frame(height: 36)
                        .background(xListsBlue, in: RoundedRectangle(cornerRadius: 11))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("newXListButton")
                .accessibilityLabel("New X List")
            }
        }
    }

    private var filterBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.subheadline).foregroundStyle(.secondary)
            TextField("Filter lists…", text: $filterText)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .foregroundStyle(.white)
            if !filterText.isEmpty {
                Button { filterText = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .xListDarkField(minHeight: 38)
        .accessibilityIdentifier("filterListsField")
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "list.bullet.rectangle.portrait").font(.largeTitle).foregroundStyle(.secondary)
            Text("No X Lists yet").font(.headline.bold()).foregroundStyle(.white)
            Text("Sync your existing lists from X or create a new one.").font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Sync from X") { topicLists.syncFromX() }.buttonStyle(XListPrimaryButtonStyle())
            Button("New X List") { showNewList = true }.buttonStyle(XListSecondaryButtonStyle())
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(xListsCard, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(xListsHairline, lineWidth: 0.5))
    }

    private func listGroup(_ lists: [TopicFollowList], noisy: Set<String>, isDraft: Bool) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(lists.enumerated()), id: \.element.id) { index, list in
                listRow(list, noisy: noisy.contains(list.id), isDraft: isDraft)
                if index < lists.count - 1 {
                    Rectangle().fill(xListsHairline).frame(height: 0.5).padding(.leading, 60)
                }
            }
        }
        .background(xListsCard, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(xListsHairline, lineWidth: 0.5))
    }

    private func listRow(_ list: TopicFollowList, noisy: Bool, isDraft: Bool) -> some View {
        HStack(spacing: 10) {
            if isSelecting {
                Image(systemName: selectedForDelete.contains(list.id) ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(selectedForDelete.contains(list.id) ? xListsBlue : .secondary)
                    .frame(width: 36, height: 36)
            } else {
                Image(systemName: isDraft ? "doc.text" : "list.bullet")
                    .font(.subheadline)
                    .foregroundStyle(isDraft ? .tertiary : .secondary)
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(list.name).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                HStack(spacing: 4) {
                    Text(rowSubtitle(list)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if noisy { Text("· Prune").font(.caption.weight(.semibold)).foregroundStyle(.red.opacity(0.85)) }
                }
            }
            Spacer(minLength: 4)
            if !isSelecting {
            let effectivePinned = list.isSyncedToX && list.isPinned
            if isDraft {
                Button("Save to X") { topicLists.pushLocalListToX(list) }
                    .font(.caption.weight(.semibold)).foregroundStyle(xListsBlue)
                    .padding(.horizontal, 8).frame(height: 28)
                    .background(xListsBlue.opacity(0.10), in: Capsule())
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
            } else {
                Button { topicLists.setPinnedOnX(!list.isPinned, for: list.id) } label: {
                    Group {
                        if topicLists.pinningListIDs.contains(list.id) {
                            ProgressView().tint(.white).scaleEffect(0.7)
                        } else {
                            Image(systemName: effectivePinned ? "pin.fill" : "pin")
                                .font(.subheadline)
                                .foregroundStyle(effectivePinned ? xListsAmber : Color.white.opacity(0.28))
                        }
                    }
                    .frame(width: 34, height: 34).frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("pinListButton")
                .accessibilityLabel(list.isPinned ? "Unpin \(list.name)" : "Pin \(list.name)")
            }
            Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 12).frame(height: 58).contentShape(Rectangle())
        .onTapGesture {
            if isSelecting {
                if selectedForDelete.contains(list.id) { selectedForDelete.remove(list.id) } else { selectedForDelete.insert(list.id) }
            } else { selectedList = list }
        }
        .contextMenu {
            if let url = topicLists.liveFeedURL(for: list) ?? list.xListURL {
                Button("Open on X") { onOpenURL(url); onDismissControlPlane() }
            }
            if isDraft {
                Button("Save to X") { topicLists.pushLocalListToX(list) }
            }
            Button(list.isPinned ? "Unpin from X" : "Pin on X") {
                topicLists.setPinnedOnX(!list.isPinned, for: list.id)
            }
            Button("Audit for Slop") { onAuditList(list) }
            Button("Delete \(list.name)", role: .destructive) { pendingDeleteList = list }
        }
        .confirmationDialog("Delete this X List?", isPresented: Binding(
            get: { pendingDeleteList?.id == list.id },
            set: { if !$0 { pendingDeleteList = nil } }), titleVisibility: .visible) {
            Button("Delete from X", role: .destructive) {
                if let pending = pendingDeleteList {
                    if pending.isSyncedToX { topicLists.deleteListOnX(id: pending.id) } else { topicLists.deleteList(id: pending.id) }
                }
                pendingDeleteList = nil
            }
            Button("Cancel", role: .cancel) { pendingDeleteList = nil }
        }
    }

    private func rowSubtitle(_ list: TopicFollowList) -> String {
        var s = "\(list.displayMemberCount) member\(list.displayMemberCount == 1 ? "" : "s")"
        if list.isPrivate { s += " · Private" }
        else if !list.ownerHandle.isEmpty { s += " · @\(list.ownerHandle)" }
        return s
    }
}

// MARK: - 2. XListDetailSheet

struct XListDetailSheet: View {
    let listID: String
    @ObservedObject var topicLists: TopicListsManager
    var onOpenNativeFeed: (TopicFollowList) -> Void
    var onAuditList: (TopicFollowList) -> Void
    var onOpenURL: (URL) -> Void
    var onDismissControlPlane: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var newHandle = ""
    @State private var showDeleteConfirm = false
    @FocusState private var addFieldFocused: Bool
    @State private var addNote: String? = nil
    @State private var isAddingHandle = false

    private var list: TopicFollowList? { topicLists.lists.first(where: { $0.id == listID }) }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let list {
                    detailContent(list)
                } else {
                    Text("List no longer available.").font(.caption).foregroundStyle(.secondary).padding()
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.black)
            .navigationTitle(list?.name ?? "List")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    if let list { detailMenu(list) }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func detailMenu(_ list: TopicFollowList) -> some View {
        Menu {
            Button("Clean Reader View") {
                dismiss()
                Task { @MainActor in try? await Task.sleep(for: .milliseconds(350)); onOpenNativeFeed(list) }
            }
            Button("Audit for Slop") {
                dismiss()
                Task { @MainActor in try? await Task.sleep(for: .milliseconds(250)); onAuditList(list) }
            }
            if !list.isSyncedToX {
                Button("Push to X") { topicLists.pushLocalListToX(list) }
            }
            Divider()
            Button("Delete \(list.name)", role: .destructive) { showDeleteConfirm = true }
        } label: {
            Image(systemName: "ellipsis.circle").font(.subheadline.bold())
        }
        .confirmationDialog("Delete from X?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("Delete from X", role: .destructive) {
                topicLists.deleteListOnX(id: list.id)
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func detailContent(_ list: TopicFollowList) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            XListsBanner(topicLists: topicLists)
            overviewCard(list)
            actionButtons(list)
            xListSectionLabel("MEMBERS · \(list.displayMemberCount)")
            membersSection(list)
        }
        .padding(16)
        .padding(.bottom, 24)
        .safeAreaPadding(.bottom, 12)
    }

    private func overviewCard(_ list: TopicFollowList) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Text("\(list.displayMemberCount) members").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                Text(list.isPrivate ? "Private" : "Public").font(.caption2.weight(.semibold))
                    .foregroundStyle(list.isPrivate ? Color.secondary : .green)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(list.isPrivate ? Color.white.opacity(0.08) : Color.green.opacity(0.15), in: Capsule())
                if !list.ownerHandle.isEmpty {
                    Text("@\(list.ownerHandle)").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            Divider().background(xListsHairline)
            HStack(spacing: 10) {
                Label("Pin to X Home Tabs", systemImage: list.isPinned ? "pin.fill" : "pin")
                    .font(.subheadline).foregroundStyle(.white)
                if topicLists.pinningListIDs.contains(list.id) { ProgressView().tint(.white).scaleEffect(0.7) }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { list.isPinned },
                    set: { topicLists.setPinnedOnX($0, for: list.id) }))
                    .labelsHidden().tint(.green)
            }
            if !list.isPinned && topicLists.pinnedXLists.count >= 5 {
                Text("5/5 pinned on X — unpin another list first.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(xListsCard, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(xListsHairline, lineWidth: 0.5))
    }

    private func actionButtons(_ list: TopicFollowList) -> some View {
        HStack(spacing: 10) {
            Button {
                if let url = topicLists.liveFeedURL(for: list) ?? list.xListURL {
                    onOpenURL(url)
                }
                dismiss()
                onDismissControlPlane()
            } label: {
                Label("Open on X", systemImage: "arrow.up.right.square")
            }
            .buttonStyle(XListPrimaryButtonStyle())
            .disabled(topicLists.liveFeedURL(for: list) == nil && list.xListURL == nil)
            Button {
                dismiss()
                Task { @MainActor in try? await Task.sleep(for: .milliseconds(250)); onAuditList(list) }
            } label: {
                Label("Audit for Slop", systemImage: "scissors")
            }
            .buttonStyle(XListSecondaryButtonStyle())
        }
    }

    private func membersSection(_ list: TopicFollowList) -> some View {
        VStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("+ @handle", text: $newHandle)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .xListDarkField()
                    .focused($addFieldFocused)
                    .submitLabel(.done)
                    .onSubmit { submitAdd(for: list) }
                Button { submitAdd(for: list) } label: {
                    if topicLists.mutatingMemberListIDs.contains(list.id) {
                        ProgressView().tint(.white).scaleEffect(0.7).frame(width: 52, height: 40)
                    } else {
                        Text("Add").frame(width: 52, height: 40)
                    }
                }
                .buttonStyle(XListCompactPrimaryButtonStyle())
                .disabled(newHandle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let addNote {
                Text(addNote).font(.caption).foregroundStyle(xListsAmber)
            }
            }
            .onChange(of: topicLists.mutatingMemberListIDs.contains(list.id)) { _, mutating in
                if isAddingHandle && !mutating { isAddingHandle = false }
            }
            if topicLists.loadingMembersListIDs.contains(list.id) {
                HStack(spacing: 8) { ProgressView().scaleEffect(0.8); Text("Loading members from X…").font(.caption).foregroundStyle(.secondary) }
            } else if list.isSyncedToX && list.handles.isEmpty {
                Button("Load Members from X") { topicLists.loadMembersFromX(for: list) }
                    .buttonStyle(XListSecondaryButtonStyle())
            }
            if !list.handles.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(list.handles.enumerated()), id: \.element) { index, handle in
                        memberRow(handle, list: list)
                        if index < list.handles.count - 1 {
                            Rectangle().fill(xListsHairline).frame(height: 0.5).padding(.leading, 12)
                        }
                    }
                }
                .background(xListsCard, in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(xListsHairline, lineWidth: 0.5))
            }
        }
        .task(id: list.id) {
            if list.isSyncedToX && list.handles.isEmpty {
                topicLists.loadMembersFromX(for: list)
            }
        }
    }

    private func submitAdd(for list: TopicFollowList) {
        let handle = newHandle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !handle.isEmpty else { return }
        if topicLists.addHandleOnX(handle, to: list.id) {
            newHandle = ""; addNote = nil; isAddingHandle = true
            if !topicLists.mutatingMemberListIDs.contains(list.id) { isAddingHandle = false }
        } else {
            addNote = "Already in this list or invalid @handle"
        }
    }

    private func memberRow(_ handle: String, list: TopicFollowList) -> some View {
        HStack(spacing: 8) {
            Button {
                if let url = topicLists.profileURL(for: handle) { onOpenURL(url) }
            } label: {
                Text("@\(handle)").font(.subheadline).foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            Button {
                topicLists.removeHandleOnX(handle, from: list.id)
            } label: {
                Image(systemName: "minus.circle").font(.subheadline).foregroundStyle(.secondary)
                    .frame(width: 32, height: 32).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove @\(handle)")
        }
        .padding(.horizontal, 12).frame(height: 44)
    }
}

// MARK: - 3. NewXListSheet

struct NewXListSheet: View {
    @ObservedObject var topicLists: TopicListsManager
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var handlesText = ""
    @State private var isPrivate = true
    @State private var pinToX = true
    @State private var didStartCreate = false
    private var parsedHandles: [String] {
        TopicFollowList.normalize(handlesText.components(separatedBy: CharacterSet(charactersIn: ", \n\t")))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    XListsBanner(topicLists: topicLists)
                    VStack(spacing: 0) {
                        fieldRow {
                            TextField("List name (e.g. Local AI)", text: $name)
                                .textInputAutocapitalization(.words).autocorrectionDisabled()
                                .foregroundStyle(.white)
                        }
                        Rectangle().fill(xListsHairline).frame(height: 0.5).padding(.leading, 12)
                        fieldRow {
                            TextField("Initial @handles, comma-separated (optional)", text: $handlesText)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                                .foregroundStyle(.white)
                        }
                        if !handlesText.isEmpty {
                            Text(parsedHandles.isEmpty ? "No valid @handles yet" : "\(parsedHandles.count) valid @handle\(parsedHandles.count == 1 ? "" : "s")")
                                .font(.caption).foregroundStyle(parsedHandles.isEmpty ? xListsAmber : .secondary)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 6)
                        }
                        Rectangle().fill(xListsHairline).frame(height: 0.5).padding(.leading, 12)
                        fieldRow {
                            Toggle("Private list", isOn: $isPrivate).tint(.green)
                        }
                        Rectangle().fill(xListsHairline).frame(height: 0.5).padding(.leading, 12)
                        fieldRow {
                            Toggle("Pin to X Home tabs", isOn: $pinToX).tint(.green)
                        }
                    }
                    .background(xListsCard, in: RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(xListsHairline, lineWidth: 0.5))
                    if pinToX && topicLists.pinnedXLists.count >= 5 {
                        Text("You already have 5 pinned lists on X — unpin one first to pin.")
                            .font(.caption).foregroundStyle(xListsAmber)
                    }
                    Button {
                        didStartCreate = true
                        topicLists.createListOnX(name: name, topic: name, handles: parsedHandles,
                                                 isPrivate: isPrivate, pin: pinToX)
                    } label: {
                        if topicLists.isCreatingXList {
                            HStack(spacing: 8) {
                                ProgressView().tint(.white).scaleEffect(0.8)
                                Text(topicLists.creatingXListProgress.isEmpty ? "Creating on X…" : topicLists.creatingXListProgress)
                                    .lineLimit(1).minimumScaleFactor(0.85)
                            }
                        } else {
                            Text("Create on X")
                        }
                    }
                    .buttonStyle(XListPrimaryButtonStyle())
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || topicLists.isCreatingXList)
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.black)
            .navigationTitle("New X List")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onChange(of: topicLists.isCreatingXList) { _, new in
                if !new {
                    if didStartCreate && topicLists.xListsError == nil { dismiss() }
                    didStartCreate = false
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func fieldRow<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content().padding(.horizontal, 12).frame(height: 48, alignment: .leading)
    }
}

// MARK: - 4. XListsDiscoverView

struct XListsDiscoverView: View {
    @ObservedObject var topicLists: TopicListsManager
    var settings: FilterSettings
    var onOpenURL: (URL) -> Void
    var onDismissControlPlane: () -> Void

    @State private var selectedHandles: Set<String> = []
    @State private var nameTouchedByUser = false
    @State private var targetListName = ""
    @State private var isPrivate = true
    @State private var pinToX = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    TextField("Topic (e.g. local LLMs, RDNA R9700)", text: $topicLists.discoverTopic)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .xListDarkField()
                        .submitLabel(.search)
                        .onSubmit { runDiscover() }
                    Button { runDiscover() } label: {
                        HStack(spacing: 6) {
                            if topicLists.isSearchingTopic { ProgressView().tint(.white).scaleEffect(0.8) }
                            Text(topicLists.isSearchingTopic ? "Discovering…" : "Discover")
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(XListCompactPrimaryButtonStyle())
                    .disabled(topicLists.isSearchingTopic || topicLists.discoverTopic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("runDiscoverButton")
                }
                if !topicLists.discoverTopic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let url = topicLists.searchURLForTopic(topicLists.discoverTopic) {
                    Button { onOpenURL(url); onDismissControlPlane() } label: {
                        Label("Search directly on X", systemImage: "arrow.up.right")
                            .font(.caption.weight(.semibold)).foregroundStyle(xListsBlue)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            if let err = topicLists.searchError, !err.isEmpty {
                Text(err).font(.caption).foregroundStyle(.red)
            }
            XListsBanner(topicLists: topicLists)
            if topicLists.isSearchingTopic {
                HStack(spacing: 8) { ProgressView().scaleEffect(0.8); Text("Searching live X for \u{201C}\(topicLists.discoverTopic)\u{201D}…").font(.caption).foregroundStyle(.secondary) }
            }
            if !topicLists.discoveredAccounts.isEmpty {
                if !selectedHandles.isEmpty { actionCard }
                discoveredCard
            } else if !topicLists.isSearchingTopic && !topicLists.lastDiscoveryTopic.isEmpty {
                Text("No accounts matched. Tip: add a keyword, e.g. \u{201C}\(topicLists.discoverTopic) benchmarks\u{201D}.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .onAppear {
            if !topicLists.discoveredAccounts.isEmpty && selectedHandles.isEmpty {
                selectedHandles = Set(topicLists.discoveredAccounts.map(\.handle))
                if targetListName.isEmpty { targetListName = topicLists.lastDiscoveryTopic }
            }
        }
        .onChange(of: topicLists.discoveredAccounts.map(\.handle)) { old, new in
            if Set(old) != Set(new) { selectedHandles = Set(new) }
        }
        .onChange(of: topicLists.lastDiscoveryTopic) { _, new in
            nameTouchedByUser = false; targetListName = new
        }
    }

    private func runDiscover() {
        guard !topicLists.isSearchingTopic, !topicLists.discoverTopic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        topicLists.discoverTopicLive(query: topicLists.discoverTopic, settings: settings, fallback: settings.feedBuffer)
    }

    private var discoveredCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                xListSectionLabel("DISCOVERED · \(selectedHandles.count) OF \(topicLists.discoveredAccounts.count) SELECTED")
                Button(selectedHandles.count == topicLists.discoveredAccounts.count ? "None" : "All") {
                    if selectedHandles.count == topicLists.discoveredAccounts.count {
                        selectedHandles = []
                    } else {
                        selectedHandles = Set(topicLists.discoveredAccounts.map(\.handle))
                    }
                }
                .font(.caption.weight(.semibold)).foregroundStyle(xListsBlue)
            }
            .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 8)
            ForEach(Array(topicLists.discoveredAccounts.enumerated()), id: \.element.id) { index, account in
                discoveredRow(account)
                if index < topicLists.discoveredAccounts.count - 1 {
                    Rectangle().fill(xListsHairline).frame(height: 0.5).padding(.leading, 44)
                }
            }
            Rectangle().fill(xListsHairline).frame(height: 0.5)
        }
        .background(xListsCard, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(xListsHairline, lineWidth: 0.5))
    }

    private func discoveredRow(_ account: DiscoveredAccount) -> some View {
        HStack(spacing: 10) {
            Button {
                if selectedHandles.contains(account.handle) { selectedHandles.remove(account.handle) }
                else { selectedHandles.insert(account.handle) }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: selectedHandles.contains(account.handle) ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selectedHandles.contains(account.handle) ? xListsBlue : .secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text("@\(account.handle)").font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                            if account.verified { Image(systemName: "checkmark.seal.fill").font(.caption).foregroundStyle(xListsBlue) }
                            if account.followers >= 100 {
                                Text(TopicListsManager.formatFollowerCount(account.followers)).font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Color.white.opacity(0.08), in: Capsule())
                            }
                        }
                        Text(account.bio.isEmpty ? account.whyFollow : account.bio)
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if topicLists.profileURL(for: account.handle) != nil {
                Button {
                    if let url = topicLists.profileURL(for: account.handle) { onOpenURL(url); onDismissControlPlane() }
                } label: {
                    Image(systemName: "arrow.up.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open @\(account.handle) profile")
            }
        }
        .padding(.horizontal, 12).frame(minHeight: 52)
    }

    private var actionCard: some View {
        let cleanName = targetListName.trimmingCharacters(in: .whitespacesAndNewlines)
        let existing = cleanName.isEmpty ? nil : topicLists.existingList(named: cleanName)
        return VStack(alignment: .leading, spacing: 10) {
            TextField("List name", text: Binding(get: { targetListName }, set: { targetListName = $0; nameTouchedByUser = true }))
                .textInputAutocapitalization(.words).autocorrectionDisabled()
                .xListDarkField()
            if let existing {
                Text("Matches your existing X List").font(.caption).foregroundStyle(.secondary)
                Button {
                    topicLists.addHandlesBulkOnX(Array(selectedHandles), to: existing.id)
                } label: {
                    if topicLists.mutatingMemberListIDs.contains(existing.id) {
                        HStack(spacing: 8) { ProgressView().tint(.white).scaleEffect(0.8); Text("Adding to X…") }
                    } else {
                        Text("Add \(selectedHandles.count) to \"\(existing.name)\"")
                    }
                }
                .buttonStyle(XListPrimaryButtonStyle())
                .disabled(topicLists.mutatingMemberListIDs.contains(existing.id))
                .accessibilityIdentifier("createXListFromDiscover")
            } else {
                VStack(spacing: 0) {
                    Toggle("Private list", isOn: $isPrivate).tint(.green)
                        .padding(.horizontal, 12).frame(height: 44)
                    Rectangle().fill(xListsHairline).frame(height: 0.5).padding(.leading, 12)
                    Toggle("Pin to X Home tabs", isOn: $pinToX).tint(.green)
                        .padding(.horizontal, 12).frame(height: 44)
                }
                .background(xListsCardInset, in: RoundedRectangle(cornerRadius: 11))
                .overlay(RoundedRectangle(cornerRadius: 11).stroke(xListsHairline, lineWidth: 0.5))
                if pinToX && topicLists.pinnedXLists.count >= 5 {
                    Text("5/5 pinned on X — unpin one first to pin.").font(.caption).foregroundStyle(xListsAmber)
                }
                Button {
                    topicLists.createListOnX(name: cleanName, topic: cleanName,
                                             handles: Array(selectedHandles),
                                             isPrivate: isPrivate, pin: pinToX)
                } label: {
                    if topicLists.isCreatingXList {
                        HStack(spacing: 8) { ProgressView().tint(.white).scaleEffect(0.8); Text("Creating on X…") }
                    } else {
                        Text("Create \"\(cleanName)\" (\(selectedHandles.count))")
                    }
                }
                .buttonStyle(XListPrimaryButtonStyle())
                .disabled(cleanName.isEmpty || topicLists.isCreatingXList)
                .accessibilityIdentifier("createXListFromDiscover")
            }
        }
        .padding(14)
        .background(xListsCard, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(xListsHairline, lineWidth: 0.5))
    }
}

// MARK: - 5. XListsPruneView

struct XListsPruneView: View {
    @ObservedObject var topicLists: TopicListsManager
    @ObservedObject var settings: FilterSettings
    @ObservedObject var telemetry: TelemetryStore
    @Binding var pruneScopeListID: String?
    var onOpenURL: (URL) -> Void
    var onDismissControlPlane: () -> Void

    @State private var showClean = false
    @State private var refreshToken = 0
    @State private var pendingMultiPrune: AuditedAccount?

    var body: some View {
        let audit = pruneAudit
        let noisy = audit.filter { $0.verdict == .noisy }
        let watch = audit.filter { $0.verdict == .watch }
        let clean = audit.filter { $0.verdict == .clean }
        return CardSection(title: "Timeline Hygiene", icon: "scissors",
                           info: "Reviews accounts from your Following feed and Follow Lists using on-device telemetry & heuristics. Mute locally, prune from a list, or jump straight to their profile to unfollow on X.") {
            scopeChips
            if let scoped = topicLists.lists.first(where: { $0.id == pruneScopeListID }),
               topicLists.isLoadingNativeFeed || topicLists.loadingMembersListIDs.contains(scoped.id) {
                HStack(spacing: 8) { ProgressView().scaleEffect(0.8); Text("Loading \(scoped.name) from X…").font(.caption).foregroundStyle(.secondary) }
            }
            HStack(spacing: 10) {
                pruneStat("Noisy", noisy.count, .red)
                pruneStat("Watch", watch.count, xListsAmber)
                pruneStat("Clean", clean.count, .green)
                Button { refreshToken += 1 } label: {
                    Image(systemName: "arrow.clockwise").font(.subheadline.bold()).foregroundStyle(.white)
                        .frame(width: 36, height: 36).background(Color.white.opacity(0.08), in: Circle()).contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Refresh Audit")
            }
            if audit.isEmpty {
                Text("Scroll your Following or For You feed to analyze accounts locally.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                if !noisy.isEmpty {
                    Text("NOISY · \(noisy.count)").font(.caption.weight(.semibold)).tracking(0.5).foregroundStyle(.red).frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(noisy) { account in pruneAccountRow(account) }
                }
                if !watch.isEmpty {
                    Text("WATCH · \(watch.count)").font(.caption.weight(.semibold)).tracking(0.5).foregroundStyle(xListsAmber).frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(watch) { account in pruneAccountRow(account) }
                }
                Toggle("Show Clean high-signal accounts", isOn: $showClean).tint(.green)
                if showClean { ForEach(clean) { account in pruneAccountRow(account) } }
            }
        }
        .confirmationDialog(pendingMultiPrune.map { "Remove @\($0.handle) from \($0.inListIDs.count) X Lists?" } ?? "", isPresented: Binding(get: { pendingMultiPrune != nil }, set: { if !$0 { pendingMultiPrune = nil } }), titleVisibility: .visible) {
            Button("Remove from All Lists", role: .destructive) {
                if let account = pendingMultiPrune { for id in account.inListIDs { topicLists.removeHandleOnX(account.handle, from: id) } }
                pendingMultiPrune = nil
            }
            Button("Cancel", role: .cancel) { pendingMultiPrune = nil }
        }
    }

    private var pruneAudit: [AuditedAccount] {
        let _ = refreshToken
        if let list = topicLists.lists.first(where: { $0.id == pruneScopeListID }) {
            return TimelineAuditor.auditList(list, tweets: topicLists.tweets(for: list.id), settings: settings)
        }
        let recent: [TelemetryEvent] = settings.recentEvents.map { event in
            TelemetryEvent(ts: "", device: "", app_version: "", surface: event.surface,
                           tweet_id: event.tweetId, handle: event.handle, is_blue: 0, is_reply: 0,
                           is_repost: 0, has_media: 0, snippet: event.snippet, decision: event.category,
                           engine: "ui", score: event.score ?? 0, reason: event.reason, latency_ms: 0)
        }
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

    private var scopeChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button("Home & Following") { pruneScopeListID = nil }
                    .buttonStyle(XListChipButtonStyle(tint: pruneScopeListID == nil ? xListsBlue : .gray))
                ForEach(topicLists.pinnedXLists) { list in scopeChip(for: list) }
                ForEach(topicLists.unpinnedXLists) { list in scopeChip(for: list) }
                ForEach(topicLists.localDraftLists) { list in scopeChip(for: list) }
            }
            .padding(.vertical, 2).padding(.trailing, 2)
        }
    }

    private func scopeChip(for list: TopicFollowList) -> some View {
        Button("\(list.name) · \(list.displayMemberCount)") {
            pruneScopeListID = list.id
            if topicLists.cachedFeedsByListID[list.id]?.isEmpty != false { topicLists.loadTimelineFromX(for: list) }
            if list.handles.isEmpty { topicLists.loadMembersFromX(for: list) }
        }
        .buttonStyle(XListChipButtonStyle(tint: pruneScopeListID == list.id ? xListsBlue : .gray))
        .lineLimit(1).frame(maxWidth: 180)
    }

    private func pruneStat(_ label: String, _ count: Int, _ tint: Color) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 5) {
                Circle().fill(count > 0 ? tint : Color.secondary.opacity(0.4)).frame(width: 6, height: 6)
                Text(label).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
            Text("\(count)").font(.title3.weight(.semibold)).foregroundStyle(count > 0 ? tint : .white).monospacedDigit()
        }
        .frame(maxWidth: .infinity).padding(.vertical, 10)
        .background(xListsCardInset, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(xListsHairline, lineWidth: 0.5))
    }

    private func pruneAccountRow(_ account: AuditedAccount) -> some View {
        let badge: String = account.verdict == .clean
            ? "Clean · \(account.postsSeen) post\(account.postsSeen == 1 ? "" : "s")"
            : "\(account.slopCount)/\(account.postsSeen) slop"
        let tint: Color = account.verdict == .noisy ? .red : account.verdict == .watch ? xListsAmber : .green
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("@\(account.handle)").font(.subheadline.bold()).foregroundStyle(.white)
                Text(badge).font(.caption2.bold()).foregroundStyle(tint)
                    .padding(.horizontal, 7).padding(.vertical, 3).background(tint.opacity(0.15), in: Capsule())
                if account.isMuted { accountStatusTag("Muted") }
                if account.isVIP { accountStatusTag("VIP", dot: .green) }
                Spacer()
            }
            if !account.topReasons.isEmpty { Text(account.topReasons.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary) }
            if !account.inListNames.isEmpty { Text("In: \(account.inListNames.joined(separator: ", "))").font(.caption).foregroundStyle(xListsBlue.opacity(0.85)) }
            if !account.sampleSnippet.isEmpty { Text(account.sampleSnippet).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button("Mute") { settings.muteAuthor(account.handle) }.buttonStyle(XListChipButtonStyle(tint: .gray))
                    Button("Unfollow") {
                        if let url = URL(string: "https://x.com/\(account.handle)") { onOpenURL(url) }
                        onDismissControlPlane()
                    }
                    .buttonStyle(XListChipButtonStyle(tint: .gray))
                    if !account.inListIDs.isEmpty {
                        Button("Prune") {
                            if let scoped = pruneScopeListID {
                                topicLists.removeHandleOnX(account.handle, from: scoped)
                            } else if account.inListIDs.count > 1 {
                                pendingMultiPrune = account
                            } else {
                                for id in account.inListIDs { topicLists.removeHandleOnX(account.handle, from: id) }
                            }
                        }
                        .buttonStyle(XListChipButtonStyle(tint: .red))
                    }
                    Button("VIP") { settings.addVIP(account.handle) }.buttonStyle(XListChipButtonStyle(tint: .gray))
                    if account.verdict == .clean {
                        Menu {
                            ForEach(topicLists.lists) { list in
                                Button(list.name) { topicLists.addHandleOnX(account.handle, to: list.id) }
                            }
                            Divider()
                            Button("+ New X List") {
                                topicLists.createListOnX(name: "High Signal", topic: "", handles: [account.handle], isPrivate: true, pin: true)
                            }
                        } label: {
                            Text("+ List")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.white.opacity(0.85))
                                .padding(.horizontal, 12)
                                .frame(minHeight: 32)
                                .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(xListsHairline, lineWidth: 0.5))
                        }
                        .accessibilityLabel("Add @\(account.handle) to X List")
                    }
                }
            }
        }
        .padding(12)
        .background(xListsCard, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(xListsHairline, lineWidth: 0.5))
    }

    private func accountStatusTag(_ text: String, dot: Color? = nil) -> some View {
        HStack(spacing: 4) {
            if let dot { Circle().fill(dot).frame(width: 5, height: 5) }
            Text(text).font(.caption2.weight(.semibold))
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(Color.white.opacity(0.07), in: Capsule())
    }
}