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

/// One continuous, faint edge shadow, including the status and tab-bar areas.
struct OracleEdgeVignette: View {
    let focused: Bool
    var body: some View {
        Canvas { context, size in
            // Equal distance from every edge; no separate status/tab-bar layers.
            let extent = min(size.width, size.height) / 2
            let floor = exp(-Double(extent) / 62)
            for step in 0..<Int(ceil(extent)) {
                let inset = CGFloat(step)
                guard size.width > inset * 2, size.height > inset * 2 else { break }
                let outer = CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset)
                var ring = Path(outer)
                ring.addRect(outer.insetBy(dx: 1, dy: 1))
                context.fill(ring, with: .color(.black.opacity(0.22 * max(0, (exp(-Double(step) / 62) - floor) / (1 - floor)))), style: FillStyle(eoFill: true))
            }
        }.ignoresSafeArea().opacity(focused ? 1 : 0).allowsHitTesting(false)
            .accessibilityHidden(true)
            .animation(.easeInOut(duration: 0.25), value: focused)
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
