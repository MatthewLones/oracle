import SwiftUI

struct DiscoveryCardFlow: View {
    let model: DiscoveryModel
    let entryID: String
    var onMessage: (Person) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false
    @State private var activityVisible = false
    @State private var countedViewing = false
    @State private var feedback = 0

    private var entry: DiscoveryEntry? { model.entry(entryID) }
    private var person: Person {
        let id = entryID == "demo-4" ? "juan" : ["tristan", "jiv", "juan"][(entry?.seed ?? 0) % 3]
        return store.person(id) ?? store.me
    }

    var body: some View {
        VStack(spacing: 0) {
            if let entry {
                GeometryReader { geometry in
                    let available = geometry.size.height
                    let height = max(500, min(560, available - 24))
                    if revealed || entry.revealed {
                        revealedCards(height: max(380, available - 84))
                    } else {
                        ScrollView {
                            VStack(spacing: 0) {
                                Group {
                                    if entry.isReady {
                                        gift(interactive: true).frame(height: height)
                                    } else {
                                        comparison(entry, height: height)
                                    }
                                }.frame(height: height)
                                    .padding(.horizontal, 20).padding(.top, 12)
                                status(entry).padding(.horizontal, 24).padding(.top, 16).padding(.bottom, 32)
                            }.frame(minHeight: available, alignment: .top)
                        }.scrollIndicators(.hidden).accessibilityIdentifier("discovery.card.scroll")
                    }
                }
                .onChange(of: entry.disposition) { _, disposition in
                    if disposition != .pending { dismiss() }
                }
                .task(id: entry.isReady) {
                    if entry.revealed {
                        revealed = true
                        if !countedViewing { countedViewing = true; model.recordViewing(entryID) }
                        return
                    }
                    // Ready people are immediately wrapped. The old approval
                    // comparison/flip detour no longer delays opening them.
                }
            }
        }.sensoryFeedback(.impact(weight: .medium), trigger: feedback) { _, _ in store.state.hapticsEnabled }
    }

    private func comparison(_ entry: DiscoveryEntry, height: CGFloat) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                storyColumn(title: store.me.name.components(separatedBy: " ").first ?? "You",
                            text: "You make things, spend time with your people, and look for a little adventure in the everyday.", isMe: true)
                Rectangle().fill(DiscoveryStyle.ink.opacity(0.1)).frame(width: 0.5).padding(.vertical, 22)
                storyColumn(title: "Potential friend", text: entry.story, isMe: false)
            }.frame(maxWidth: .infinity).frame(height: height - 148)
                .background(DiscoveryStyle.paper, in: RoundedRectangle(cornerRadius: 19))
                .overlay(RoundedRectangle(cornerRadius: 19).stroke(DiscoveryStyle.ink.opacity(0.13), lineWidth: 0.7))
                .shadow(color: .black.opacity(0.07), radius: 16, y: 7)
                .modifier(DiscoveryCardTilt(enabled: !entry.isReady))
                .accessibilityIdentifier("discovery.comparison")
            HStack(spacing: 0) {
                approvalSeal(isMe: true, approved: entry.approvedByMe, seed: entry.seed)
                approvalSeal(isMe: false, approved: entry.approvedByThem, seed: entry.seed)
            }.frame(height: 148)
        }
    }

    private func storyColumn(title: String, text: String, isMe: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(JournalStyle.heading(isMe ? 28 : 21)).tracking(-0.5)
                .lineLimit(1).minimumScaleFactor(0.75).frame(height: 36, alignment: .leading)
            Text(text).font(.system(size: 13)).lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }.foregroundStyle(DiscoveryStyle.ink).padding(.horizontal, 16).padding(.vertical, 22)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .clipped()
    }

    private func gift(interactive: Bool) -> some View {
        WrappedDiscoveryCard(person: person, name: store.me.name.components(separatedBy: " ").first ?? "friend",
                             interactive: interactive) {
            model.reveal(entryID)
            countedViewing = true
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.6, dampingFraction: 0.9)) {
                revealed = true
            }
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
                    Button("Approve") { model.approve(entryID); feedback += 1 }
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
                DiscoveryProfileCard(person: person, onMessage: onMessage)
                    .frame(minHeight: height).modifier(DiscoveryCardTilt())
                    .scrollTransition(.interactive, axis: .vertical) { [reduceMotion] content, phase in
                        content.scaleEffect(phase.isIdentity || reduceMotion ? 1 : 0.94)
                            .opacity(phase.isIdentity ? 1 : 0.65)
                    }
                    .accessibilityElement(children: .contain).accessibilityIdentifier("discovery.deck.profile")
                DiscoveryActivityCard(active: activityVisible, onMessage: { onMessage(person) })
                    .frame(height: height)
                    .scrollTransition(.interactive, axis: .vertical) { [reduceMotion] content, phase in
                        content.scaleEffect(phase.isIdentity || reduceMotion ? 1 : 0.94)
                            .opacity(phase.isIdentity ? 1 : 0.65)
                    }
                    .onScrollVisibilityChange(threshold: 0.25) { activityVisible = $0 }
                    .accessibilityElement(children: .contain).accessibilityIdentifier("discovery.deck.activity")
            }.padding(.horizontal, 20)
        }
        .contentMargins(.vertical, 42, for: .scrollContent)
        .scrollIndicators(.hidden).accessibilityIdentifier("discovery.card.scroll")
    }

}

struct DiscoveryProfileCard: View {
    let person: Person
    var onMessage: (Person) -> Void = { _ in }
    @Environment(AppStore.self) private var store
    private var latestSource: JournalPhoto? { store.photos(for: person.id).last }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            ProfileIdentityHeader(person: person)
            Text("A new story starts with a hello. Read a little, find a shared moment, and make room for a conversation.")
                .font(.subheadline).lineSpacing(4).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Button { onMessage(person) } label: {
                    Label("Message", systemImage: "bubble.left").frame(maxWidth: .infinity)
                }.buttonStyle(OutlineButtonStyle()).accessibilityIdentifier("discovery.profile.message")
                NavigationLink {
                    ProfileView(personID: person.id, suppliedPerson: person)
                        .navigationBarTitleDisplayMode(.inline)
                } label: {
                    Label("Profile", systemImage: "person.crop.circle").frame(maxWidth: .infinity)
                }.buttonStyle(OutlineButtonStyle()).accessibilityIdentifier("discovery.profile.open")
            }.font(.system(size: 14, weight: .medium))
            if let source = latestSource {
                NavigationLink {
                    SourceRecordingView(reference: SourceReference(postID: source.id))
                } label: {
                    HStack(spacing: 12) {
                        MediaThumbnail(photo: source).frame(width: 62, height: 70).clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 5) {
                            Text(source.isReflection ? "A recent reflection" : "A recent moment")
                                .font(.subheadline.weight(.semibold))
                            Text(source.date.formatted(date: .abbreviated, time: .omitted))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "play.circle").font(.system(size: 24, weight: .light))
                    }.padding(13).background(JournalStyle.field, in: RoundedRectangle(cornerRadius: 20))
                }.buttonStyle(.plain).accessibilityIdentifier("discovery.profile.source")
            }
            NavigationLink {
                JournalBookView(personID: person.id, suppliedPerson: person)
            } label: { CartoonBookCover(person: person) }
                .buttonStyle(.plain).accessibilityLabel("Open the book of \(person.name)")
                .accessibilityIdentifier("discovery.profile.book")
            Text("Keep scrolling for a little inspiration for your first plan.")
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity).multilineTextAlignment(.center)
        }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(.primary)
            .background(JournalStyle.surface, in: RoundedRectangle(cornerRadius: 26))
            .overlay(RoundedRectangle(cornerRadius: 26).stroke(JournalStyle.line, lineWidth: 0.7))
            .shadow(color: .black.opacity(0.06), radius: 18, y: 8)
    }
}
