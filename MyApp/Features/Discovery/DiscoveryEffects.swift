import BorderBeamKit
import SwiftUI
import UIKit

/// The original Libraries.dev engine, isolated so tinting doesn't affect content.
/// Mono is recoloured to forest green after rendering its Metal border layers.
struct DiscoveryBeam: View {
    var radius: CGFloat
    var intense: Bool
    var active = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        if reduceMotion {
            RoundedRectangle(cornerRadius: radius).stroke(DiscoveryStyle.green.opacity(intense ? 0.8 : 0.4), lineWidth: 2)
        } else {
            BorderBeam(size: intense ? .md : .sm, colorVariant: .mono, theme: .dark,
                       staticColors: true, duration: intense ? 3.5 : 9,
                       active: active && scenePhase == .active, borderRadius: radius,
                       brightness: intense ? 1.6 : 1.05, strength: intense ? 1 : 0.65) {
                Color.clear
            }.colorMultiply(intense ? DiscoveryStyle.mint : Color(red: 0.32, green: 0.56, blue: 0.36))
        }
    }
}

struct DiscoveryStarfield: View {
    var active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: !active || reduceMotion || scenePhase != .active)) { timeline in
            let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                    Gradient(colors: [Color(red: 0.03, green: 0.09, blue: 0.065), DiscoveryStyle.ink, .black]),
                    startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
                for index in 0..<115 {
                    let x = discoveryRandom(index * 7 + 1) * size.width
                    let y = discoveryRandom(index * 7 + 2) * size.height
                    let radius = discoveryRandom(index * 7 + 3) * 0.8 + 0.3
                    let alpha = 0.12 + 0.4 * (0.5 + 0.5 * sin(time * 0.6 + Double(index)))
                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: radius * 2, height: radius * 2)),
                                 with: .color(DiscoveryStyle.mint.opacity(alpha)))
                }
                let ring = CGRect(x: size.width * 0.07, y: size.height * 0.1,
                                  width: size.width * 0.86, height: size.height * 0.8)
                context.stroke(Path(ellipseIn: ring), with: .color(DiscoveryStyle.mint.opacity(0.05)), lineWidth: 16)
            }
        }.accessibilityHidden(true)
    }
}

func discoveryRandom(_ seed: Int) -> Double {
    let number = sin(Double(seed) * 127.1 + 311.7) * 43758.5453
    return number - floor(number)
}

enum DiscoveryAvatarCatalog {
    static let filenames: [String] = {
        guard let url = Bundle.main.url(forResource: "manifest", withExtension: "json", subdirectory: "Media/Discovery/Avatars"),
              let data = try? Data(contentsOf: url),
              let names = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return names
    }()
    static func name(seed: Int) -> String {
        let path = filename(seed: seed) as NSString
        let name = (path.lastPathComponent as NSString).deletingPathExtension
        return name.isEmpty ? "Fox" : name.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ").capitalized
    }
    static func filename(seed: Int) -> String {
        guard !filenames.isEmpty else { return "" }
        let index = ((seed % filenames.count) + filenames.count) % filenames.count
        return "Discovery/Avatars/" + filenames[index]
    }
}

struct DiscoveryAnonymousAvatar: View {
    var seed: Int
    var body: some View {
        Group {
            if let image = MediaLibrary.shared.image(for: DiscoveryAvatarCatalog.filename(seed: seed)) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Circle().fill(DiscoveryStyle.mint.opacity(0.4))
            }
        }.accessibilityHidden(true)
    }
}

struct DiscoveryGrain: View {
    var seed = 0
    var body: some View {
        Canvas { context, size in
            for index in 0..<2000 {
                let x = discoveryRandom(index * 3 + seed + 1) * size.width
                let y = discoveryRandom(index * 3 + seed + 2) * size.height
                let white = index % 2 == 0
                context.fill(Path(CGRect(x: x, y: y, width: 1, height: 1)), with: .color(white ? .white : .black))
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Adapted from MotionLibrary/Card/FlipCard.swift (MIT). Animatable face
/// visibility switches at 90°, and the Metal displacement bends each face
/// as it crosses the perspective plane. See Resources/Licenses/MotionLibrary.
struct DiscoveryFlipFace: ViewModifier, Animatable {
    var angle: Double
    var back = false
    var bendsPaper = true
    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }
    func body(content: Content) -> some View {
        let faceAngle = back ? angle - 180 : angle
        let visible = abs(faceAngle) < 90
        Group {
            if bendsPaper {
                content.distortionEffect(ShaderLibrary.discoveryCardWarp(.boundingRect, .float(Float(sin(angle * .pi / 180)))),
                                         maxSampleOffset: CGSize(width: 24, height: 16))
            } else {
                // Native scroll surfaces cannot participate in a distortion shader.
                // They still turn in perspective with the same face visibility.
                content
            }
        }.opacity(visible ? 1 : 0)
            .rotation3DEffect(.degrees(faceAngle), axis: (x: 0.12, y: 1, z: 0), perspective: 0.65)
    }
}

/// MotionLibrary Card/Tilt.swift (MIT), revision 541f258939b7e0b69c4225174c98b42931150317.
/// The native observer never recognizes a gesture or prevents another one.
/// Only SwiftUI transforms enter the Metal card subtree; there is no UIKit view.
struct DiscoveryCardTilt: ViewModifier {
    var enabled = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tilt = CGSize.zero
    @State private var size = CGSize(width: 1, height: 1)
    @State private var pressing = false

    func body(content: Content) -> some View {
        content
            .overlay {
                LinearGradient(colors: [.white.opacity(pressing ? 0.2 : 0), .clear],
                               startPoint: UnitPoint(x: 0.5 - tilt.width * 0.5, y: 0.5 - tilt.height * 0.5),
                               endPoint: UnitPoint(x: 0.5 + tilt.width * 0.5, y: 0.5 + tilt.height * 0.5))
                    .clipShape(RoundedRectangle(cornerRadius: 19)).allowsHitTesting(false)
            }
            .rotation3DEffect(.degrees(reduceMotion || !enabled ? 0 : Double(-tilt.height) * 5), axis: (x: 1, y: 0, z: 0), perspective: 0.45)
            .rotation3DEffect(.degrees(reduceMotion || !enabled ? 0 : Double(tilt.width) * 5), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .gesture(DiscoveryTouchObserver(enabled: enabled, changed: { point in
                pressing = true
                guard !reduceMotion else { return }
                withAnimation(.interactiveSpring(response: 0.16, dampingFraction: 1)) {
                    tilt = CGSize(width: min(1, max(-1, point.x / max(1, size.width) * 2 - 1)),
                                  height: min(1, max(-1, point.y / max(1, size.height) * 2 - 1)))
                }
            }, ended: {
                withAnimation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.7)) {
                    tilt = .zero; pressing = false
                }
            }))
            .onChange(of: enabled) { _, _ in tilt = .zero; pressing = false }
            .onDisappear { tilt = .zero; pressing = false }
    }
}

private struct DiscoveryTouchObserver: UIGestureRecognizerRepresentable {
    var enabled: Bool
    var changed: (CGPoint) -> Void
    var ended: () -> Void

    func makeUIGestureRecognizer(context: Context) -> ObserverRecognizer {
        let recognizer = ObserverRecognizer()
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesBegan = false
        recognizer.delaysTouchesEnded = false
        updateUIGestureRecognizer(recognizer, context: context)
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: ObserverRecognizer, context: Context) {
        recognizer.isEnabled = enabled
        recognizer.changed = { point in changed(context.converter.convert(globalPoint: point)) }
        recognizer.ended = ended
    }

    final class ObserverRecognizer: UIGestureRecognizer {
        var changed: ((CGPoint) -> Void)?
        var ended: (() -> Void)?

        override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { report(touches) }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) { report(touches) }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { ended?(); state = .failed }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { ended?(); state = .failed }
        override func reset() { super.reset(); ended?() }

        private func report(_ touches: Set<UITouch>) {
            guard let touch = touches.first else { return }
            changed?(touch.location(in: nil))
        }
    }
}


/// Observes a tap without recognizing or taking ownership from buttons or the
/// native vertical scroll. Only the peeking card uses the observed tap to snap.
struct DiscoveryTapObserver: UIGestureRecognizerRepresentable {
    var tapped: () -> Void
    func makeUIGestureRecognizer(context: Context) -> Observer {
        let observer = Observer()
        observer.cancelsTouchesInView = false
        observer.delaysTouchesBegan = false
        observer.delaysTouchesEnded = false
        return observer
    }
    func updateUIGestureRecognizer(_ recognizer: Observer, context: Context) { recognizer.tapped = tapped }
    final class Observer: UIGestureRecognizer {
        var tapped: (() -> Void)?
        private var start = CGPoint.zero
        private var moved = false
        override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            start = touches.first?.location(in: nil) ?? .zero
            moved = false
        }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let point = touches.first?.location(in: nil) else { return }
            if hypot(point.x - start.x, point.y - start.y) > 10 { moved = true }
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            if !moved { tapped?() }
            state = .failed
        }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }
    }
}
