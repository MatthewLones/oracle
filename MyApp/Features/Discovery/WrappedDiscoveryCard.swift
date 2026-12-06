import SwiftUI

struct WrappedDiscoveryCard: View {
    let person: Person
    let name: String
    var interactive = true
    let open: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tearing = false
    @State private var progress: CGFloat = 0
    @State private var origin = UnitPoint.center

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                if tearing { DiscoveryProfileCard(person: person).accessibilityHidden(true).allowsHitTesting(false) }
                if reduceMotion {
                    paper.opacity(1 - progress)
                } else {
                    // Four creased flaps lift away around the exact touch point.
                    // The destination-out mask follows MotionLibrary's ScratchCard
                    // compositing pattern; its brush is a growing, ragged hole here.
                    ForEach(0..<4, id: \.self) { quadrant in
                        paper.frame(width: geometry.size.width, height: geometry.size.height)
                            .mask { quadrantMask(quadrant, size: geometry.size) }
                            .mask {
                                TornPaperHole(progress: progress, origin: origin).fill(style: FillStyle(eoFill: true))
                            }
                            .rotation3DEffect(.degrees(Double(progress) * (quadrant < 2 ? -32 : 32)),
                                              axis: (x: quadrant % 2 == 0 ? 0.8 : -0.8, y: 0.5, z: 0),
                                              anchor: origin, perspective: 0.45)
                            .offset(x: (quadrant % 2 == 0 ? -1 : 1) * progress * 48,
                                    y: (quadrant < 2 ? -1 : 1) * progress * 58)
                            .opacity(1 - Double(max(0, progress - 0.6)) * 2.5)
                    }
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 19))
            .onTapGesture { location in tear(at: location, size: geometry.size) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("A new connection for you, \(name).")
            .accessibilityHint("Unwrap to reveal your new friend")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier(interactive ? "discovery.unwrap" : "discovery.wrapping")
            .accessibilityAction { tear(at: CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2), size: geometry.size) }
            .task(id: tearing) {
                guard tearing else { return }
                do {
                    try await Task.sleep(for: .milliseconds(reduceMotion ? 250 : 1250))
                    try Task.checkCancellation()
                    open()
                } catch { }
            }
        }
    }

    private var paper: some View {
        ZStack {
            DiscoveryWrappingPaper(seed: person.id.unicodeScalars.reduce(0) { $0 + Int($1.value) })
            GeometryReader { geometry in
                Path { path in
                    let w = geometry.size.width, h = geometry.size.height
                    path.move(to: .zero); path.addLine(to: CGPoint(x: w / 2, y: h * 0.51)); path.addLine(to: CGPoint(x: w, y: 0))
                    path.move(to: CGPoint(x: 0, y: h)); path.addLine(to: CGPoint(x: w / 2, y: h * 0.51)); path.addLine(to: CGPoint(x: w, y: h))
                }.stroke(.white.opacity(0.22), lineWidth: 1)
                Rectangle().fill(.white.opacity(0.1)).frame(width: 34)
                    .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
            }.allowsHitTesting(false)
            VStack(spacing: 22) {
                Spacer(minLength: 10)
                Text(OraclePortrait.sketch(person.id).note)
                    .font(JournalStyle.heading(26)).tracking(-0.4).lineSpacing(5)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    .padding(25).padding(.top, 12)
                    .background(Color(red: 1, green: 0.96, blue: 0.73))
                    .overlay(alignment: .top) {
                        Rectangle().fill(.white.opacity(0.44)).frame(width: 65, height: 22).rotationEffect(.degrees(5)).offset(y: -9)
                    }
                    .shadow(color: .black.opacity(0.17), radius: 10, x: 3, y: 9)
                    .rotationEffect(.degrees(-4)).padding(.horizontal, 10)
                Spacer(minLength: 10)
                HStack(spacing: 9) {
                    Image(systemName: "hand.tap").font(.system(size: 18, weight: .light))
                    Text("TAP TO UNWRAP").font(.system(size: 10, weight: .semibold)).tracking(1.8)
                }.padding(.bottom, 32)
            }.padding(.horizontal, 24).foregroundStyle(DiscoveryStyle.ink)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(.white.opacity(0.35), lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 18, y: 8)
    }

    private func quadrantMask(_ index: Int, size: CGSize) -> some View {
        let x = origin.x * size.width, y = origin.y * size.height
        let left = index % 2 == 0, top = index < 2
        return Path(CGRect(x: left ? 0 : x, y: top ? 0 : y,
                           width: left ? x : size.width - x, height: top ? y : size.height - y)).fill(.white)
    }

    private func tear(at location: CGPoint, size: CGSize) {
        guard interactive, !tearing, size.width > 0, size.height > 0 else { return }
        origin = UnitPoint(x: min(1, max(0, location.x / size.width)), y: min(1, max(0, location.y / size.height)))
        tearing = true
        withAnimation(reduceMotion ? .easeOut(duration: 0.24) : .timingCurve(0.3, 0.05, 0.2, 1, duration: 1.2)) { progress = 1 }
    }
}

private struct TornPaperHole: Shape {
    var progress: CGFloat
    var origin: UnitPoint
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }
    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        guard progress > 0 else { return path }
        let center = CGPoint(x: rect.width * origin.x, y: rect.height * origin.y)
        let radius = hypot(max(center.x, rect.width - center.x), max(center.y, rect.height - center.y)) * progress * 1.3
        var tear = Path()
        for index in 0..<100 {
            let angle = Double(index) / 100 * .pi * 2
            let roughness = 0.88 + discoveryRandom(index + 67) * 0.24
            let point = CGPoint(x: center.x + cos(angle) * radius * roughness,
                                y: center.y + sin(angle) * radius * roughness)
            if index == 0 { tear.move(to: point) } else { tear.addLine(to: point) }
        }
        tear.closeSubpath()
        path.addPath(tear)
        return path
    }
}

/// Multicolored, textured paper shared by the overview stack and the actual
/// wrapper. Stable color/grain choices do not change when the card redraws.
struct DiscoveryWrappingPaper: View {
    var seed = 0
    private var warmFirst: Bool { seed.isMultiple(of: 2) }
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                LinearGradient(colors: warmFirst
                    ? [Color(red: 0.83, green: 0.68, blue: 0.89), Color(red: 0.96, green: 0.69, blue: 0.56), Color(red: 0.98, green: 0.86, blue: 0.61), Color(red: 0.46, green: 0.71, blue: 0.65)]
                    : [Color(red: 0.51, green: 0.72, blue: 0.71), Color(red: 0.76, green: 0.79, blue: 0.59), Color(red: 0.97, green: 0.76, blue: 0.63), Color(red: 0.75, green: 0.66, blue: 0.86)],
                    startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(colors: [.white.opacity(0.38), .clear], center: .topTrailing,
                               startRadius: 0, endRadius: max(1, geometry.size.width * 1.1))
                RadialGradient(colors: [Color(red: 0.27, green: 0.49, blue: 0.46).opacity(0.28), .clear], center: .bottomLeading,
                               startRadius: 0, endRadius: max(1, geometry.size.height * 0.7))
                DiscoveryGrain(seed: seed).opacity(0.32).blendMode(.overlay)
                DiscoveryGrain(seed: seed + 791).opacity(0.2).blendMode(.softLight)
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
