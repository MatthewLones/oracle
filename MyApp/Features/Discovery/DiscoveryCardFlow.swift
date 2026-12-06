import SwiftUI

struct DiscoveryCardFlow: View {
    let model: DiscoveryModel
    let entryID: String
    var onMessage: (Person) -> Void = { _ in }
    var beginWrapping = false
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false
    @State private var activityVisible = false
    @State private var countedViewing = false
    @State private var feedback = 0
    @State private var showingGift = false
    @State private var celebrating = false

    private var entry: DiscoveryEntry? { model.entry(entryID) }
    private var person: Person {
        let id = TorontoAdventure.personID(seed: entry?.seed ?? 0, excluding: store.me.id)
        return store.person(id) ?? store.me
    }

    var body: some View {
        VStack(spacing: 0) {
            if let entry {
                GeometryReader { geometry in
                    let available = geometry.size.height
                    let height = max(500, available - 24)
                    if revealed || entry.revealed {
                        revealedCards(height: max(380, available - 84))
                    } else {
                        ScrollView {
                            VStack(spacing: 0) {
                                Group {
                                    ZStack {
                                        comparison(entry, height: height)
                                            .modifier(DiscoveryFlipFace(angle: showingGift ? 180 : 0, bendsPaper: false)).allowsHitTesting(!showingGift).accessibilityHidden(showingGift)
                                        if entry.isReady {
                                            gift(interactive: true).frame(height: height)
                                                .modifier(DiscoveryFlipFace(angle: showingGift ? 180 : 0, back: true)).allowsHitTesting(showingGift).accessibilityHidden(!showingGift)
                                        }
                                    }
                                }.frame(minHeight: height)
                                    .padding(.horizontal, 20).padding(.top, 12)
                                status(entry).padding(.horizontal, 24).padding(.top, 16).padding(.bottom, 32)
                            }.frame(minHeight: available, alignment: .top)
                        }.scrollIndicators(.visible).accessibilityIdentifier("discovery.card.scroll")
                    }
                }
                .onChange(of: entry.disposition) { _, disposition in
                    if disposition != .pending { dismiss() }
                }
                .task(id: entry.isReady) {
                    if beginWrapping && entry.isReady && !entry.revealed && !showingGift {
                        try? await Task.sleep(for: .milliseconds(420))
                        guard !Task.isCancelled else { return }
                        flipToGift()
                    }
                    if entry.revealed {
                        revealed = true
                        store.acceptDiscoveredFriend(person.id)
                        if !countedViewing { countedViewing = true; model.recordViewing(entryID) }
                        return
                    }
                }
            }
        }.overlayPreferenceValue(DiscoveryRevealBounds.self) { bounds in
            if celebrating, let bounds {
                GeometryReader { geometry in
                    let card = geometry[bounds]
                    DiscoveryConfetti(origin: CGPoint(x: card.midX, y: card.midY))
                }
            }
        }
            .task(id: celebrating) {
                if celebrating { try? await Task.sleep(for: .seconds(3)); celebrating = false }
            }.sensoryFeedback(.impact(weight: .medium), trigger: feedback) { _, _ in store.state.hapticsEnabled }
    }

    private func comparison(_ entry: DiscoveryEntry, height: CGFloat) -> some View {
        VStack(spacing: 18) {
            DiscoveryComparisonCard(seed: entry.seed, approvedByMe: entry.approvedByMe, approvedByThem: entry.approvedByThem, personID: person.id, textViewportHeight: max(220, height - 300))
                .modifier(DiscoveryCardTilt())
            if entry.isReady {
                Button("Unwrap") {
                    OracleFeedback.play(.tap, haptics: store.state.hapticsEnabled)
                    flipToGift()
                }.buttonStyle(DiscoveryNeutralButton()).accessibilityIdentifier("discovery.ready-to-unwrap")
            }
        }
    }

    private func flipToGift() {
        withAnimation(reduceMotion ? nil : .spring(response: 0.8, dampingFraction: 0.8)) { showingGift = true }
    }

    private func gift(interactive: Bool) -> some View {
        WrappedDiscoveryCard(person: person, name: store.me.name.components(separatedBy: " ").first ?? "friend",
                             interactive: interactive) {
            model.reveal(entryID)
            store.acceptDiscoveredFriend(person.id)
            countedViewing = true
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.6, dampingFraction: 0.9)) {
                revealed = true
            }
            celebrating = true
            OracleFeedback.play(.success, haptics: store.state.hapticsEnabled)
            feedback += 1
        }
    }

    private func approvalSeal(isMe: Bool, approved: Bool, seed: Int) -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(approved ? DiscoveryStyle.green.opacity(0.5) : JournalStyle.line)
                .frame(width: 1, height: 16)
            ZStack(alignment: .bottomTrailing) {
                Group {
                    if isMe { AvatarView(person: store.me, size: 88) }
                    else { DiscoveryAnonymousAvatar(seed: seed).frame(width: 88, height: 88).clipShape(Circle()) }
                }.padding(4).background(JournalStyle.background, in: Circle())
                    .overlay(Circle().stroke(approved ? DiscoveryStyle.green.opacity(0.4) : JournalStyle.line, lineWidth: 1))
                Image(systemName: approved ? "checkmark" : "ellipsis")
                    .font(.system(size: 12, weight: .bold)).foregroundStyle(approved ? .white : .secondary)
                    .frame(width: 27, height: 27).background(approved ? DiscoveryStyle.forest : JournalStyle.field, in: Circle())
                    .overlay(Circle().stroke(JournalStyle.background, lineWidth: 2))

            }
            Text(approved ? "Approved" : "Pending")
                .font(.system(size: 11, weight: .medium)).foregroundStyle(approved ? DiscoveryStyle.green : .secondary)
                .padding(.top, 7)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(isMe ? "You" : "Potential friend"): \(approved ? "approved" : "pending approval")")
    }

    @ViewBuilder private func status(_ entry: DiscoveryEntry) -> some View {
        if !entry.isReady {
            if !entry.initiatedByMe {
                HStack(spacing: 12) {
                    Button("Decline") { model.decline(entryID) }
                        .buttonStyle(OutlineButtonStyle()).accessibilityIdentifier("discovery.decline")
                    Button("Approve") { model.approve(entryID); store.connectionPoke = ConnectionPoke(seed: entry.seed); feedback += 1; if model.entry(entryID)?.isReady == true { flipToGift() } }
                        .buttonStyle(OutlineButtonStyle()).accessibilityIdentifier("discovery.approve")
                }
            } else {
                VStack(spacing: 16) {
                    Label("Waiting for their yes", systemImage: "clock")
                        .font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary)
                        .accessibilityIdentifier("discovery.pending")
                    Button("Revoke request") { model.revoke(entryID) }
                        .buttonStyle(OutlineButtonStyle()).padding(.top, 24)
                        .accessibilityIdentifier("discovery.revoke")
                }
            }
        }
    }

    private func revealedCards(height: CGFloat) -> some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 16) {
                if let friend = OraclePortrait.mutualFriend(person.id, store: store) {
                    Label("Knows \(friend.name)", systemImage: "person.2").font(.system(size: 14, weight: .medium))
                        .foregroundStyle(DiscoveryStyle.forest).accessibilityIdentifier("discovery.revealed.mutual")
                }
                DiscoveryProfileCard(person: person, onMessage: onMessage)
                    .modifier(DiscoveryCardTilt())
                    .scrollTransition(.interactive, axis: .vertical) { [reduceMotion] content, phase in
                        content.scaleEffect(phase.isIdentity || reduceMotion ? 1 : 0.94)
                            .opacity(phase.isIdentity ? 1 : 0.65)
                    }
                    .anchorPreference(key: DiscoveryRevealBounds.self, value: .bounds) { $0 }
                    .accessibilityElement(children: .contain).accessibilityIdentifier("discovery.deck.profile")
                DiscoveryActivityCard(active: activityVisible, personID: person.id, onMessage: { onMessage(person) })
                    .scrollTransition(.interactive, axis: .vertical) { [reduceMotion] content, phase in
                        content.scaleEffect(phase.isIdentity || reduceMotion ? 1 : 0.94)
                            .opacity(phase.isIdentity ? 1 : 0.65)
                    }
                    .onScrollVisibilityChange(threshold: 0.25) { activityVisible = $0 }
                    .accessibilityElement(children: .contain).accessibilityIdentifier("discovery.deck.activity")
            }.padding(.horizontal, 20)
        }
        .contentMargins(.vertical, 24, for: .scrollContent)
        .scrollIndicators(.visible).accessibilityIdentifier("discovery.card.scroll")
    }

}

struct DiscoveryProfileCard: View {
    let person: Person
    var onMessage: (Person) -> Void = { _ in }
    @Environment(AppStore.self) private var store
    @State private var seconds = 0.0
    private var recordings: [JournalPhoto] { person.id == store.me.id ? store.photos(for: person.id).filter { $0.kind != .photo } : [] }
    var body: some View {
        OracleProfileCard(person: person, recordings: recordings, recordedSeconds: seconds, inset: 0)
            .accessibilityIdentifier("discovery.profile")
            .task(id: person.id) {
                var total = 0.0
                for recording in recordings {
                    if let url = MediaLibrary.shared.url(for: recording.filename),
                       let duration = await RecordingDurationCache.shared.duration(url) { total += duration }
                }
                if !Task.isCancelled { seconds = total }
            }
    }
}

private struct DiscoveryRevealBounds: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = nextValue() ?? value }
}
