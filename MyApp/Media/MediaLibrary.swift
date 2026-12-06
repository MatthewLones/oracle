import AVFoundation
import CoreTransferable
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct ReferenceCrop: Decodable {
    let reference: String
    let rect: [Double]
}

@MainActor
final class MediaLibrary {
    static let shared = MediaLibrary()
    private let cache = NSCache<NSString, UIImage>()
    private var referenceCrops: [String: ReferenceCrop] = [:]
    private var noteMetadataCache: [String: NoteCardMetadata] = [:]
    private var ordinaryImages: Set<String> = []

    init() {
        cache.totalCostLimit = 48 * 1_024 * 1_024
        if let url = Bundle.main.url(forResource: "ReferenceMedia", withExtension: "json", subdirectory: "Media"),
           let data = try? Data(contentsOf: url) {
            referenceCrops = (try? JSONDecoder().decode([String: ReferenceCrop].self, from: data)) ?? [:]
        }
    }

    func url(for filename: String) -> URL? {
        guard !filename.isEmpty, !filename.hasPrefix("/"), !filename.split(separator: "/").contains("..") else { return nil }
        let imported = URL.documentsDirectory.appending(path: "Media").appending(path: filename)
        if FileManager.default.fileExists(atPath: imported.path) { return imported }
        if let root = Bundle.main.resourceURL?.appending(path: "Media") {
            let bundled = root.appending(path: filename)
            if FileManager.default.fileExists(atPath: bundled.path) { return bundled }
        }
        return nil
    }

    func image(for filename: String, appearance: ColorScheme? = nil) -> UIImage? {
        guard !filename.isEmpty else { return nil }
        if let note = noteMetadata(for: filename) {
            let scheme = appearance ?? (UITraitCollection.current.userInterfaceStyle == .dark ? .dark : .light)
            let key = filename + (scheme == .dark ? ".dark" : ".light")
            if let cached = cache.object(forKey: key as NSString) { return cached }
            let rendered = NoteCardRenderer.image(text: note.text, fontSize: note.fontSize, appearance: scheme)
            cache.setObject(rendered, forKey: key as NSString, cost: Int(rendered.size.width * rendered.size.height * 4))
            return rendered
        }
        if let cached = cache.object(forKey: filename as NSString) { return cached }
        var result: UIImage?
        if let url = url(for: filename) { result = UIImage(contentsOfFile: url.path) }
        if result == nil, let crop = referenceCrops[filename], crop.rect.count == 4,
           let referenceURL = Bundle.main.url(forResource: crop.reference, withExtension: "png", subdirectory: "ref-images"),
           let source = UIImage(contentsOfFile: referenceURL.path)?.cgImage {
            let rect = CGRect(x: crop.rect[0], y: crop.rect[1], width: crop.rect[2], height: crop.rect[3])
            if let cropped = source.cropping(to: rect) { result = UIImage(cgImage: cropped) }
        }
        if let result {
            cache.setObject(result, forKey: filename as NSString,
                            cost: Int(result.size.width * result.size.height * result.scale * result.scale * 4))
        }
        return result
    }

    func videoThumbnail(for filename: String) async -> UIImage? {
        let key = ("video-thumbnail." + filename) as NSString
        if let image = cache.object(forKey: key) { return image }
        guard let url = url(for: filename) else { return nil }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 900, height: 1200)
        guard let result = try? await generator.image(at: .zero) else { return nil }
        let image = UIImage(cgImage: result.image)
        cache.setObject(image, forKey: key, cost: result.image.width * result.image.height * 4)
        return image
    }

    func storeImage(_ data: Data) throws -> String {
        guard let image = UIImage(data: data) else { throw MediaImportError.unsupportedImage }
        let ratio = min(1, 2400 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let jpeg = resized.jpegData(compressionQuality: 0.9) else { throw MediaImportError.unsupportedImage }
        let name = "Imports/\(UUID().uuidString).jpg"
        let destination = try Self.destination(for: name)
        try jpeg.write(to: destination, options: .atomic)
        return name
    }

    /// Avatars are independent from posts. Every save gets a new filename so
    /// previous photos stay on disk and existing image caches remain valid.
    func storeProfileAvatar(_ image: UIImage) throws -> String {
        guard image.size.width.isFinite, image.size.height.isFinite,
              image.size.width > 0, image.size.height > 0, image.scale.isFinite, image.scale > 0 else {
            throw MediaImportError.unsupportedImage
        }
        let side = min(1024, min(image.size.width, image.size.height) * image.scale)
        let size = CGSize(width: side, height: side)
        let scale = max(side / image.size.width, side / image.size.height)
        let drawnSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let rect = CGRect(x: (side - drawnSize.width) / 2, y: (side - drawnSize.height) / 2,
                          width: drawnSize.width, height: drawnSize.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let normalized = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            image.draw(in: rect)
        }
        guard let jpeg = normalized.jpegData(compressionQuality: 0.92) else { throw MediaImportError.unsupportedImage }
        let name = "ProfileAvatars/\(UUID().uuidString).jpg"
        try jpeg.write(to: Self.destination(for: name), options: .atomic)
        cache.setObject(normalized, forKey: name as NSString, cost: Int(side * side * 4))
        return name
    }

    nonisolated static func destination(for filename: String) throws -> URL {
        let url = URL.documentsDirectory.appending(path: "Media").appending(path: filename)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        return url
    }

    func storeNote(_ image: UIImage) throws -> String {
        guard let data = image.pngData() else { throw MediaImportError.unsupportedImage }
        let name = "Notes/\(UUID().uuidString).png"
        try data.write(to: Self.destination(for: name), options: .atomic)
        return name
    }

    func storeNote(text: String, appearance: ColorScheme) throws -> String {
        let filename = try storeNote(NoteCardRenderer.image(text: text, appearance: appearance))
        let metadata = NoteCardMetadata(text: text)
        let sidecar = try Self.destination(for: filename).appendingPathExtension("json")
        do { try JSONEncoder().encode(metadata).write(to: sidecar, options: .atomic) }
        catch {
            if let image = url(for: filename) { try? FileManager.default.removeItem(at: image) }
            throw error
        }
        noteMetadataCache[filename] = metadata
        ordinaryImages.remove(filename)
        return filename
    }

    private func noteMetadata(for filename: String) -> NoteCardMetadata? {
        guard filename.hasPrefix("Notes/"), !ordinaryImages.contains(filename) else { return nil }
        if let cached = noteMetadataCache[filename] { return cached }
        guard let imageURL = url(for: filename),
              let data = try? Data(contentsOf: imageURL.appendingPathExtension("json")),
              let metadata = try? JSONDecoder().decode(NoteCardMetadata.self, from: data), metadata.version == 1 else {
            ordinaryImages.insert(filename)
            return nil
        }
        noteMetadataCache[filename] = metadata
        return metadata
    }

    func storeAudio(_ source: URL) throws -> String {
        let name = "Imports/\(UUID().uuidString).m4a"
        try FileManager.default.copyItem(at: source, to: Self.destination(for: name))
        return name
    }

    func storeVideo(_ source: URL) throws -> String {
        let name = "Imports/\(UUID().uuidString).\(source.pathExtension.isEmpty ? "mov" : source.pathExtension)"
        try FileManager.default.copyItem(at: source, to: Self.destination(for: name))
        return name
    }

    /// Chat media has its own namespace and never creates a journal post. GIF
    /// bytes are preserved so an imported animation is not flattened to a JPEG.
    nonisolated func storeChatMedia(_ data: Data, kind: ChatMediaAttachment.Kind, fileExtension: String? = nil) throws -> String {
        guard !data.isEmpty else { throw MediaImportError.unavailable }
        if kind == .image || kind == .gif {
            guard let image = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(image) > 0 else {
                throw MediaImportError.unsupportedAttachment
            }
            if kind == .gif, (CGImageSourceGetType(image) as String? != UTType.gif.identifier || CGImageSourceGetCount(image) < 2) {
                throw MediaImportError.unsupportedAttachment
            }
        }
        let filename = Self.chatFilename(kind: kind, fileExtension: fileExtension)
        try data.write(to: Self.destination(for: filename), options: .atomic)
        return filename
    }

    nonisolated func storeChatMedia(_ source: URL, kind: ChatMediaAttachment.Kind, fileExtension: String? = nil) throws -> String {
        guard source.isFileURL, let values = try? source.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true, (values.fileSize ?? 0) > 0 else { throw MediaImportError.unavailable }
        if kind == .image || kind == .gif {
            guard let image = CGImageSourceCreateWithURL(source as CFURL, nil), CGImageSourceGetCount(image) > 0 else {
                throw MediaImportError.unsupportedAttachment
            }
            if kind == .gif, (CGImageSourceGetType(image) as String? != UTType.gif.identifier || CGImageSourceGetCount(image) < 2) {
                throw MediaImportError.unsupportedAttachment
            }
        }
        let ext = fileExtension ?? (source.pathExtension.isEmpty ? nil : source.pathExtension)
        let filename = Self.chatFilename(kind: kind, fileExtension: ext)
        let destination = try Self.destination(for: filename)
        do { try FileManager.default.copyItem(at: source, to: destination) }
        catch { try? FileManager.default.removeItem(at: destination); throw error }
        return filename
    }

    private nonisolated static func chatFilename(kind: ChatMediaAttachment.Kind, fileExtension: String?) -> String {
        let fallback: String
        switch kind { case .image: fallback = "jpg"; case .video: fallback = "mp4"; case .audio: fallback = "m4a"; case .gif: fallback = "gif" }
        let proposed = fileExtension?.lowercased() ?? fallback
        let valid = !proposed.isEmpty && proposed.count <= 8 && proposed.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) }
        let ext = kind == .gif ? "gif" : valid ? proposed : fallback
        return "Chat/\(UUID().uuidString).\(ext)"
    }
}

enum MediaImportError: LocalizedError {
    case unsupportedImage, unsupportedAttachment, unavailable
    var errorDescription: String? {
        switch self {
        case .unsupportedImage: "This image couldn't be opened. Please choose another photo."
        case .unsupportedAttachment: "Choose a supported photo, video, voice recording, or GIF."
        case .unavailable: "This item couldn't be downloaded. Check your connection and try again."
        }
    }
}

struct ImportedMovie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let destination = FileManager.default.temporaryDirectory
                .appending(path: UUID().uuidString).appendingPathExtension(received.file.pathExtension)
            try FileManager.default.copyItem(at: received.file, to: destination)
            return Self(url: destination)
        }
    }
}

struct MediaThumbnail: View {
    let photo: JournalPhoto
    var showsPlaySymbol = true
    @State private var videoThumbnail: UIImage?
    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        ZStack {
            JournalStyle.field
            if photo.kind == .audio {
                JournalStyle.surface
                Image(systemName: "waveform").font(.system(size: 34, weight: .light)).foregroundStyle(.primary)
            } else if let image = photo.kind == .video ? videoThumbnail : MediaLibrary.shared.image(for: photo.filename, appearance: colorScheme) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: photo.kind == .video ? "video" : "photo")
                    .font(.title2).foregroundStyle(.secondary)
            }
            if photo.kind == .video, showsPlaySymbol {
                Image(systemName: "play.fill").font(.title2).foregroundStyle(.white)
                    .padding(12).background(.black.opacity(0.3), in: Circle())
            }
        }.clipped().accessibilityLabel(photo.kind == .audio ? "Audio recording" : photo.kind == .video ? "Video" : "Photo")
            .task(id: photo.filename) {
                guard photo.kind == .video else { return }
                videoThumbnail = await MediaLibrary.shared.videoThumbnail(for: photo.filename)
            }
    }
}

