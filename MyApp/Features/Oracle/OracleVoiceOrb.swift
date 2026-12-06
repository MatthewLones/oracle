import SwiftUI

/// Native Metal port of beUI's supplied Voice Orb renderer; audio activity is caller-owned.
struct OracleVoiceOrb: View {
    var activity: Double = 0
    var active = true
    var recording = false
    var discovery = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var epoch = Date()

    var body: some View {
        GeometryReader { geometry in
            TimelineView(.animation(minimumInterval: 1.0 / 45, paused: !active || reduceMotion || scenePhase != .active)) { timeline in
                let level = reduceMotion ? 0 : min(1, max(0, activity * 1.5))
                Rectangle().fill(.white)
                    .colorEffect(ShaderLibrary.oracleVoiceOrb(.float2(geometry.size),
                        .float(reduceMotion ? 0 : timeline.date.timeIntervalSince(epoch)), .float(level), .float(discovery ? 1 : 0)))
                    .scaleEffect(x: 1 + level * 0.075, y: 1 - level * 0.035)
                    .offset(y: -level * 4)
                    .animation(.interactiveSpring(response: 0.12, dampingFraction: 0.63), value: level)
            }
        }.scaleEffect(recording && !reduceMotion ? 1.12 : 1)
            .animation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.2), value: recording)
            .accessibilityHidden(true)
    }
}
