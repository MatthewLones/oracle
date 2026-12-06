import SwiftUI
import UIKit

struct DiscoveryOptionsDrawer: View {
    let model: DiscoveryModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section("Connections") {
                    Picker("Degree", selection: $model.options.degree) {
                        ForEach(DiscoveryDegree.allCases) { Text($0.rawValue).tag($0) }
                    }.accessibilityIdentifier("discovery.filter.degree")
                }
                Section("Preferences") {
                    Picker("Age range", selection: $model.options.preferences.ageRange) {
                        ForEach(DiscoveryAgeRange.allCases) { Text($0.rawValue).tag($0) }
                    }.accessibilityIdentifier("discovery.filter.age")
                    Picker("Gender", selection: $model.options.preferences.gender) {
                        ForEach(DiscoveryGender.allCases) { Text($0.rawValue).tag($0) }
                    }.accessibilityIdentifier("discovery.filter.gender")
                    Picker("Location", selection: $model.options.location) {
                        ForEach(DiscoveryScope.locations) { Text($0.rawValue).tag($0) }
                    }.accessibilityIdentifier("discovery.filter.scope")
                }
            }.navigationTitle("Filters").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }.accessibilityIdentifier("discovery.options.done")
                    }
                }
        }
    }
}

struct DiscoveryBrowserDrawer: View {
    let model: DiscoveryModel
    let mode: DiscoveryDrawer
    var onMessage: (Person) -> Void
    var noticeIDs: [String] = []
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var path: [Destination] = []
    @State private var shownCount = 0
    @State private var searching = false
    @State private var feedback = 0

    private enum Destination: Hashable {
        case entry(String, Bool), candidate(DiscoveryCandidate)
    }
    private var title: String {
        switch mode {
        case .ready: "New connections"
        case .incoming: "Found You"
        case .outgoing: "Waiting On"
        case .match: "Your discovery"
        case .notice: "New connections"
        default: "Discover"
        }
    }
    private var outgoing: Bool { if case .outgoing = mode { true } else { false } }
    private var isSearch: Bool { if case .search = mode { true } else { false } }
    private var isReadyQueue: Bool { if case .ready = mode { true } else { false } }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if case .match(let id) = mode {
                    DiscoveryCardFlow(model: model, entryID: id, onMessage: onMessage)
                } else {
                    browser
                }
            }
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close discovery")
                        .accessibilityIdentifier("discovery.drawer.close")
                }
            }
            .navigationDestination(for: Destination.self) { destination in
                Group {
                    switch destination {
                    case .entry(let id, let wrap):
                        DiscoveryCardFlow(model: model, entryID: id, onMessage: onMessage, beginWrapping: wrap)
                    case .candidate(let candidate):
                        candidateDetail(candidate)
                    }
                }
                .navigationTitle({
                    switch destination {
                    case .candidate(let candidate): return DiscoveryAvatarCatalog.name(seed: candidate.seed)
                    case .entry(let id, _): return DiscoveryAvatarCatalog.name(seed: model.entry(id)?.seed ?? 0)
                    }
                }()).navigationBarTitleDisplayMode(.inline)
                .toolbarRole(.editor)
                .toolbarBackground(.hidden, for: .navigationBar)
                .background(JournalStyle.background)
            }
        }
        .modifier(ConnectionPokeOverlay())
        .sensoryFeedback(.success, trigger: feedback) { _, _ in store.state.hapticsEnabled }
        .task {
            guard isSearch else { return }
            searching = true
            shownCount = 0
            do {
                try await Task.sleep(for: .milliseconds(1500))
                while shownCount < model.availableCandidates.count {
                    try Task.checkCancellation()
                    shownCount += 1
                    try await Task.sleep(for: .milliseconds(240))
                }
                searching = false
            } catch { searching = false }
        }
    }

    private var browser: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 22) {
                if isSearch {
                    ForEach(Array(model.availableCandidates.prefix(shownCount).enumerated()), id: \.element.id) { index, candidate in
                        DiscoverySwipeCard(seed: candidate.seed, story: candidate.story,
                                           identifier: "discovery.candidate.\(candidate.id)",
                                           leftTitle: "Pass", rightTitle: "Reach out",
                                           onTap: { path.append(.candidate(candidate)) },
                                           onLeft: { pass(candidate) }, onRight: { reachOut(candidate) })
                            .modifier(DiscoveryScrollArrival(index: index)).id(candidate.id)
                    }
                    if !searching && model.availableCandidates.isEmpty {
                        empty("No more discoveries", detail: "Try changing your Filters.")
                    }
                } else {
                    let entries = noticeIDs.isEmpty ? (isReadyQueue ? model.readyEntries : outgoing ? model.pending(outgoing: true) : model.foundEntries) : noticeIDs.compactMap { model.entry($0) }.filter { !$0.revealed && $0.disposition == .pending }
                    let ordered = noticeIDs.isEmpty ? entries : entries.filter { $0.initiatedByMe } + entries.filter { !$0.initiatedByMe }
                    ForEach(Array(ordered.enumerated()), id: \.element.id) { index, entry in
                        if !noticeIDs.isEmpty && (index == 0 || ordered[index - 1].initiatedByMe != entry.initiatedByMe) {
                            Text(entry.initiatedByMe ? "These people have approved your request" : "These people found you")
                                .font(JournalStyle.heading(28)).tracking(-0.6).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        DiscoverySwipeCard(seed: entry.seed, story: TorontoAdventure.summary(for: TorontoAdventure.personID(seed: entry.seed, excluding: store.me.id)),
                                           ready: false, revealed: entry.revealed,
                                           identifier: "discovery.entry.\(entry.id)",
                                           leftTitle: outgoing ? "Revoke" : "Decline",
                                           rightTitle: !outgoing ? (entry.isReady ? "Open" : "Approve") : nil,
                                           visibleRevoke: outgoing && !entry.isReady,
                                           onTap: { path.append(.entry(entry.id, false)) },
                                           onLeft: {
                            withAnimation { if outgoing { model.revoke(entry.id) } else { model.decline(entry.id) } }
                            feedback += 1
                        }, onRight: { model.approve(entry.id); store.connectionPoke = ConnectionPoke(seed: entry.seed); feedback += 1; path.append(.entry(entry.id, true)) })
                            .modifier(DiscoveryScrollArrival(index: index)).id(entry.id)
                    }
                    if entries.isEmpty {
                        empty(outgoing ? "Nobody waiting" : "No new discoveries", detail: "")
                    }
                }
                if let error = model.persistenceError { Text(error).font(.footnote).foregroundStyle(.red) }
            }.padding(.horizontal, 28).padding(.vertical, 22)
        }
        .scrollIndicators(.visible)
        .background(JournalStyle.background).accessibilityIdentifier("discovery.browser")
        .overlay(alignment: .top) {
            if isSearch && searching {
                ProgressView().padding(12).background(JournalStyle.background.opacity(0.92), in: Circle())
                    .accessibilityLabel("Finding discoveries")
                    .accessibilityIdentifier("discovery.search.loading").allowsHitTesting(false)
            }
        }
    }

    private func candidateDetail(_ candidate: DiscoveryCandidate) -> some View {
        ScrollView {
            VStack(spacing: 22) {
                DiscoveryPreviewCard(seed: candidate.seed, story: candidate.story, interactive: true)
                HStack(spacing: 12) {
                    Button("Pass") { pass(candidate); path.removeLast() }
                        .buttonStyle(OutlineButtonStyle()).accessibilityIdentifier("discovery.candidate.pass")
                    Button("Reach out") { reachOut(candidate); path.removeLast() }
                        .buttonStyle(OutlineButtonStyle()).accessibilityIdentifier("discovery.candidate.request")
                }
            }.padding(22)
        }.scrollIndicators(.visible)
    }

    private func empty(_ title: String, detail: String) -> some View {
        ContentUnavailableView(title, systemImage: "person.2", description: Text(detail))

    }
    private func reachOut(_ candidate: DiscoveryCandidate) {
        let requested = withAnimation { model.reachOut(to: candidate) }
        if requested != nil {
            store.connectionPoke = ConnectionPoke(seed: candidate.seed)
            feedback += 1
        }
    }
    private func pass(_ candidate: DiscoveryCandidate) {
        withAnimation { _ = model.pass(candidate) }
        feedback += 1
    }
}

struct DiscoveryPreviewCard: View {
    var seed: Int
    var story: String
    var ready = false
    var revealed = false
    var interactive = false
    var hasRevoke = false
    @Environment(AppStore.self) private var store

    var body: some View {
        Group {
            if interactive { card.modifier(DiscoveryCardTilt(enabled: !ready)) }
            else { card }
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 16) {
                DiscoveryAnonymousAvatar(seed: seed).frame(width: 74, height: 74).clipShape(Circle())
                VStack(alignment: .leading, spacing: 7) {
                    Text(DiscoveryAvatarCatalog.name(seed: seed)).font(JournalStyle.heading(25)).tracking(-0.6)
                        .lineLimit(1).minimumScaleFactor(0.75)
                    if ready {
                        Label(revealed ? "View again" : "Ready to unwrap", systemImage: "checkmark.circle")
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(DiscoveryStyle.forest)
                    }
                }.padding(.trailing, hasRevoke ? 36 : 0)
            }
            if let friend = OraclePortrait.mutualFriend(TorontoAdventure.personID(seed: seed, excluding: store.me.id), store: store) {
                Label("Knows \(friend.name)", systemImage: "person.2").font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DiscoveryStyle.forest)
            }
            Text(story).font(.system(size: 14)).lineSpacing(4).multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }.padding(21).frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(DiscoveryStyle.ink)
            .background(DiscoveryStyle.paper, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(DiscoveryStyle.ink.opacity(0.13), lineWidth: 0.7))
    }
}


struct DiscoverySwipeCard: View {
    let seed: Int
    let story: String
    var ready = false
    var revealed = false
    let identifier: String
    var leftTitle: String?
    var rightTitle: String?
    var visibleRevoke = false
    let onTap: () -> Void
    let onLeft: () -> Void
    let onRight: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var translation = CGSize.zero
    @State private var width: CGFloat = 320
    @Environment(AppStore.self) private var store
    @State private var swipeFeedback = DiscoverySwipeFeedback()

    var body: some View {
        ZStack {
            actionHints
            movingCard
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .accessibilityActions {
            if let leftTitle { Button(leftTitle, action: onLeft) }
            if let rightTitle { Button(rightTitle, action: onRight) }
        }
    }

    private var actionHints: some View {
        HStack {
            if translation.width > 14, let rightTitle { Label(rightTitle, systemImage: "checkmark").foregroundStyle(DiscoveryStyle.green) }
            Spacer()
            if translation.width < -14, let leftTitle { Label(leftTitle, systemImage: "xmark").foregroundStyle(.secondary) }
        }.font(.system(size: 14, weight: .semibold)).padding(24)
            .opacity(min(1.0, Double(abs(translation.width)) / 65.0))
    }

    private var movingCard: some View {
        DiscoveryPreviewCard(seed: seed, story: story, ready: ready, revealed: revealed, hasRevoke: visibleRevoke)
            .contentShape(RoundedRectangle(cornerRadius: 20))
            .onTapGesture(perform: onTap)
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
            .accessibilityAction { onTap() }.accessibilityIdentifier(identifier)
            .overlay(alignment: .topTrailing) { if visibleRevoke { revokeButton } }
            .offset(x: translation.width, y: reduceMotion ? 0 : translation.height * 0.12)
            .rotationEffect(.degrees(reduceMotion ? 0 : Double(translation.width) / 24.0))
            .gesture(pan)
    }

    private var revokeButton: some View {
        Button(action: onLeft) {
            Image(systemName: "xmark").font(.system(size: 14, weight: .medium))
                .frame(width: 44, height: 44)
                .background(DiscoveryStyle.paper.opacity(0.95), in: Circle())
                .overlay(Circle().stroke(DiscoveryStyle.ink.opacity(0.14), lineWidth: 0.7))
        }.buttonStyle(.plain).foregroundStyle(DiscoveryStyle.ink)
            .padding(8).accessibilityLabel("Revoke request")
            .accessibilityIdentifier("discovery.revoke." + identifier.replacingOccurrences(of: "discovery.entry.", with: ""))
    }

    private var pan: HorizontalPanGesture {
        HorizontalPanGesture(enabled: leftTitle != nil || rightTitle != nil, changed: { value, _ in
            let allowed = value.width < 0 ? leftTitle != nil : rightTitle != nil
            translation = CGSize(width: allowed ? value.width : value.width * 0.12, height: value.height)
            if let band = swipeFeedback.update(distance: value.width, threshold: min(100, width * 0.28), allowed: allowed),
               store.state.hapticsEnabled {
                let style: UIImpactFeedbackGenerator.FeedbackStyle = band < 2 ? .soft : band < 4 ? .light : .medium
                UIImpactFeedbackGenerator(style: style).impactOccurred(intensity: 0.35 + Double(band) * 0.14)
            }
        }, ended: endPan)
    }

    private func endPan(_ value: CGSize, _ velocity: CGSize, _ cancelled: Bool) {
        let projected = value.width + velocity.width * 0.14
        let isLeft = value.width < 0
        let allowed = isLeft ? leftTitle != nil : rightTitle != nil
        let crossedThreshold = abs(value.width) > min(100, width * 0.28) || abs(projected) > width * 0.4
        let commit = !cancelled && allowed && abs(value.width) > 24 && crossedThreshold && projected * value.width > 0
        if !commit && swipeFeedback.peakBand > 0 && store.state.hapticsEnabled {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.25)
        }
        swipeFeedback.reset()
        withAnimation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.8)) { translation = .zero }
        if commit { if isLeft { onLeft() } else { onRight() } }
    }
}
