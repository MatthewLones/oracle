import SwiftUI

enum DiscoveryPileKind: String { case ready, incoming, outgoing }

enum DiscoveryDrawer: Identifiable {
    case search, ready, incoming, outgoing, options, match(String)
    var id: String {
        switch self {
        case .search: "search"
        case .ready: "ready"
        case .incoming: "incoming"
        case .outgoing: "outgoing"
        case .options: "options"
        case .match(let id): "match-\(id)"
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
    var onMessage: (Person) -> Void = { _ in }
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = 0
    @State private var mapSession = FriendsMapSession()
    @State private var mapLocations = MapLocationStore()
    @State private var model = DiscoveryModel(persistenceURL: DiscoveryModel.defaultPersistenceURL, resetsWithDemo: true, demoMode: true)
    @State private var drawer: DiscoveryDrawer?
    @State private var pilePresentation = DiscoveryPilePresentation()
    @State private var showingCode = false
    @State private var pendingMessage: Person?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                Group {
                    if page == 0 { TribeHubView(mapSession: mapSession, mapLocations: mapLocations) }
                    else { DiscoverHome(isOraclePresented: drawer?.id == "search", model: model, pilePresentation: pilePresentation, open: { drawer = $0 }) }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }.toolbar(.hidden, for: .navigationBar)
        }.background(JournalStyle.background)
            .sheet(item: $drawer, onDismiss: {
                // Native completion is authoritative: cancelled interactive
                // dismissals never land the cards or reset the source pile.
                pilePresentation.didDismiss()
                model.replenishDemoConnections()
                if let person = pendingMessage {
                    pendingMessage = nil
                    onMessage(person)
                }
            }) { selection in
                Group {
                    if case .options = selection {
                        DiscoveryOptionsDrawer(model: model)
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
                }.journalSheet()
            }
            .sheet(isPresented: $showingCode) { QRCodeSheet(person: store.me).journalSheet() }
            .sensoryFeedback(.selection, trigger: page) { _, _ in store.state.hapticsEnabled }
    }

    private var header: some View {
        HStack(spacing: 0) {
            HStack(spacing: 13) {
                pageButton("Tribe", index: 0)
                pageButton("Discover", index: 1)
            }
            Spacer(minLength: 4)
            CircleIconButton(symbol: "qrcode", label: "Your QR code", size: 34) { showingCode = true }
        }.padding(.horizontal, 16).padding(.top, 22).padding(.bottom, 17)
            .simultaneousGesture(DragGesture(minimumDistance: 25).onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                withAnimation(reduceMotion ? nil : .snappy) { page = value.translation.width < 0 ? 1 : 0 }
            })
    }

    private func pageButton(_ title: String, index: Int) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) { page = index }
        } label: {
            Text(title).font(JournalStyle.heading(31)).tracking(-1)
                .fontWeight(page == index ? .bold : .regular)
                .foregroundStyle(page == index ? Color.primary : Color.secondary.opacity(0.65))
                .opacity(page == index ? 1 : 0.75)
                .overlay(alignment: .bottom) {
                    Capsule().fill(DiscoveryStyle.green).frame(height: 2)
                        .offset(y: 7).opacity(page == index ? 1 : 0)
                }
                .fixedSize().frame(minHeight: 44)
        }.buttonStyle(.plain).accessibilityIdentifier("friends.page.\(index)")
            .accessibilityAddTraits(page == index ? [.isSelected, .isHeader] : .isHeader)
    }
}

