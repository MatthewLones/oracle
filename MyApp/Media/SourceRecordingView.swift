import AVKit
import SwiftUI

struct SourceRecordingView: View {
    let reference: SourceReference
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var player: AVPlayer?
    @State private var audioLease: UUID?
    @State private var visible = false
    @State private var error: String?
    @State private var reachedSeconds: Double?

    var body: some View {
        NavigationStack {
            Group {
                if let photo = store.journalSource(reference), store.canView(photo) {
                    VStack(spacing: 16) {
                        if photo.kind == .photo {
                            if MediaLibrary.shared.image(for: photo.filename) != nil { MediaThumbnail(photo: photo).scaledToFit() }
                            else { ContentUnavailableView("Source unavailable", systemImage: "photo", description: Text("The image file is no longer available on this device.")) }
                        }
                        else if let player { VideoPlayer(player: player).background(.black) }
                        else if let error {
                            ContentUnavailableView("Source unavailable", systemImage: "exclamationmark.triangle", description: Text(error))
                        }
                        else { ProgressView("Opening recording…") }
                        if let question = store.postContext(for: photo.id)?.questionText {
                            Text(question).font(.headline).padding(.horizontal)
                        }
                        Text(photo.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                        if player != nil, let error { Text(error).foregroundStyle(.secondary).font(.footnote) }
                    }.padding(.bottom)
                } else {
                    ContentUnavailableView("Source unavailable", systemImage: "lock", description: Text("This recording is missing or isn't shared with you."))
                }
            }
            .navigationTitle(reference.postID.hasPrefix("journal-demo-") ? "Demo recording" : "Original source").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
            .background(JournalStyle.background)
        }
        .onAppear { visible = true }
        .accessibilityElement(children: .contain).accessibilityIdentifier("source.recording")
        .accessibilityValue(reachedSeconds.map { "Starting at \(RecordingDuration.label($0))" } ?? "Opening")
        .task(id: reference) {
            player?.pause(); player = nil; releaseAudio()
            error = nil; reachedSeconds = nil
            guard let photo = store.journalSource(reference), store.canView(photo), photo.kind != .photo else { return }
            guard let url = MediaLibrary.shared.url(for: photo.filename) else {
                error = "The recording file is no longer available on this device."
                return
            }
            let asset = AVURLAsset(url: url)
            let duration: Double
            do {
                guard try await asset.load(.isPlayable) else {
                    error = "This recording couldn't be opened."
                    return
                }
                duration = try await asset.load(.duration).seconds
                guard duration.isFinite, duration >= 0 else {
                    error = "This recording doesn't contain a readable duration."
                    return
                }
            } catch {
                self.error = "This recording couldn't be opened."
                return
            }
            guard !Task.isCancelled, visible else { return }
            let opened = AVPlayer(playerItem: AVPlayerItem(asset: asset))
            player = opened
            let target = reference.seconds.isFinite ? min(max(0, reference.seconds), max(0, duration - 0.05)) : 0
            let reached = await opened.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            guard !Task.isCancelled, visible, player === opened else { return }
            if reached {
                reachedSeconds = target
                if scenePhase == .active, await acquireAudio() { opened.play() }
            } else { error = "Use the playback controls to choose a moment." }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { player?.pause(); releaseAudio() }
            else if player != nil { Task { _ = await acquireAudio() } }
        }
        .onDisappear { visible = false; player?.pause(); player = nil; releaseAudio() }
    }

    private func acquireAudio() async -> Bool {
        if audioLease != nil { return true }
        do {
            let acquired = try await CaptureAudioSession.shared.acquire(recording: false)
            guard !Task.isCancelled, visible, scenePhase == .active else {
                CaptureAudioSession.shared.release(acquired)
                return false
            }
            if audioLease == nil { audioLease = acquired }
            else { CaptureAudioSession.shared.release(acquired) }
            return true
        } catch {
            self.error = "Audio couldn't start. Close this recording and try again."
            return false
        }
    }

    private func releaseAudio() {
        if let audioLease { CaptureAudioSession.shared.release(audioLease) }
        audioLease = nil
    }
}

struct PublicationDraftsSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var selected: PublicationDraft?
    var body: some View {
        NavigationStack {
            List {
                if store.state.tribe.drafts.isEmpty { Text("Your saved recordings will wait here until you're ready to share.").foregroundStyle(.secondary) }
                ForEach(store.state.tribe.drafts) { draft in
                    Button { selected = draft } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(draft.questionText ?? draft.purpose.title).font(.headline)
                            Text("\(draft.items.count) item(s) · \(draft.items.first?.date.formatted(date: .abbreviated, time: .shortened) ?? "")").font(.caption).foregroundStyle(.secondary)
                        }.padding(.vertical, 8)
                    }.swipeActions { Button("Discard", role: .destructive) { _ = store.discardDraft(draft.id) } }
                }
            }.navigationTitle("Saved drafts")
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
        }
        .sheet(item: $selected) { draft in
            PostComposerSheet(draft: draft) { selected = nil }.journalSheet()
        }
    }
}
