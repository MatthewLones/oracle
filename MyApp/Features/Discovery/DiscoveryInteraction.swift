import SwiftUI
import Observation

/// Stable per-entry scatter. The last/front card stays crisp; depth is a
/// property of the pile layer, never a random value generated during rendering.
struct DiscoveryPilePose: Equatable {
    let x: CGFloat
    let y: CGFloat
    let rotation: Double
    let blur: CGFloat

    init(seed: Int, layer: Int, count: Int) {
        let positions: [(CGFloat, CGFloat)] = [(-0.35, -0.20), (0.34, -0.22), (-0.23, 0.33),
                                              (0.35, 0.25), (0.03, -0.36), (-0.40, 0.09), (0.03, 0.03)]
        let point = positions[layer % positions.count]
        let front = layer == count - 1
        x = front ? (CGFloat(discoveryRandom(seed + 41)) - 0.5) * 0.11 : point.0 + (CGFloat(discoveryRandom(seed + 6)) - 0.5) * 0.06
        y = front ? (CGFloat(discoveryRandom(seed + 32)) - 0.5) * 0.11 : point.1 + (CGFloat(discoveryRandom(seed + 22)) - 0.5) * 0.06
        rotation = (discoveryRandom(seed + 19) - 0.5) * 34
        blur = front ? 0 : CGFloat(max(0, count - layer - 1)) * 0.7
    }
}

/// Each distance band clicks once per excursion. Retreating a few points and
/// crossing the same band again cannot spam feedback. A real return to the
/// origin rearms the bands (hysteresis).
struct DiscoverySwipeFeedback {
    private(set) var peakBand = 0
    private(set) var direction = 0
    mutating func update(distance: CGFloat, threshold: CGFloat, allowed: Bool) -> Int? {
        guard allowed else { return nil }
        let magnitude = abs(distance)
        if magnitude < 5 { peakBand = 0; direction = 0; return nil }
        let newDirection = distance < 0 ? -1 : 1
        if direction != newDirection { direction = newDirection; peakBand = 0 }
        let progress = magnitude / max(1, threshold)
        let band = [CGFloat(0.10), 0.36, 0.67, 1.0].filter { progress >= $0 }.count
        guard band > peakBand else { return nil }
        peakBand = band
        return band
    }
    mutating func reset() { peakBand = 0; direction = 0 }
}

struct DiscoveryDrawerEntrance: ViewModifier {
    let index: Int
    var enabled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    func body(content: Content) -> some View {
        let animate = enabled && !reduceMotion
        content
            .scaleEffect(animate && !appeared ? 0.78 : 1, anchor: .top)
            .rotation3DEffect(.degrees(animate && !appeared ? -19 : 0), axis: (x: 1, y: 0, z: 0), perspective: 0.45)
            .rotationEffect(.degrees(animate && !appeared ? (index.isMultiple(of: 2) ? -5 : 5) : 0))
            .offset(y: animate && !appeared ? 70 : 0)
            .opacity(animate && !appeared ? 0.2 : 1)
            .onAppear {
                withAnimation(animate ? .spring(response: 0.52, dampingFraction: 0.84).delay(Double(min(index, 4)) * 0.055) : nil) {
                    appeared = true
                }
            }
    }
}

/// Cards use their content height and settle into the page as they enter it.
struct DiscoveryScrollArrival: ViewModifier {
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .modifier(DiscoveryDrawerEntrance(index: index, enabled: true))
            .scrollTransition(.interactive, axis: .vertical) { [reduceMotion] view, phase in
                view.opacity(reduceMotion || phase.isIdentity ? 1 : 0.45)
                    .scaleEffect(reduceMotion || phase.isIdentity ? 1 : 0.91)
                    .rotation3DEffect(.degrees(reduceMotion ? 0 : -phase.value * 8),
                                      axis: (x: 1, y: 0, z: 0), perspective: 0.45)
                    .offset(y: reduceMotion ? 0 : CGFloat(phase.value) * 24)
            }
    }
}


/// Shared by the source pile and the native sheet host. A cancelled interactive
/// dismissal leaves the sheet presented, so it must also leave its pile lifted.
@MainActor @Observable
final class DiscoveryPilePresentation {
    private(set) var pile: DiscoveryPileKind?
    private(set) var lifted = false
    private(set) var presented = false
    private var launchOrder: [String] = []
    private var generation = 0

    @discardableResult
    func begin(pile: DiscoveryPileKind, entries: [DiscoveryEntry]) -> Int {
        generation += 1
        self.pile = pile
        launchOrder = entries.map(\.id)
        presented = false
        lifted = true
        return generation
    }

    func markPresented(_ generation: Int) -> Bool {
        guard self.generation == generation, lifted else { return false }
        presented = true
        return true
    }

    func cancelPendingLaunch() {
        guard !presented else { return }
        generation += 1
        lifted = false
    }

    func didDismiss() {
        generation += 1
        presented = false
        lifted = false
    }

    func isLifted(pile: DiscoveryPileKind) -> Bool { lifted && self.pile == pile }

    func visualEntries(pile: DiscoveryPileKind, live: [DiscoveryEntry]) -> [DiscoveryEntry] {
        guard isLifted(pile: pile) else { return live }
        let liveByID = Dictionary(live.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ordered = launchOrder.compactMap { liveByID[$0] }
        let known = Set(launchOrder)
        return ordered + live.filter { !known.contains($0.id) }
    }
}
