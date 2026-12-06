import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import UIKit

/// Preserve and render the actual GIF frames; imported GIFs never go through a
/// JPEG conversion or the journal image importer.
enum ChatGIFDecoder {
    static func isAnimatedGIF(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source), UTType(type as String)?.conforms(to: .gif) == true else { return false }
        return CGImageSourceGetCount(source) > 1
    }
    static func decode(_ data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 1 else { return nil }
        // Bound decoded memory for very large imported animations. Original
        // bytes remain unchanged in message storage.
        let count = CGImageSourceGetCount(source)
        let stride = max(1, Int(ceil(Double(count) / 50)))
        var frames: [UIImage] = []
        var elapsed = 0.0
        for index in Swift.stride(from: 0, to: count, by: stride) {
            guard let frame = CGImageSourceCreateThumbnailAtIndex(source, index, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 320,
                kCGImageSourceCreateThumbnailWithTransform: true
            ] as CFDictionary) else { continue }
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            let delay = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
                ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1
            elapsed += max(0.02, delay) * Double(stride)
            frames.append(UIImage(cgImage: frame))
        }
        return frames.isEmpty ? nil : UIImage.animatedImage(with: frames, duration: elapsed)
    }
}

struct ChatGIFImage: View {
    let url: URL
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let image { AnimatedImageSurface(image: image) }
            else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }.task(id: url) {
            let decoded = await Task.detached(priority: .utility) {
                guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return UIImage?.none }
                return ChatGIFDecoder.decode(data)
            }.value
            guard !Task.isCancelled else { return }
            image = decoded
        }.onDisappear { image = nil }
    }
}

private struct AnimatedImageSurface: UIViewRepresentable {
    let image: UIImage
    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView(); view.contentMode = .scaleAspectFit; view.clipsToBounds = true
        return view
    }
    func updateUIView(_ view: UIImageView, context: Context) { if view.image !== image { view.image = image } }
    static func dismantleUIView(_ view: UIImageView, coordinator: ()) { view.stopAnimating(); view.image = nil }
}
