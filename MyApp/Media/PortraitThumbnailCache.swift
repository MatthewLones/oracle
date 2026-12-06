import ImageIO
import UIKit

@MainActor final class PortraitThumbnailCache {
    static let shared = PortraitThumbnailCache()
    private let cache = NSCache<NSString, UIImage>()
    private var pending: [String: Task<UIImage?, Never>] = [:]
    init() { cache.totalCostLimit = 8 * 1024 * 1024 }
    func image(_ filename: String, pixels: Int = 160) async -> UIImage? {
        let key = "\(filename)|\(pixels)"
        if let cached = cache.object(forKey: key as NSString) { return cached }
        if let task = pending[key] { return await task.value }
        let url = MediaLibrary.shared.url(for: filename)
        let task = Task { @MainActor () -> UIImage? in
            let result: UIImage?
            if let url {
                let cg = await Task.detached(priority: .userInitiated) { () -> CGImage? in
                    guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
                    return CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways:true, kCGImageSourceCreateThumbnailWithTransform:true, kCGImageSourceThumbnailMaxPixelSize:pixels, kCGImageSourceShouldCacheImmediately:true] as CFDictionary)
                }.value
                result = cg.map { UIImage(cgImage: $0) }
            } else if let source = MediaLibrary.shared.image(for: filename) {
                result = source.preparingThumbnail(of: CGSize(width: pixels, height: pixels))
            } else { result = nil }
            if let result { cache.setObject(result, forKey: key as NSString, cost: pixels*pixels*4) }
            pending[key] = nil
            return result
        }
        pending[key] = task
        return await task.value
    }
}
