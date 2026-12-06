import SwiftUI

struct DiscoveryActivityCard: View {
    var active: Bool
    var personID = "evan"
    var onMessage: () -> Void = {}
    @Environment(AppStore.self) private var store
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Your first plans").font(JournalStyle.heading(30)).tracking(-0.6)
            ForEach(store.sharedActivities.next(owner: store.me.id, person: personID)) { plan in
                TorontoAdventureView(adventure: plan) {
                    store.activityDrafts["\(store.me.id)|\(personID)"] = plan
                    onMessage()
                }.accessibilityElement(children: .contain).accessibilityIdentifier("discovery.first-plan.\(plan.id)")
            }
        }
    }
}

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
