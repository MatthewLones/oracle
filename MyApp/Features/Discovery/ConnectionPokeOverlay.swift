import SwiftUI

struct ConnectionPoke: Identifiable {
    let id = UUID()
    let seed: Int
    let date = Date()
}
struct ConnectionPokeOverlay: ViewModifier {
    @Environment(AppStore.self) private var store
    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if let poke = store.connectionPoke, Date().timeIntervalSince(poke.date) < 3 {
                HStack(spacing: 9) {
                    DiscoveryAnonymousAvatar(seed: poke.seed).frame(width: 27, height: 27).clipShape(Circle())
                    Text("Poke sent").font(.system(size: 14, weight: .medium))
                    Image(systemName: "paperplane.fill").font(.system(size: 12))
                }.foregroundStyle(DiscoveryStyle.forest).padding(.horizontal, 15).padding(.vertical, 10)
                    .background(.white, in: Capsule()).overlay(Capsule().stroke(JournalStyle.line, lineWidth: 0.7))
                    .shadow(color: .black.opacity(0.1), radius: 12, y: 5).padding(.top, 20)
                    .transition(.move(edge: .top).combined(with: .opacity)).allowsHitTesting(false)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Poke sent to \(DiscoveryAvatarCatalog.name(seed: poke.seed))")
                    .accessibilityIdentifier("discovery.poke.sent")
            }
        }.animation(.spring(response: 0.4, dampingFraction: 0.8), value: store.connectionPoke?.id)
            .task(id: store.connectionPoke?.id) {
                guard let poke = store.connectionPoke else { return }
                try? await Task.sleep(for: .seconds(max(0, 3 - Date().timeIntervalSince(poke.date))))
                guard !Task.isCancelled, store.connectionPoke?.id == poke.id else { return }
                store.connectionPoke = nil
            }
    }
}
