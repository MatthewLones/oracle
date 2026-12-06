import PhotosUI
import Speech
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct MessagesView: View {
    @Binding var selectedPerson: Person?
    @Environment(AppStore.self) private var store
    @State private var search = ""
    @State private var composing = false
    @State private var pendingPerson: Person?

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                PageHeading("Messages") {
                    CircleIconButton(symbol: "square.and.pencil", label: "New message") { composing = true }
                }
                SearchField(text: $search).padding(.horizontal, 16)
                LazyVStack(spacing: 22) {
                    ForEach(filteredConversations) { person in
                        Button { selectedPerson = person } label: {
                            HStack(spacing: 20) {
                                AvatarView(person: person, size: 54)
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(person.name).font(.system(size: 16, weight: .semibold))
                                    Text(preview(person)).font(.system(size: 15)).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityIdentifier("conversation.\(person.id)")
                    }
                    if filteredConversations.isEmpty {
                        ContentUnavailableView(search.isEmpty ? "Say hello" : "No conversations found",
                            systemImage: "bubble.left", description: Text("Start a conversation with one of your people."))
                    }
                }.padding(.horizontal, 16).padding(.top, 22)
            }
        }.scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
            .sheet(isPresented: $composing, onDismiss: { selectedPerson = pendingPerson; pendingPerson = nil }) {
                ComposeMessageSheet { person in pendingPerson = person; composing = false }.journalSheet()
            }
            .navigationDestination(item: $selectedPerson) { person in ConversationView(personID: person.id) }
    }
    private var filteredConversations: [Person] {
        store.conversations.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)
            || $0.username.localizedCaseInsensitiveContains(search) }
    }
    private func preview(_ person: Person) -> String {
        guard let message = store.messages(with: person.id).last else { return "Say hello" }
        let prefix = message.senderID == store.me.id ? "You: " : ""
        let attachmentPreview: String
        switch message.attachment?.kind {
        case .audio: attachmentPreview = "Voice message"
        case .gif: attachmentPreview = "GIF"
        case .video: attachmentPreview = "Video"
        case .image: attachmentPreview = "Photo"
        case nil: attachmentPreview = "Shared a photo"
        }
        let text = message.text.isEmpty ? attachmentPreview : message.text
        let days = JournalCalendar.calendar.dateComponents([.day], from: message.date, to: store.displayDate).day ?? 0
        return prefix + text + (days > 0 ? " · \(days)d" : " · now")
    }
}

struct ComposeMessageSheet: View {
    @Environment(AppStore.self) private var store
    @State private var search = ""
    var select: (Person) -> Void
    var body: some View {
        VStack(spacing: 16) {
            SheetHeader(title: "New message")
            SearchField(text: $search)
            ScrollView {
                LazyVStack(spacing: 20) {
                    ForEach(store.people.filter { $0.id != store.me.id && (search.isEmpty
                        || $0.name.localizedCaseInsensitiveContains(search) || $0.username.localizedCaseInsensitiveContains(search)) }) { person in
                        Button { select(person) } label: {
                            HStack(spacing: 14) {
                                AvatarView(person: person)
                                Text(person.name).fontWeight(.semibold)
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel(person.name)
                            .accessibilityIdentifier("compose.person.\(person.id)")
                    }
                }.padding(.vertical, 12)
            }
        }.padding(.horizontal, 16)
    }
}

struct ConversationView: View {
    let personID: String
    let replyToPhotoID: String?
    @Environment(AppStore.self) private var store
    @State private var draft = ""
    @State private var draftActivity: TorontoAdventure?
    @State private var sharingPhoto = false
    @State private var referencedPhotoID: String?
    @State private var voice = ChatVoiceRecorder()
    @State private var showingCamera = false
    @State private var showingPhotos = false
    @State private var showingFiles = false
    @State private var showingGIFs = false
    @State private var selectedPhotos: [PhotosPickerItem] = []
    @State private var importing = false
    @State private var attachmentError: String?
    @State private var attachmentTask: Task<Void, Never>?
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var focused: Bool

    init(personID: String, replyToPhotoID: String? = nil) {
        self.personID = personID
        self.replyToPhotoID = replyToPhotoID
        _referencedPhotoID = State(initialValue: replyToPhotoID)
    }

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(store.messages(with: personID)) { message in
                        messageRow(message)
                    }
                }.padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            // Let the scroll view reconcile new messages and keyboard resizing in one layout pass.
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .defaultScrollAnchor(.bottom, for: .sizeChanges)
        }
        .background(JournalStyle.background)
        .onAppear {
            let key = "\(store.me.id)|\(personID)"
            if draft.isEmpty, let plan = store.conversationDrafts.removeValue(forKey: key) { draft = plan; focused = true }
            if let plan = store.activityDrafts.removeValue(forKey: key) { draftActivity = plan }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { composer }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                if let person = store.person(personID) {
                    NavigationLink { PersonDetailView(personID: personID) } label: {
                        VStack(spacing: 2) {
                            AvatarView(person: person, size: 30)
                            HStack(spacing: 3) {
                                Text(person.name.split(separator: " ").first.map(String.init) ?? person.name)
                                Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                            }.font(.system(size: 13, weight: .semibold))
                        }
                    }.buttonStyle(.plain).accessibilityLabel("View profile")
                }
            }
        }
        .sheet(isPresented: $sharingPhoto) {
            ShareJournalPhotoSheet { photo in
                store.sendMessage("", to: personID, photoID: photo.id, replyToPhotoID: validReference)
                referencedPhotoID = nil; sharingPhoto = false
            }.journalSheet()
        }
        .fullScreenCover(isPresented: $showingCamera) {
            ChatCameraPicker(select: { picked in
                sendPicked(picked, completion: { showingCamera = false })
            }, cancel: { showingCamera = false }).ignoresSafeArea()
        }
        .sheet(isPresented: $showingGIFs) { ChatGIFPicker { sendPicked($0); showingGIFs = false } }
        .photosPicker(isPresented: $showingPhotos, selection: $selectedPhotos, maxSelectionCount: 10,
                      matching: .any(of: [.images, .videos]), preferredItemEncoding: .current)
        .onChange(of: selectedPhotos) { _, items in importPhotos(items) }
        .fileImporter(isPresented: $showingFiles, allowedContentTypes: [.image, .movie, .audio]) { result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType
                    ?? UTType(filenameExtension: url.pathExtension) ?? .data
                guard let kind = ChatPickedAttachment.kind(for: type) else { throw MediaImportError.unavailable }
                sendPicked(.file(url, kind))
            } catch { attachmentError = error.localizedDescription }
        }
        .alert("Couldn't add attachment", isPresented: Binding(get: { attachmentError != nil }, set: { if !$0 { attachmentError = nil } })) {
            Button("OK") { attachmentError = nil }
        } message: { Text(attachmentError ?? "") }
        .onChange(of: scenePhase) { _, phase in if phase != .active { voice.cancel() } }
        .onDisappear { focused = false; voice.cancel(); attachmentTask?.cancel() }
        .sensoryFeedback(.impact(weight: .light), trigger: store.messages(with: personID).count) { _, _ in store.state.hapticsEnabled }
    }

    private func messageRow(_ message: ChatMessage) -> some View {
        let sent = message.senderID == store.me.id
        return HStack(alignment: .bottom, spacing: 6) {
            if sent { Spacer(minLength: 48) }
            if !sent, let person = store.person(personID) { AvatarView(person: person, size: 22) }
            VStack(alignment: sent ? .trailing : .leading, spacing: 6) {
                if let reference = message.replyToPhotoID, let photo = store.photo(reference) {
                    PostReferenceCard(photo: photo)
                        .frame(maxWidth: 245)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("message.reference.\(photo.id)")
                }
                if let activity = message.activity {
                    Link(destination: activity.url) { TorontoActivityAttachmentView(adventure: activity) }.buttonStyle(.plain)
                        .accessibilityIdentifier("message.activity.\(message.id)")
                }
                if !message.text.isEmpty {
                    Text(message.text).font(.system(size: 17)).padding(.horizontal, 14).padding(.vertical, 10)
                        .foregroundStyle(sent ? JournalStyle.background : Color.primary)
                        .background(sent ? Color.primary : JournalStyle.surface, in: RoundedRectangle(cornerRadius: 22))
                }
                if let photoID = message.photoID, let photo = store.photo(photoID) {
                    InlineJournalMedia(photo: photo).frame(width: 210, height: 250)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                } else if message.photoID != nil || (message.replyToPhotoID != nil && store.photo(message.replyToPhotoID!) == nil) {
                    Label("Source unavailable", systemImage: "lock").font(.caption).foregroundStyle(.secondary)
                }
                if let attachment = message.attachment {
                    ChatAttachmentBubble(attachment: attachment, messageID: message.id, outgoing: sent)
                        .foregroundStyle(sent && attachment.kind == .audio ? JournalStyle.background : Color.primary)
                        .background(attachment.kind == .audio ? (sent ? Color.primary : JournalStyle.surface) : .clear,
                                    in: RoundedRectangle(cornerRadius: 20))
                }
                if message.id == store.messages(with: personID).last?.id {
                    Text(message.date.formatted(.dateTime.weekday(.wide).hour().minute()))
                        .font(.system(size: 11)).foregroundStyle(.secondary).padding(.top, 8)
                }
            }
            if !sent { Spacer(minLength: 48) }
        }
    }

    private var composer: some View {
        VStack(spacing: 8) {
            if let activity = draftActivity {
                HStack(alignment: .top) {
                    TorontoActivityAttachmentView(adventure: activity)
                    Button { draftActivity = nil } label: { Image(systemName: "xmark").frame(width: 36, height: 36) }
                        .buttonStyle(.plain).accessibilityLabel("Remove activity").accessibilityIdentifier("message.activity.remove")
                }.padding(.horizontal, 14).accessibilityElement(children: .contain).accessibilityIdentifier("message.draft-activity")
            }
            if let reference = referencedPhotoID, let photo = store.photo(reference), photo.ownerID == personID {
                HStack(spacing: 10) {
                    PostReferenceCard(photo: photo)
                    Button { referencedPhotoID = nil } label: {
                        Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).frame(width: 36, height: 36)
                    }.buttonStyle(.plain).accessibilityLabel("Remove post reference")
                        .accessibilityIdentifier("message.remove-reference")
                }.padding(.horizontal, 14)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("message.draft-reference.\(photo.id)")
            }
        HStack(alignment: .bottom, spacing: 5) {
            Menu {
                Button("Camera", systemImage: "camera") {
                    focused = false
                    if UIImagePickerController.isSourceTypeAvailable(.camera) { showingCamera = true }
                    else { attachmentError = "The camera isn't available here. Choose Photo Library or Files." }
                }
                Button("Photo Library", systemImage: "photo.on.rectangle") { focused = false; showingPhotos = true }
                Button("From journal", systemImage: "book") { focused = false; sharingPhoto = true }
                Button("Files", systemImage: "folder") { focused = false; showingFiles = true }
            } label: {
                Image(systemName: "plus").font(.system(size: 23)).frame(width: 40, height: 46)
            }.accessibilityLabel("Add attachment").accessibilityIdentifier("message-attachments")
                .disabled(voice.isBusy || importing)
            HStack(alignment: .bottom, spacing: 6) {
                if voice.isBusy {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Circle().fill(.red).frame(width: 5, height: 5)
                            Text(ChatVoiceBubble.time(voice.audio.duration)).monospacedDigit()
                            if voice.audio.isRequestingPermission { ProgressView().controlSize(.mini) }
                        }.font(.system(size: 13, weight: .medium))
                        Text(voice.cancelling ? "Release to cancel" : voice.locked ? "Tap to send" : "Slide left to cancel")
                            .font(.system(size: 11)).foregroundStyle(voice.cancelling ? .red : .secondary).lineLimit(1)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("message.voice.recording")
                } else {
                    TextField("Send a message…", text: $draft, axis: .vertical)
                        .font(.system(size: 17)).lineLimit(1...5).focused($focused)
                        .accessibilityIdentifier("message-input")
                    if draftActivity != nil || !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button(action: send) {
                            Image(systemName: "arrow.up.circle.fill").font(.system(size: 27))
                        }.buttonStyle(.plain).accessibilityLabel("Send message").accessibilityIdentifier("send-message")
                    }
                }
            }.padding(.horizontal, 12).padding(.vertical, 11)
                .frame(minHeight: 46)
                .overlay(RoundedRectangle(cornerRadius: 25).stroke(JournalStyle.line, lineWidth: 1))
            if voice.isBusy {
                Button { voice.cancel() } label: { Image(systemName: "xmark").font(.system(size: 16)).frame(width: 35, height: 46) }
                    .buttonStyle(.plain).accessibilityLabel("Cancel voice message").accessibilityIdentifier("message.voice.cancel")
            } else {
                Button { focused = false; showingGIFs = true } label: { Text("GIF").font(.system(size: 11, weight: .bold)).frame(width: 35, height: 46) }
                    .buttonStyle(.plain).accessibilityLabel("Send a GIF").accessibilityIdentifier("message-gif").disabled(importing)
            }
            ChatMicrophoneControl(recording: voice.isBusy, enabled: !importing,
                tap: {
                    focused = false
                    if voice.isBusy { voice.finish(send: sendVoice) }
                    else { voice.begin(locked: true) }
                }, began: { focused = false; voice.begin(locked: false) },
                moved: { voice.move(horizontal: $0) }, ended: { voice.finish(send: sendVoice) }, cancelled: { voice.cancel() })
                .frame(width: 42, height: 46)
        }.padding(.horizontal, 10)
        if importing { ProgressView().controlSize(.mini) }
        if let error = voice.audio.error { Text(error).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 16) }
        }.padding(.vertical, 10).background(JournalStyle.background)
            .overlay(alignment: .top) { Divider() }
    }

    private func send() {
        let reference = referencedPhotoID.flatMap { id in store.photo(id)?.ownerID == personID ? id : nil }
        if store.sendMessage(draft, to: personID, replyToPhotoID: reference, activity: draftActivity) != nil {
            draft = ""; referencedPhotoID = nil; draftActivity = nil
        }
    }

    private var validReference: String? {
        referencedPhotoID.flatMap { id in store.photo(id)?.ownerID == personID ? id : nil }
    }
    private func sendPicked(_ picked: ChatPickedAttachment, completion: @escaping () -> Void = {}) {
        importing = true
        attachmentTask = Task {
            await persistPicked(picked)
            importing = false; completion()
        }
    }
    private func persistPicked(_ picked: ChatPickedAttachment) async {
        let library = MediaLibrary.shared
        do {
            let attachment = try await Task.detached(priority: .userInitiated) { try picked.persist(using: library) }.value
            guard !Task.isCancelled else { return }
            if store.sendMessage(draft, to: personID, replyToPhotoID: validReference, attachment: attachment) != nil {
                draft = ""; referencedPhotoID = nil
            }
        } catch { if !Task.isCancelled { attachmentError = error.localizedDescription } }
    }
    private func sendVoice(_ clip: ChatVoiceClip) {
        do {
            let filename = try MediaLibrary.shared.storeChatMedia(clip.url, kind: .audio, fileExtension: "m4a")
            let attachment = ChatMediaAttachment(filename: filename, kind: .audio, duration: clip.duration, waveform: clip.waveform)
            if let id = store.sendMessage("", to: personID, replyToPhotoID: validReference, attachment: attachment) {
                referencedPhotoID = nil
                if let stored = MediaLibrary.shared.url(for: filename) {
                    Task {
                        let samples = await Task.detached(priority: .utility) { CaptureAudio.waveformSamples(stored) }.value
                        store.updateMessageWaveform(samples, messageID: id)
                    }
                }
                // Sending is immediate; existing Speech permission permits a
                // separate real transcription update after the message exists.
                if SFSpeechRecognizer.authorizationStatus() == .authorized,
                   let url = MediaLibrary.shared.url(for: filename) {
                    Task {
                        if let text = try? await ChatVoiceTranscriber().transcribe(url, requestPermission: false) {
                            store.updateMessageTranscription(text, messageID: id)
                        }
                    }
                }
            }
        } catch { attachmentError = error.localizedDescription }
    }
    private func importPhotos(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        attachmentTask?.cancel()
        importing = true
        attachmentTask = Task {
            defer { importing = false; selectedPhotos = [] }
            for item in items {
                guard !Task.isCancelled else { return }
                do {
                    if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }),
                       let movie = try await item.loadTransferable(type: ImportedMovie.self) {
                        defer { try? FileManager.default.removeItem(at: movie.url) }
                        guard !Task.isCancelled else { return }
                        await persistPicked(.file(movie.url, .video))
                    } else if let data = try await item.loadTransferable(type: Data.self) {
                        guard !Task.isCancelled else { return }
                        if ChatGIFDecoder.isAnimatedGIF(data) { await persistPicked(.data(data, .gif, "gif")) }
                        else {
                            let suffix = item.supportedContentTypes.first(where: { $0.conforms(to: .image) })?.preferredFilenameExtension ?? "jpg"
                            await persistPicked(.data(data, .image, suffix))
                        }
                    }
                } catch { attachmentError = error.localizedDescription }
            }
        }
    }
}

struct ShareJournalPhotoSheet: View {
    @Environment(AppStore.self) private var store
    var select: (JournalPhoto) -> Void
    var body: some View {
        VStack {
            SheetHeader(title: "Share a photo")
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], spacing: 3) {
                    ForEach(store.photos(for: store.me.id).reversed()) { photo in
                        Button { select(photo) } label: {
                            MediaThumbnail(photo: photo).frame(height: 150).clipped()
                        }.buttonStyle(.plain).accessibilityLabel("Share photo from \(photo.date.formatted(date: .abbreviated, time: .omitted))")
                    }
                }.padding(.horizontal, 16)
            }
        }
    }
}


/// The post context is distinct from a user-selected attachment. Tapping reply
/// only creates this draft card; a message is persisted after explicit Send.
private struct PostReferenceCard: View {
    let photo: JournalPhoto
    var body: some View {
        HStack(spacing: 10) {
            MediaThumbnail(photo: photo, showsPlaySymbol: false)
                .frame(width: 40, height: 52).clipped().clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 3) {
                Text(photo.isReflection ? "Reflection" : photo.kind == .video ? "Recording" : "Post")
                    .font(.system(size: 13, weight: .semibold))
                Text(photo.date.formatted(.dateTime.month(.abbreviated).day()))
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }.padding(8).background(JournalStyle.surface, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Referenced \(photo.isReflection ? "reflection" : "post") from \(photo.date.formatted(date: .abbreviated, time: .omitted))")
    }
}
