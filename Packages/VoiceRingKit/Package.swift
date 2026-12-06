// swift-tools-version: 5.9
// Upstream: https://github.com/Jakubantalik/Libraries.dev
// Vendored at revision a1b5bde2fb00fcecc4143f0f1d516f3bb5e5759a; see LICENSE.
import PackageDescription

// The SwiftUI port of Voice ring, and the emotion kit beside it:
//
// - VoiceRingKit      — the ring (`VoiceRing`), with the meter and moods.
// - VoiceRingEmotion  — on-device emotion: the voice's tone (emotion2vec+)
//   and its words (GoEmotions), as in VoiceGlow Pro. Models from the app.
//
// VoiceCore holds what they share — the engine, the painters, the stereo
// microphone, the voice follower, mood colours — and is re-exported by each.
// VoicePositionKit (where the voice is, its side and distance) builds on
// VoiceCore too; it is a download from libraries.dev/voice-position.
// The repository's root Package.swift points at these same sources; keep
// the two in step.
let package = Package(
    name: "VoiceRingKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "VoiceRingKit", targets: ["VoiceRingKit"]),
        .library(name: "VoiceRingEmotion", targets: ["VoiceRingEmotion"]),
        .library(name: "VoiceCore", targets: ["VoiceCore"]),
    ],
    targets: [
        // the edge refraction is a Metal shader, compiled into the bundle
        .target(name: "VoiceCore", resources: [.process("Render/Refract.metal")]),
        .target(name: "VoiceRingKit", dependencies: ["VoiceCore"]),
        .target(name: "VoiceRingEmotion", dependencies: ["VoiceCore"]),
        .testTarget(name: "VoiceRingKitTests", dependencies: ["VoiceCore", "VoiceRingKit"]),
    ]
)
