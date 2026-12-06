import SwiftUI

struct DiscoveryComparisonCard: View {
    let seed: Int
    var approvedByMe: Bool
    var approvedByThem: Bool
    var personID: String? = nil
    var textViewportHeight: CGFloat? = nil
    @Environment(AppStore.self) private var store
    private var otherID: String { personID ?? TorontoAdventure.personID(seed: seed, excluding: store.me.id) }
    var body: some View {
        VStack(spacing: 0) {
            if let friend = OraclePortrait.mutualFriend(otherID, store: store) {
                Label("Knows \(friend.name)", systemImage: "person.2").font(.system(size: 12, weight: .medium))
                    .padding(.bottom, 14).accessibilityIdentifier("discovery.mutual")
            }
            HStack(alignment: .top, spacing: 0) {
                side("You", caption: "Shared with them", text: OraclePortrait.comparison(store.me.id))
                Rectangle().fill(DiscoveryStyle.ink.opacity(0.18)).frame(width: 0.6)
                side("Them", caption: "Shared with you", text: OraclePortrait.comparison(otherID))
            }
                .background(JournalStyle.surface, in: RoundedRectangle(cornerRadius: 23))
                .overlay(RoundedRectangle(cornerRadius: 23).stroke(JournalStyle.line, lineWidth: 0.8))
                .shadow(color: .black.opacity(0.08), radius: 18, y: 9)
            HStack(spacing: 0) {
                seal(isMe: true, approved: approvedByMe)
                seal(isMe: false, approved: approvedByThem)
            }.frame(height: 133)
        }.accessibilityElement(children: .contain).accessibilityIdentifier("discovery.comparison")
    }
    private func side(_ title: String, caption: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            Text(title).font(JournalStyle.heading(28)).tracking(-0.5)
            Text(caption).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
            Group {
                if let textViewportHeight {
                    ScrollView {
                        Text(text).font(.system(size: 13)).lineSpacing(4).fixedSize(horizontal: false, vertical: true).padding(.bottom, 20)
                    }.scrollIndicators(.visible).frame(height: textViewportHeight)
                        .overlay(alignment: .bottom) {
                            LinearGradient(colors: [.clear, JournalStyle.surface], startPoint: .top, endPoint: .bottom)
                                .frame(height: 20).allowsHitTesting(false)
                        }
                } else { Text(text).font(.system(size: 13)).lineSpacing(4).fixedSize(horizontal: false, vertical: true) }
            }.accessibilityIdentifier("discovery.comparison.\(title.lowercased())")
        }.padding(17).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    private func seal(isMe: Bool, approved: Bool) -> some View {
        VStack(spacing: 6) {
            Rectangle().fill(JournalStyle.line).frame(width: 1, height: 18)
            ZStack(alignment: .bottomTrailing) {
                Group {
                    if isMe { AvatarView(person: store.me, size: 74) }
                    else { DiscoveryAnonymousAvatar(seed: seed).frame(width: 74, height: 74).clipShape(Circle()) }
                }.padding(4).background(JournalStyle.background, in: Circle())
                Image(systemName: approved ? "checkmark" : "ellipsis").font(.system(size: 10, weight: .bold))
                    .foregroundStyle(approved ? .white : .secondary).frame(width: 25, height: 25)
                    .background(approved ? DiscoveryStyle.forest : JournalStyle.field, in: Circle())
            }
            Text(approved ? "Approved" : "Pending").font(.system(size: 11)).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }
}

struct DiscoveryConfetti: View {
    var origin: CGPoint = .zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { timeline in
            let t = min(3, timeline.date.timeIntervalSince(start))
            Canvas { context, size in
                guard !reduceMotion, t < 3 else { return }
                let colours: [Color] = [DiscoveryStyle.forest, .orange, .mint, .yellow, .pink]
                for index in 0..<55 {
                    let angle = Double(index) * 2.39996
                    let speed = 90 + discoveryRandom(index + 211) * 200
                    let x = origin.x + cos(angle) * speed * t
                    let y = origin.y + sin(angle) * speed * t + t * t * 110
                    var layer = context
                    layer.opacity = max(0, 1 - t / 3)
                    layer.translateBy(x: x, y: y); layer.rotate(by: .degrees(t * Double(index % 9 + 1) * 70))
                    layer.fill(Path(roundedRect: CGRect(x: -3, y: -5, width: 6, height: 10), cornerRadius: 1), with: .color(colours[index % colours.count]))
                }
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
