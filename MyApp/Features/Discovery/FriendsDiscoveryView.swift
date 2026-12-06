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
    var model = DiscoveryModel()
    var onMessage: (Person) -> Void = { _ in }
    @Environment(AppStore.self) private var store
    @State private var drawer: DiscoveryDrawer?
    @State private var pilePresentation = DiscoveryPilePresentation()
    @State private var showingCode = false
    @State private var pendingMessage: Person?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                DiscoverHome(model: model, pilePresentation: pilePresentation, open: { drawer = $0 })
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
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
    }

    private var header: some View {
        HStack(spacing: 0) {
            Text("Discover").font(JournalStyle.heading(31)).tracking(-1).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            CircleIconButton(symbol: "qrcode", label: "Your QR code", size: 34) { showingCode = true }
        }.padding(.horizontal, 16).padding(.top, 22).padding(.bottom, 17)
    }
}

