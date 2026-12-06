import SwiftUI

struct DiscoverHome: View {
    let model: DiscoveryModel
    let pilePresentation: DiscoveryPilePresentation
    let open: (DiscoveryDrawer) -> Void
    var searchRequest = 0
    var interactionActive = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var openingTask: Task<Void, Never>?
    @State private var page: Int? = 0

    var body: some View {
        GeometryReader { geometry in
            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    VStack(spacing: 12) {
                        pile(title: "Found You", kind: .incoming) { present(.incoming) }
                        pile(title: "Waiting On", kind: .outgoing) { present(.outgoing) }
                    }.padding(.horizontal, 22).padding(.vertical, 16)
                        .frame(height: geometry.size.height).id(0)
                    DiscoveryPromptOrb(model: model, openText: { open(.prompt) }, openResults: { open(.search) }, active: page == 1 && interactionActive)
                        .frame(height: geometry.size.height).id(1)
                }.scrollTargetLayout()
            }.scrollIndicators(.hidden).scrollTargetBehavior(.paging).scrollPosition(id: $page)
                .accessibilityIdentifier("discovery.home.scroll")
                .onChange(of: searchRequest, initial: true) { _, request in
                    if request > 0 { withAnimation(.spring(duration: 0.45)) { page = 1 } }
                }
                .onAppear { model.replenishDemoConnections() }
                .onDisappear { openingTask?.cancel(); pilePresentation.cancelPendingLaunch() }
        }
    }

    private func present(_ drawer: DiscoveryDrawer) {
        guard !pilePresentation.lifted else { return }
        switch drawer {
        case .ready, .incoming, .outgoing:
            guard let kind = drawer.pile else { return }
            let generation = pilePresentation.begin(pile: kind, entries: entries(for: kind))
            if reduceMotion {
                if pilePresentation.markPresented(generation) { open(drawer) }
                return
            }
            openingTask?.cancel()
            openingTask = Task { @MainActor in
                do { try await Task.sleep(for: .milliseconds(220)); try Task.checkCancellation() }
                catch { return }
                guard pilePresentation.markPresented(generation) else { return }
                open(drawer)
            }
        case .search:
            model.prepareOracleForOpening()
            open(drawer)
        default: open(drawer)
        }
    }

    private func entries(for kind: DiscoveryPileKind) -> [DiscoveryEntry] {
        switch kind {
        case .ready: model.readyEntries
        case .incoming: model.foundEntries
        case .outgoing: model.pending(outgoing: true)
        }
    }

    private func pile(title: String, kind: DiscoveryPileKind, action: @escaping () -> Void) -> some View {
        let entries = pilePresentation.visualEntries(pile: kind, live: entries(for: kind))
        let diameter = CGFloat(132 + min(30, entries.count * 4))
        return Button(action: action) {
            VStack(spacing: 12) {
                ZStack {
                    Circle().fill(JournalStyle.field).frame(width: diameter, height: diameter)
                    ForEach(Array(entries.prefix(7).enumerated()), id: \.element.id) { index, entry in
                        let pose = DiscoveryPilePose(seed: entry.seed, layer: index, count: min(7, entries.count))
                        let launching = pilePresentation.isLifted(pile: kind) && !reduceMotion
                        DiscoveryAnonymousAvatar(seed: entry.seed)
                            .frame(width: diameter * 0.53, height: diameter * 0.53).clipShape(Circle())
                            .overlay(Circle().stroke(JournalStyle.background, lineWidth: 2.5))
                            .shadow(color: .black.opacity(0.10), radius: 4, y: 3)
                            .blur(radius: pose.blur)
                            .rotationEffect(.degrees(launching ? pose.rotation * 1.8 : pose.rotation))
                            .offset(x: pose.x * diameter * (launching ? 1.35 : 1),
                                    y: pose.y * diameter - (launching ? CGFloat(index + 1) * 17 : 0))
                            .scaleEffect(launching ? 0.92 : 1)
                            .opacity(launching ? 0.30 : 1)
                            .animation(reduceMotion ? nil : launching
                                ? .easeIn(duration: 0.24).delay(Double(index) * 0.012)
                                : .spring(response: 0.52, dampingFraction: 0.66)
                                    .delay(Double(max(0, min(7, entries.count) - index - 1)) * 0.035), value: launching)

                    }
                    if kind == .ready && !entries.isEmpty {
                        Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white).frame(width: 28, height: 28)
                            .background(DiscoveryStyle.forest, in: Circle())
                            .overlay(Circle().stroke(JournalStyle.background, lineWidth: 3))
                            .offset(x: diameter * 0.36, y: -diameter * 0.30)
                    }
                }.frame(height: diameter + 16)
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Text(title).font(JournalStyle.heading(29)).tracking(-0.5)
                    Text(String(entries.count)).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                        .padding(.horizontal, 7).padding(.vertical, 4).background(JournalStyle.field, in: Capsule())
                        .accessibilityIdentifier("discovery.count.\(kind.rawValue)")
                }
            }.frame(maxWidth: .infinity, minHeight: 230, maxHeight: .infinity)
                .foregroundStyle(.primary).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel(title).accessibilityValue("\(entries.count) \(kind == .ready ? "ready connections" : "connections")")
            .accessibilityIdentifier("discovery.pile.\(kind.rawValue)")
    }

}

struct DiscoveryNeutralButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 16, weight: .semibold))
            .frame(maxWidth: .infinity).frame(minHeight: 52)
            .foregroundStyle(JournalStyle.background)
            .background(Color.primary, in: Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}
