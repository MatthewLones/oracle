import AVKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Native camera output is copied into chat storage by the receiver. It never
/// enters the journal's capture composer or calls addMedia.
struct ChatCameraPicker: UIViewControllerRepresentable {
    var select: (ChatPickedAttachment) -> Void
    var cancel: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(select: select, cancel: cancel) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.mediaTypes = [UTType.image.identifier, UTType.movie.identifier]
        picker.videoQuality = .typeHigh
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let select: (ChatPickedAttachment) -> Void
        let cancel: () -> Void
        init(select: @escaping (ChatPickedAttachment) -> Void, cancel: @escaping () -> Void) { self.select = select; self.cancel = cancel }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { cancel() }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let movie = info[.mediaURL] as? URL { select(.file(movie, .video)) }
            else if let image = info[.originalImage] as? UIImage, let data = image.jpegData(compressionQuality: 0.9) { select(.data(data, .image, "jpg")) }
            else { cancel() }
        }
    }
}

enum ChatPickedAttachment {
    case data(Data, ChatMediaAttachment.Kind, String)
    case file(URL, ChatMediaAttachment.Kind)

    func persist(using library: MediaLibrary) throws -> ChatMediaAttachment {
        switch self {
        case let .data(data, kind, suffix):
            let filename = try library.storeChatMedia(data, kind: kind, fileExtension: suffix)
            return ChatMediaAttachment(filename: filename, kind: kind)
        case let .file(url, kind):
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let filename = try library.storeChatMedia(url, kind: kind, fileExtension: url.pathExtension)
            return ChatMediaAttachment(filename: filename, kind: kind)
        }
    }
    static func kind(for type: UTType) -> ChatMediaAttachment.Kind? {
        if type.conforms(to: .gif) { return .gif }
        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .movie) { return .video }
        if type.conforms(to: .audio) { return .audio }
        return nil
    }
}

struct ChatGIFPicker: View {
    var select: (ChatPickedAttachment) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var photos = false
    @State private var files = false
    @State private var item: PhotosPickerItem?
    @State private var error: String?
    @State private var loading = false
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            SheetHeader(title: "GIFs")
            Button { photos = true } label: { pickerRow("Photo Library", symbol: "photo.on.rectangle") }
                .accessibilityIdentifier("chat.gif.photos")
            Button { files = true } label: { pickerRow("Files", symbol: "folder") }
                .accessibilityIdentifier("chat.gif.files")
            if UIPasteboard.general.contains(pasteboardTypes: [UTType.gif.identifier]) {
                Button {
                    guard let data = UIPasteboard.general.data(forPasteboardType: UTType.gif.identifier), ChatGIFDecoder.isAnimatedGIF(data) else {
                        error = "Choose an animated GIF."; return
                    }
                    select(.data(data, .gif, "gif")); dismiss()
                } label: { pickerRow("Paste GIF", symbol: "doc.on.clipboard") }
            }
            if loading { ProgressView().frame(maxWidth: .infinity) }
            if let error { Text(error).font(.callout).foregroundStyle(.secondary) }
            Spacer(minLength: 0)
        }.buttonStyle(.plain).padding(.horizontal, 20)
            .photosPicker(isPresented: $photos, selection: $item, matching: .images, preferredItemEncoding: .current)
            .onChange(of: item) { _, item in
                guard let item else { return }
                loading = true
                Task {
                    defer { loading = false; self.item = nil }
                    do {
                        guard let data = try await item.loadTransferable(type: Data.self), ChatGIFDecoder.isAnimatedGIF(data) else {
                            error = "Choose an animated GIF."; return
                        }
                        select(.data(data, .gif, "gif")); dismiss()
                    } catch { self.error = error.localizedDescription }
                }
            }
            .fileImporter(isPresented: $files, allowedContentTypes: [.gif]) { result in
                do {
                    let url = try result.get()
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    let data = try Data(contentsOf: url, options: .mappedIfSafe)
                    guard ChatGIFDecoder.isAnimatedGIF(data) else { error = "Choose an animated GIF."; return }
                    select(.data(data, .gif, "gif")); dismiss()
                } catch { self.error = error.localizedDescription }
            }
            .presentationDetents([.height(320), .medium]).presentationDragIndicator(.visible)
            .presentationCornerRadius(30).presentationBackground(JournalStyle.background)
    }
    private func pickerRow(_ title: String, symbol: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 23)).frame(width: 30)
            Text(title).font(.system(size: 17))
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 13)).foregroundStyle(.secondary)
        }.frame(minHeight: 44).contentShape(Rectangle())
    }
}

struct ChatAttachmentBubble: View {
    let attachment: ChatMediaAttachment
    let messageID: String
    var outgoing = false
    @State private var video: AVPlayer?
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        Group {
            switch attachment.kind {
            case .audio: ChatVoiceBubble(attachment: attachment, messageID: messageID, outgoing: outgoing)
            case .gif:
                if let url = MediaLibrary.shared.url(for: attachment.filename) {
                    ChatGIFImage(url: url).frame(width: 220, height: 220)
                        .accessibilityLabel("Animated GIF").accessibilityIdentifier("message.gif.\(messageID)")
                }
            case .image:
                if let image = MediaLibrary.shared.image(for: attachment.filename) {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: 245, maxHeight: 300)
                        .accessibilityLabel("Photo attachment").accessibilityIdentifier("message.image.\(messageID)")
                }
            case .video:
                VideoPlayer(player: video).frame(width: 245, height: 300)
                    .onAppear { if video == nil, let url = MediaLibrary.shared.url(for: attachment.filename) { video = AVPlayer(url: url) } }
                    .onDisappear { video?.pause() }
                    .onChange(of: scenePhase) { _, phase in if phase != .active { video?.pause() } }
                    .accessibilityIdentifier("message.video.\(messageID)")
            }
        }.clipShape(RoundedRectangle(cornerRadius: 18))
    }
}
