import SwiftUI

struct DiscoverHome: View {
    var isOraclePresented = false
    let model: DiscoveryModel
    let pilePresentation: DiscoveryPilePresentation
    let open: (DiscoveryDrawer) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settledPage: String? = "overview"
    @State private var orbVisible = false
    @State private var orbOnscreen = false
    @State private var orbPhase = CrystalDropPhase.idle
    @State private var entering = false
    @Environment(AppStore.self) private var store
    @State private var activationFeedback = 0
    @State private var openingTask: Task<Void, Never>?

    var body: some View {
        GeometryReader { geometry in
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    VStack(spacing: 12) {
                        pile(title: "Found You", kind: .incoming) { present(.incoming) }
                        pile(title: "Waiting On", kind: .outgoing) { present(.outgoing) }
                    }.padding(.horizontal, 22).padding(.vertical, 16)
                        .frame(minHeight: geometry.size.height).id("overview")
                    oracleEntry.frame(height: max(360, geometry.size.height)).id("oracle")
                        .onScrollVisibilityChange(threshold: 0.55) { orbVisible = $0 }
                        .onScrollVisibilityChange(threshold: 0.01) { orbOnscreen = $0 }
                }.scrollTargetLayout()
            }.scrollIndicators(.hidden)
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $settledPage)
                .scrollDisabled(entering)
                .onChange(of: orbVisible) { _, visible in
                    orbPhase = visible ? .thinking : .idle
                }
                .onChange(of: isOraclePresented) { _, presented in
                    if !presented { entering = false; orbPhase = orbVisible ? .thinking : .idle }
                }
                .sensoryFeedback(.impact(weight: .medium), trigger: activationFeedback) { _, _ in store.state.hapticsEnabled }
                .accessibilityIdentifier("discovery.home.scroll")
                .onAppear { model.replenishDemoConnections() }
                .onDisappear {
                    openingTask?.cancel()
                    pilePresentation.cancelPendingLaunch()
                }
        }
    }

    private var oracleEntry: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 12)
            Button { enterOracle() } label: {
                CrystalDropView(phase: orbPhase, visible: orbOnscreen && !isOraclePresented)
                    .frame(width: 292, height: 292)
                    .scaleEffect(entering && !reduceMotion ? 4.8 : 1)
                    .opacity(entering ? 0 : 1)
                    .blur(radius: entering && !reduceMotion ? 12 : 0)
                    .animation(reduceMotion ? .easeOut(duration: 0.15) : .timingCurve(0.25, 0.05, 0.35, 1, duration: 0.58), value: entering)
                    .contentShape(Circle())
            }.buttonStyle(.plain).accessibilityLabel("Open Oracle")
                .accessibilityHint("Speak or type a query to find connections")
                .accessibilityIdentifier("discovery.start")
                .accessibilityValue(entering ? "Entering" : orbPhase == .thinking ? "Thinking" : "Idle")
            Spacer(minLength: 12)
            if let error = model.persistenceError { Text(error).font(.footnote).foregroundStyle(.secondary) }
        }.padding(24).frame(maxWidth: .infinity)
    }

    private func enterOracle() {
        guard !entering else { return }
        entering = true; orbPhase = .entering; activationFeedback += 1
        openingTask?.cancel()
        openingTask = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(reduceMotion ? 120 : 460)); try Task.checkCancellation() }
            catch { entering = false; return }
            present(.search)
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
                Text(title).font(JournalStyle.heading(29)).tracking(-0.5)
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
