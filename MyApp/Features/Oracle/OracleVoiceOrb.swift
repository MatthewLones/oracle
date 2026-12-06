import SwiftUI

/// Native Metal port of beUI's supplied Voice Orb renderer; audio activity is caller-owned.
struct OracleVoiceOrb: View {
    var activity: Double = 0
    var active = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var epoch = Date()

    var body: some View {
        GeometryReader { geometry in
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !active || reduceMotion || scenePhase != .active)) { timeline in
                let level = reduceMotion ? 0 : min(1, max(0, activity))
                Rectangle().fill(.white)
                    .colorEffect(ShaderLibrary.oracleVoiceOrb(.float2(geometry.size),
                        .float(reduceMotion ? 0 : timeline.date.timeIntervalSince(epoch)), .float(level)))
                    .scaleEffect(x: 1 + level * 0.04, y: 1 - level * 0.018)
                    .offset(y: -level * 2)
            }
        }.accessibilityHidden(true)
    }
}
