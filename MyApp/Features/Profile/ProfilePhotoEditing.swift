import ImageIO
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import UIKit

/// Shared by the profile's small pencil and the fullscreen viewer. All three
/// sources enter the same editor; none creates or replaces a journal post.
struct ProfilePhotoEditButton: View {
    var viewerStyle = false
    var identifier = "profile.photo.edit"
    @Environment(AppStore.self) private var store
    @State private var photos = false
    @State private var journal = false
    @State private var camera = false
    @State private var pending: UIImage?
    @State private var crop: ProfileCropInput?
    @State private var error: String?

    var body: some View {
        Menu {
            Button("Photo Library", systemImage: "photo.on.rectangle") { photos = true }
            Button("From journal", systemImage: "book") { journal = true }
            Button("Camera", systemImage: "camera") {
                if UIImagePickerController.isSourceTypeAvailable(.camera) { camera = true }
                else { error = "The camera isn't available here. Choose Photo Library or From journal." }
            }
        } label: {
            Image(systemName: "pencil").font(.system(size: viewerStyle ? 20 : 13, weight: .semibold))
                .frame(width: viewerStyle ? 44 : 30, height: viewerStyle ? 44 : 30)
                .background(viewerStyle ? Color.white.opacity(0.12) : JournalStyle.background, in: Circle())
                .overlay(Circle().stroke(JournalStyle.line, lineWidth: viewerStyle ? 0 : 1))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }.accessibilityLabel("Edit profile photo").accessibilityIdentifier(identifier)
            .sheet(isPresented: $photos, onDismiss: presentCropIfReady) {
                ProfileAvatarPhotoLibrary(select: { image in pending = image; photos = false },
                    cancel: { photos = false }, failure: { error = $0.localizedDescription; photos = false })
                    .ignoresSafeArea()
            }
            .sheet(isPresented: $journal, onDismiss: presentCropIfReady) {
                ProfileJournalPhotoPicker { image in pending = image; journal = false }.journalSheet()
            }
            .fullScreenCover(isPresented: $camera, onDismiss: presentCropIfReady) {
                ProfileAvatarCamera(select: { image in pending = image; camera = false }, cancel: { camera = false }).ignoresSafeArea()
            }
            .fullScreenCover(item: $crop) { input in
                ProfileAvatarCropEditor(image: input.image) { image in
                    let filename = try MediaLibrary.shared.storeProfileAvatar(image)
                    guard store.updateProfileAvatar(filename) else { throw MediaImportError.unsupportedImage }
                    crop = nil
                }
            }
            .alert("Couldn't change profile photo", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: { Text(error ?? "") }
    }
    private func presentCropIfReady() {
        guard !photos, !journal, !camera, crop == nil, let pending else { return }
        self.pending = nil; crop = ProfileCropInput(image: pending)
    }
}

/// The native picker owns loading; the sheet's actual dismissal completion
/// gates the cropper, avoiding overlapping presentations for fast local images.
private struct ProfileAvatarPhotoLibrary: UIViewControllerRepresentable {
    var select: (UIImage) -> Void
    var cancel: () -> Void
    var failure: (Error) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(select: select, cancel: cancel, failure: failure) }
    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images; configuration.selectionLimit = 1
        configuration.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: PHPickerViewController, context: Context) {}
    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let select: (UIImage) -> Void
        let cancel: () -> Void
        let failure: (Error) -> Void
        private var revision = UUID()
        private var request: Progress?
        init(select: @escaping (UIImage) -> Void, cancel: @escaping () -> Void, failure: @escaping (Error) -> Void) {
            self.select = select; self.cancel = cancel; self.failure = failure
        }
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            request?.cancel(); revision = UUID()
            guard let provider = results.first?.itemProvider else { cancel(); return }
            let token = revision
            let type = provider.registeredTypeIdentifiers.first { UTType($0)?.conforms(to: .image) == true } ?? UTType.image.identifier
            request = provider.loadDataRepresentation(forTypeIdentifier: type) { [weak self] data, error in
                Task { @MainActor [weak self] in
                    let image = await Task.detached(priority: .userInitiated) { data.flatMap(ProfileAvatarImage.decode) }.value
                    guard let self, self.revision == token else { return }
                    if let image { self.select(image) }
                    else { self.failure(error ?? MediaImportError.unsupportedImage) }
                }
            }
        }
    }
}

private struct ProfileCropInput: Identifiable {
    let id = UUID()
    let image: UIImage
}

private struct ProfileJournalPhotoPicker: View {
    var select: (UIImage) -> Void
    @Environment(AppStore.self) private var store
    private var photos: [JournalPhoto] { store.photos(for: store.me.id).filter { $0.kind == .photo }.reversed() }
    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Choose a photo")
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], spacing: 4) {
                    ForEach(photos) { photo in
                        Button {
                            if let image = MediaLibrary.shared.image(for: photo.filename) { select(image) }
                        } label: { MediaThumbnail(photo: photo).frame(height: 140).clipped() }
                            .buttonStyle(.plain).accessibilityLabel("Photo from \(photo.date.formatted(date: .abbreviated, time: .omitted))")
                            .accessibilityIdentifier("profile.photo.journal.\(photo.id)")
                    }
                }.padding(.horizontal, 16)
                if photos.isEmpty { ContentUnavailableView("No photos yet", systemImage: "photo") }
            }
        }
    }
}

private struct ProfileAvatarCamera: UIViewControllerRepresentable {
    var select: (UIImage) -> Void
    var cancel: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(select: select, cancel: cancel) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let controller = UIImagePickerController()
        controller.sourceType = .camera; controller.cameraCaptureMode = .photo
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let select: (UIImage) -> Void
        let cancel: () -> Void
        init(select: @escaping (UIImage) -> Void, cancel: @escaping () -> Void) { self.select = select; self.cancel = cancel }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { cancel() }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { select(image) } else { cancel() }
        }
    }
}

enum ProfileAvatarImage {
    /// Decode only enough pixels for editing, applying EXIF orientation before
    /// the image enters the common pan/zoom cropper.
    static func decode(_ data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 4096,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }
    static func normalized(_ image: UIImage, maximum: CGFloat = 4096) -> UIImage {
        guard let cg = image.cgImage else { return image }
        let swaps = [UIImage.Orientation.left, .leftMirrored, .right, .rightMirrored].contains(image.imageOrientation)
        let pixels = CGSize(width: CGFloat(swaps ? cg.height : cg.width), height: CGFloat(swaps ? cg.width : cg.height))
        let ratio = min(1, maximum / max(pixels.width, pixels.height))
        let size = CGSize(width: max(1, floor(pixels.width * ratio)), height: max(1, floor(pixels.height * ratio)))
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }
    static func quarterTurn(_ image: UIImage) -> UIImage {
        guard let cg = image.cgImage else { return image }
        return normalized(UIImage(cgImage: cg, scale: 1, orientation: .left))
    }
    /// Source-space crop, clamped so bouncing/rapid saves never expose blanks.
    static func crop(_ image: UIImage, visibleRect: CGRect) -> UIImage? {
        guard let cg = image.cgImage else { return nil }
        let side = floor(min(max(1, visibleRect.width), CGFloat(cg.width), CGFloat(cg.height)))
        let origin = CGPoint(x: floor(min(max(0, visibleRect.minX), CGFloat(cg.width) - side)),
                             y: floor(min(max(0, visibleRect.minY), CGFloat(cg.height) - side)))
        guard let cut = cg.cropping(to: CGRect(origin: origin, size: CGSize(width: side, height: side)).integral) else { return nil }
        return UIImage(cgImage: cut)
    }
}
