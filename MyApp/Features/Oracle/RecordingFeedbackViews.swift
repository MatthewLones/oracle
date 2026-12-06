import SwiftUI

struct RecordingSaveEvent: Identifiable {
    let id = UUID()
    let postID: String
    let kind: MediaKind
    let points: Int
}

enum RecordingSaveAnchor: Hashable { case orb, profile }
struct RecordingSaveAnchors: PreferenceKey {
    static var defaultValue: [RecordingSaveAnchor: Anchor<CGRect>] = [:]
    static func reduce(value: inout [RecordingSaveAnchor: Anchor<CGRect>], nextValue: () -> [RecordingSaveAnchor: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, next in next })
    }
}

struct RecordingFocusBackground: View {
    let focused: Bool
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                JournalStyle.background
                Color(red: 0.075, green: 0.09, blue: 0.08).opacity(focused ? 0.92 : 0)
                RadialGradient(colors: [.clear, .black.opacity(0.7)], center: UnitPoint(x: 0.5, y: 0.4),
                    startRadius: 75, endRadius: max(geometry.size.width, geometry.size.height) * 0.7)
                    .opacity(focused ? 1 : 0)
            }
        }.ignoresSafeArea(edges: .bottom).allowsHitTesting(false)
            .animation(.easeInOut(duration: 0.32), value: focused)
    }
}

struct RecordingSavedCelebration: View {
    let event: RecordingSaveEvent
    let origin: CGPoint
    let destination: CGPoint
    let complete: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var flying = false
    @State private var acknowledged = false
    var body: some View {
        ZStack {
            if !reduceMotion {
                Image(systemName: event.kind == .video ? "video.fill" : "waveform")
                    .font(.system(size: 20, weight: .medium)).foregroundStyle(.white)
                    .frame(width: 50, height: 50).background(DiscoveryStyle.forest, in: Circle())
                    .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
                    .scaleEffect(flying ? 0.3 : 1).opacity(acknowledged ? 0 : 1)
                    .position(flying ? destination : origin)
                    .accessibilityHidden(true)
            }
            VStack {
                Spacer()
                if acknowledged {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(DiscoveryStyle.forest)
                        Text("Saved to profile").font(.system(size: 14, weight: .medium))
                        if event.points > 0 {
                            Text("+\(event.points)").font(JournalStyle.heading(23)).foregroundStyle(DiscoveryStyle.forest)
                        }
                    }.padding(.horizontal, 19).padding(.vertical, 13)
                        .background(.regularMaterial, in: Capsule())
                        .shadow(color: .black.opacity(0.08), radius: 15, y: 5)
                        .transition(.opacity.combined(with: .scale(scale: 0.94)))
                        .accessibilityElement(children: .contain).accessibilityIdentifier("recording.saved")
                }
                Color.clear.frame(height: 85)
            }
        }.allowsHitTesting(false).task {
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .spring(duration: 0.7, bounce: 0.08)) { flying = true }
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.18)) { acknowledged = true }
            try? await Task.sleep(for: .milliseconds(1900))
            if !Task.isCancelled { complete() }
        }
    }
}
