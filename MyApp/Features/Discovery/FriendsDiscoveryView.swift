import SwiftUI

enum DiscoveryPileKind: String { case ready, incoming, outgoing }

enum DiscoveryDrawer: Identifiable {
    case search, prompt, ready, incoming, outgoing, options, match(String), notice(String)
    var id: String {
        switch self {
        case .search: "search"
        case .prompt: "prompt"
        case .ready: "ready"
        case .incoming: "incoming"
        case .outgoing: "outgoing"
        case .options: "options"
        case .match(let id): "match-\(id)"
        case .notice(let id): "notice-\(id)"
        }
    }
    var pile: DiscoveryPileKind? {
        switch self {
        case .ready: .ready
        case .incoming: .incoming
        case .outgoing: .outgoing
        default: nil
        }
    }
}

struct FriendsDiscoveryView: View {
    var model = DiscoveryModel()
    var onMessage: (Person) -> Void = { _ in }
    @Environment(AppStore.self) private var store
    @State private var drawer: DiscoveryDrawer?
    @State private var pilePresentation = DiscoveryPilePresentation()
    @State private var mode = 0
    @State private var pendingMessage: Person?
    @State private var searchRequest = 0
    @State private var pendingSearch = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                TabView(selection: $mode) {
                    DiscoverHome(model: model, pilePresentation: pilePresentation, open: { drawer = $0 }, searchRequest: searchRequest, interactionActive: mode == 0 && drawer == nil).tag(0)
                    friends.tag(1)
                }.tabViewStyle(.page(indexDisplayMode: .never))
            }.toolbar(.hidden, for: .navigationBar)
        }.background(JournalStyle.background)
            .sheet(item: $drawer, onDismiss: {
                // Native completion is authoritative: cancelled interactive
                // dismissals never land the cards or reset the source pile.
                pilePresentation.didDismiss()
                model.replenishDemoConnections()
                if pendingSearch { pendingSearch = false; drawer = .search }
                if let person = pendingMessage {
                    pendingMessage = nil
                    onMessage(person)
                }
            }) { selection in
                Group {
                    if case .notice(let id) = selection, let entry = model.entry(id) {
                        DiscoveryNoticeSheet(entry: entry) { drawer = .match(id) }
                    } else if case .options = selection {
                        DiscoveryOptionsDrawer(model: model)
                    } else if case .prompt = selection {
                        DiscoveryTextPromptSheet(model: model) {
                            model.reviewOracleQuery()
                            if model.submitOracleQuery() { pendingSearch = true; drawer = nil }
                        }
                    } else if case .search = selection {
                        OracleDrawer(model: model) { person in
                            pendingMessage = person
                            drawer = nil
                        }
                    } else {
                        DiscoveryBrowserDrawer(model: model, mode: selection) { person in
                            pendingMessage = person
                            drawer = nil
                        }
                    }
                }.journalSheet().presentationDetents(isNotice(selection) ? [.height(310)] : [.large])
            }
            .task {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled, drawer == nil, let entry = model.claimNewDiscoveryNotice() else { return }
                drawer = .notice(entry.id)
            }
    }

    private var header: some View {
        HStack(spacing: 23) {
            modeButton("Discover", value: 0)
            modeButton("Friends", value: 1)
            Spacer(minLength: 0)
            OracleRoundButton(symbol: "magnifyingglass", label: "Find people", size: 50) {
                OracleFeedback.play(.tap, haptics: store.state.hapticsEnabled)
                mode = 0; searchRequest += 1
            }.accessibilityIdentifier("discovery.search")
        }.padding(.horizontal, 22).padding(.top, 16).padding(.bottom, 9)
    }
    private func modeButton(_ title: String, value: Int) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.22)) { mode = value }
            OracleFeedback.play(.tap, haptics: store.state.hapticsEnabled)
        } label: {
            VStack(spacing: 8) {
                Text(title).font(.system(size: 16, weight: mode == value ? .semibold : .regular))
                Capsule().fill(mode == value ? Color.primary : .clear).frame(height: 2)
            }.fixedSize(horizontal: true, vertical: false).padding(.top, 10)
        }.buttonStyle(.plain).foregroundStyle(mode == value ? Color.primary : Color.secondary)
            .accessibilityIdentifier(value == 0 ? "discovery.mode.discover" : "discovery.mode.friends")
            .accessibilityAddTraits(mode == value ? .isSelected : [])
    }
    private var friends: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(store.friends.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) { person in
                    NavigationLink { ProfileView(personID: person.id).toolbar(.visible, for: .navigationBar).navigationBarTitleDisplayMode(.inline) } label: {
                        HStack(spacing: 17) {
                            ProfilePhotoAvatar(person: person, size: 62)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(person.name).font(JournalStyle.heading(25)).tracking(-0.5)
                                Text(person.username).font(.system(size: 13)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(.secondary)
                        }.padding(18).background(JournalStyle.surface.opacity(0.55), in: RoundedRectangle(cornerRadius: 24))
                    }.buttonStyle(.plain).accessibilityIdentifier("friends.person.\(person.id)")
                }
            }.padding(20)
        }.scrollIndicators(.hidden).accessibilityIdentifier("friends.rolodex")
    }
    private func isNotice(_ selection: DiscoveryDrawer) -> Bool { if case .notice = selection { true } else { false } }
}

private struct DiscoveryNoticeSheet: View {
    let entry: DiscoveryEntry
    let open: () -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 22) {
            DiscoveryAnonymousAvatar(seed: entry.seed).frame(width: 85, height: 85).clipShape(Circle())
            Text(entry.isReady ? "You found each other" : "Someone found you").font(JournalStyle.heading(29)).tracking(-0.5)
            Button(entry.isReady ? "Unwrap" : "View discovery", action: open)
                .buttonStyle(DiscoveryNeutralButton()).padding(.horizontal, 26)
                .accessibilityIdentifier("discovery.notice.open")
        }.padding(.vertical, 24)
            .overlay(alignment: .topTrailing) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .medium)).frame(width: 44, height: 44)
                }.buttonStyle(.plain).padding(.trailing, 12).accessibilityLabel("Close discovery notice")
                    .accessibilityIdentifier("discovery.notice.close")
            }
            .accessibilityElement(children: .contain).accessibilityIdentifier("discovery.notice")
    }
}
