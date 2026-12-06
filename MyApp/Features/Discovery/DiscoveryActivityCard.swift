import SwiftUI

struct DiscoveryActivityCard: View {
    var active: Bool
    var onMessage: () -> Void = {}
    @State private var mosaicStarted: Date?
    @State private var finished = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Your first adventure").font(JournalStyle.heading(25)).tracking(-0.5)
                .padding(.horizontal, 21).padding(.top, 20).padding(.bottom, 16)
            GeometryReader { geometry in
                if let image = MediaLibrary.shared.image(for: "Discovery/golf.jpg") {
                    TimelineView(.animation(minimumInterval: 1.0 / 30,
                                            paused: !active || finished || reduceMotion || scenePhase != .active)) { timeline in
                        let elapsed = mosaicStarted.map { timeline.date.timeIntervalSince($0) } ?? -1
                        DiscoveryMosaic(image: image, elapsed: reduceMotion && mosaicStarted != nil ? 4 : elapsed,
                                        size: geometry.size)
                    }
                } else {
                    DiscoveryAnonymousAvatar(seed: 0)
                }
            }.frame(maxHeight: .infinity).frame(minHeight: 120)
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 19, topTrailingRadius: 19))
                .accessibilityLabel(finished ? "A green golf course lined with trees" : "Finding your first adventure")
            VStack(alignment: .leading, spacing: 10) {
                Text("A round of golf").font(JournalStyle.heading(29)).tracking(-0.8).lineSpacing(-1)
                    .fixedSize(horizontal: false, vertical: true)
                Rectangle().fill(DiscoveryStyle.ink.opacity(0.15)).frame(height: 0.5).padding(.vertical, 3)
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Amherstview Golf Club").font(.system(size: 12, weight: .semibold))
                        Text("613 389 5222").font(.system(size: 12)).foregroundStyle(DiscoveryStyle.forest.opacity(0.8))
                    }
                    Spacer()
                    Text("NEAR KINGSTON").font(.system(size: 7, weight: .medium)).tracking(1)
                        .foregroundStyle(DiscoveryStyle.forest.opacity(0.65)).padding(.top, 3)
                }
                Button(action: onMessage) {
                    HStack { Text("Plan in chat"); Spacer(); Image(systemName: "bubble.left") }
                        .font(.system(size: 13, weight: .medium)).padding(.horizontal, 17).frame(height: 42)
                        .foregroundStyle(DiscoveryStyle.paper).background(DiscoveryStyle.forest, in: Capsule())
                }.buttonStyle(.plain).accessibilityIdentifier("discovery.activity.chat")
            }.padding(.horizontal, 21).padding(.top, 18).padding(.bottom, 20)
        }.foregroundStyle(DiscoveryStyle.ink)
            .background(DiscoveryStyle.paper, in: RoundedRectangle(cornerRadius: 19))
            .overlay(RoundedRectangle(cornerRadius: 19).stroke(DiscoveryStyle.ink.opacity(0.2), lineWidth: 0.7))
            .shadow(color: .black.opacity(0.1), radius: 15, y: 7)
            .task(id: active) {
                guard active, !finished else { return }
                do {
                    // The sheet settles for a full second before the image forms.
                    try await Task.sleep(for: .seconds(1))
                    try Task.checkCancellation()
                    mosaicStarted = Date()
                    try await Task.sleep(for: .seconds(reduceMotion ? 0.1 : 3))
                    finished = true
                } catch { mosaicStarted = nil }
            }
    }
}

/// SwiftUI Canvas adaptation of Libraries.dev img-fx pixels-organic:
/// 320-point reference grid, sampled photo cells, stable random thresholds,
/// cubic easing and a .07 soft dropout band over a sharp image base.
/// Source: packages/img-fx/src/engine/reveal.ts, paintPixelatedDropLayer.
/// Uses a cached tiny CPU bitmap rather than re-sampling the photo per frame.
private struct DiscoveryMosaic: View {
    let image: UIImage
    let elapsed: Double
    let size: CGSize
    @State private var samples: [Color] = []
    private var columns: Int { max(2, Int((6 + 0.22 * 74) * size.width / 320)) }
    private var rows: Int { max(2, Int((6 + 0.22 * 74) * size.height / 320)) }

    var body: some View {
        Canvas { context, canvasSize in
            var drawing = context
            paint(context: &drawing, canvasSize: canvasSize)
        }.task(id: "\(columns)x\(rows)") { samples = samplePhoto() }
    }

    private func paint(context: inout GraphicsContext, canvasSize: CGSize) {
        let raw = max(0, min(1, elapsed / 3))
        let reveal = 1 - pow(1 - raw, 3)
        let sharp = 1 - pow(1 - max(0, min(1, elapsed / 2.65)), 3)
        let imageRect = coverRect(image.size, in: canvasSize)
        context.fill(Path(CGRect(origin: .zero, size: canvasSize)), with: .color(DiscoveryStyle.ink))
        if elapsed >= 0 {
            context.opacity = reveal
            context.draw(Image(uiImage: image), in: imageRect)
            context.opacity = 1
        }
        let cellW = canvasSize.width / CGFloat(columns), cellH = canvasSize.height / CGFloat(rows)
        for row in 0..<rows {
            for column in 0..<columns {
                let index = row * columns + column
                let threshold = 0.07 + discoveryRandom(index + 301) * 0.86
                let dropout = max(0, min(1, 0.5 + (threshold - sharp) / 0.14))
                let wave = 0.5 + 0.5 * sin(Double(column) * 0.71 + Double(row) * 0.34 + max(0, elapsed) * 2.3)
                let forming = max(0, min(1, reveal * 1.5 - discoveryRandom(index + 91) * 0.35))
                let base = Color(white: 0.13 + wave * 0.3)
                let rect = CGRect(x: CGFloat(column) * cellW, y: CGFloat(row) * cellH,
                                  width: cellW + 0.5, height: cellH + 0.5)
                context.opacity = elapsed < 0 ? 1 : dropout
                context.fill(Path(rect.insetBy(dx: (1 - reveal) * 0.7, dy: (1 - reveal) * 0.7)), with: .color(base))
                if index < samples.count, elapsed >= 0 {
                    context.opacity = dropout * forming
                    context.fill(Path(rect), with: .color(samples[index]))
                }
            }
        }
    }

    private func samplePhoto() -> [Color] {
        let w = columns, h = rows
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        guard let cg = image.cgImage else { return [] }
        bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            context.interpolationQuality = .high
            context.translateBy(x: 0, y: CGFloat(h)); context.scaleBy(x: 1, y: -1)
            context.draw(cg, in: coverRect(image.size, in: CGSize(width: w, height: h)))
        }
        return stride(from: 0, to: bytes.count, by: 4).map {
            Color(red: Double(bytes[$0]) / 255, green: Double(bytes[$0 + 1]) / 255, blue: Double(bytes[$0 + 2]) / 255)
        }
    }

    private func coverRect(_ source: CGSize, in destination: CGSize) -> CGRect {
        let scale = max(destination.width / source.width, destination.height / source.height)
        let width = source.width * scale, height = source.height * scale
        return CGRect(x: (destination.width - width) / 2, y: (destination.height - height) / 2, width: width, height: height)
    }
}
