import AVFoundation
import SwiftUI
import UIKit

struct InlineJournalMedia: View {
    let photo: JournalPhoto
    var active = true
    var autoplay = false
    var reelControls = false
    var reelPlayback: ReelPlayback? = nil
    var summaryDrawer = false
    @Environment(AppStore.self) private var store
    var body: some View {
        Group {
            if photo.kind == .video, let url = MediaLibrary.shared.url(for: photo.filename) {
                InlineJournalVideo(url: url, photo: photo, active: active && !store.isCapturingMedia,
                                   autoplay: autoplay, reelControls: reelControls, pooledPlayback: reelPlayback,
                                   summaryDrawer: summaryDrawer)
            } else if photo.kind == .audio, let url = MediaLibrary.shared.url(for: photo.filename), active && !store.isCapturingMedia {
                JournalAudioPlayer(url: url, active: active)
            } else { MediaThumbnail(photo: photo) }
        }.accessibilityElement(children: .contain).accessibilityIdentifier("inline-media.\(photo.id)")
    }
}

private struct InlineJournalVideo: View {
    let url: URL
    let photo: JournalPhoto
    let active: Bool
    let autoplay: Bool
    let reelControls: Bool
    let pooledPlayback: ReelPlayback?
    let summaryDrawer: Bool
    @State private var standalonePlayback = ReelPlayback()
    @State private var layerReady = false
    @State private var summaryMode = FeedSummaryMode.preview
    @AppStorage("tribe.summary.previewHeight") private var summaryPreviewHeight = 150.0
    @State private var feedbackSymbol: String?
    @State private var feedbackTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppStore.self) private var store
    private var allowed: Bool { active && scenePhase == .active }
    private var playback: ReelPlayback { pooledPlayback ?? standalonePlayback }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottom) {
                Color.black
                InlineVideoLayer(player: playback.player, aspectFill: reelControls,
                                 state: playback.accessibilityState, identifier: "video.status.\(photo.id)",
                                 onReady: { layerReady = true; playback.markDisplayedFrame() }, toggle: videoTapped)
                if !layerReady {
                    Group {
                        if let first = playback.firstFrame { Image(uiImage: first).resizable().scaledToFill() }
                        else if reelControls { JournalStyle.field }
                        else { MediaThumbnail(photo: photo, showsPlaySymbol: false) }
                    }.frame(width: geometry.size.width, height: geometry.size.height).clipped()
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                if reelControls {
                    ReelHoldSurface(began: { side in
                        if side { playback.boost(true) } else { playback.holdCenter(true) }
                    }, ended: { side in
                        if side { playback.boost(false) } else { playback.holdCenter(false) }
                    }, tapped: videoTapped)
                } else {
                    Button { playback.toggle() } label: {
                        Color.clear.contentShape(Rectangle()).overlay {
                            if !playback.isPlaying {
                                Image(systemName: "play.fill").font(.system(size: 26)).foregroundStyle(.white)
                                    .frame(width: 64, height: 64).background(.black.opacity(0.28), in: Circle())
                            }
                        }
                    }.buttonStyle(.plain).accessibilityLabel(playback.isPlaying ? "Pause video" : "Play video")
                        .accessibilityIdentifier("video.play.\(photo.id)").accessibilityValue(playback.accessibilityState)
                }
                scrubber(width: geometry.size.width)
                if summaryDrawer {
                    FeedSummaryDrawer(postID: photo.id, bullets: SampleSummaryCatalog.bullets(for: photo),
                        mode: $summaryMode, previewHeight: $summaryPreviewHeight,
                        availableHeight: geometry.size.height - 36, canSeek: allowed && playback.duration > 0,
                        onReference: { reference in
                            guard reference.postID == photo.id else { return }
                            playback.seekToCitation(seconds: reference.seconds)
                        })
                        .padding(.bottom, 36)
                        .opacity(playback.scrubbing ? 0 : 1).allowsHitTesting(!playback.scrubbing)
                }
                if let feedbackSymbol, reelControls {
                    Image(systemName: feedbackSymbol).font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.white).frame(width: 64, height: 64)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 23))
                        .overlay(RoundedRectangle(cornerRadius: 23).stroke(.white.opacity(0.18), lineWidth: 0.7))
                        .shadow(color: .black.opacity(0.15), radius: 14, y: 5)
                        .frame(maxHeight: .infinity, alignment: .center)
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                if playback.boosted {
                    Text("2×").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 11).padding(.vertical, 6).background(.black.opacity(0.4), in: Capsule())
                        .frame(maxHeight: .infinity, alignment: .top).padding(.top, 16).allowsHitTesting(false)
                }
            }.frame(width: geometry.size.width, height: geometry.size.height).clipped()
        }
        .task(id: "\(url.absoluteString)|\(allowed)|\(playback.identity)") {
            await playback.activate(url: url, active: allowed, autoplay: autoplay, haptics: store.state.hapticsEnabled)
        }
        .onChange(of: playback.identity) { _, _ in layerReady = false }
        .onDisappear {
            feedbackTask?.cancel(); feedbackTask = nil; feedbackSymbol = nil
            layerReady = false
            if pooledPlayback != nil { playback.suspend() } else { playback.dispose() }
        }
    }

    private func videoTapped() {
        guard allowed else { return }
        if summaryDrawer && summaryMode != .collapsed {
            withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.88)) { summaryMode = .collapsed }
            return
        }
        playback.toggle()
        guard reelControls else { return }
        feedbackTask?.cancel()
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.12)) {
            feedbackSymbol = playback.intendsToPlay ? "play.fill" : "pause.fill"
        }
        feedbackTask = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(650)); try Task.checkCancellation() }
            catch { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { feedbackSymbol = nil }
        }
    }

    private func scrubber(width: CGFloat) -> some View {
        let trackWidth = max(1, width - 28)
        let previewCenter = ReelPreviewLayout.center(fraction: playback.scrubFraction, trackWidth: trackWidth, previewWidth: 80)
        return ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [.clear, .black.opacity(0.42)], startPoint: .top, endPoint: .bottom)
                .frame(height: 60).allowsHitTesting(false)
            if playback.scrubbing {
                VStack(spacing: 5) {
                    Group {
                        if let preview = playback.preview ?? playback.firstFrame { Image(uiImage: preview).resizable().scaledToFill() }
                        else { Color.black.opacity(0.35) }
                    }.frame(width: 80, height: 106).clipped().clipShape(RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(.white.opacity(0.7), lineWidth: 1))
                    Text(ReelPlayback.time(playback.previewTime)).font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white).shadow(radius: 2)
                }.accessibilityElement(children: .combine)
                    .accessibilityIdentifier("video.scrub-preview.\(photo.id)")
                    .offset(x: 14 + previewCenter - 40, y: -40).allowsHitTesting(false)
            }
            ReelScrubber(fraction: playback.scrubFraction,
                enabled: allowed && playback.duration > 0, identifier: "video.scrubber.\(photo.id)",
                began: { playback.beginScrub(fraction: $0) }, moved: { playback.updateScrub(fraction: $0) },
                ended: { playback.endScrub(cancelled: $0) })
                .frame(width: trackWidth, height: 30).padding(.horizontal, 14).padding(.bottom, 4)
        }.frame(height: 174, alignment: .bottom).allowsHitTesting(true)
    }
}

/// Clamping uses the track's coordinate space, so the preview follows the thumb
/// while remaining entirely inside the video at both extremes.
enum ReelPreviewLayout {
    static func center(fraction: Double, trackWidth: CGFloat, previewWidth: CGFloat) -> CGFloat {
        let half = min(trackWidth, previewWidth) / 2
        return min(max(half, trackWidth * min(1, max(0, fraction))), max(half, trackWidth - half))
    }
}

private struct InlineVideoLayer: UIViewRepresentable {
    let player: AVPlayer?
    let aspectFill: Bool
    let state: String
    let identifier: String
    let onReady: () -> Void
    let toggle: () -> Void
    func makeUIView(context: Context) -> Surface { Surface() }
    func updateUIView(_ view: Surface, context: Context) {
        view.onReady = onReady; view.toggle = toggle
        view.isAccessibilityElement = true; view.accessibilityLabel = "Video"
        view.state = state; view.updateAccessibilityState(); view.accessibilityIdentifier = identifier
        view.videoLayer.videoGravity = aspectFill ? .resizeAspectFill : .resizeAspect
        if view.videoLayer.player !== player { view.displayRevision = UUID(); view.displayObservation = nil; view.videoLayer.player = player; view.watchDisplay() }
        else if view.videoLayer.isReadyForDisplay {
            let token = view.displayRevision
            Task { @MainActor [weak view] in
                guard let view, view.displayRevision == token else { return }; view.onReady()
            }
        }
    }
    static func dismantleUIView(_ view: Surface, coordinator: ()) { view.displayObservation = nil; view.videoLayer.player = nil }
    final class Surface: UIView {
        var onReady: () -> Void = {}
        var toggle: () -> Void = {}
        var displayObservation: NSKeyValueObservation?
        var displayRevision = UUID()
        var state = "Paused"
        func updateAccessibilityState() {
            accessibilityValue = (state == "Playing" || state == "2x") && !videoLayer.isReadyForDisplay ? "Loading" : state
        }
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var videoLayer: AVPlayerLayer { layer as! AVPlayerLayer }
        override init(frame: CGRect) { super.init(frame: frame); clipsToBounds = true }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        func watchDisplay() {
            let token = displayRevision
            displayObservation = videoLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
                guard layer.isReadyForDisplay else { return }
                Task { @MainActor in
                    guard let self, self.displayRevision == token else { return }
                    self.updateAccessibilityState(); self.onReady()
                }
            }
        }
        override func accessibilityActivate() -> Bool { toggle(); return true }
    }
}

struct PostActions: View {
    let photo: JournalPhoto
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @State private var comments = false
    @State private var confirmingDelete = false
    private var liked: Bool { store.state.likedPhotoIDs.contains(photo.id) }
    var body: some View {
        HStack(spacing: 6) {
            Button { store.toggleLike(photo.id) } label: {
                Image(systemName: liked ? "heart.fill" : "heart").foregroundStyle(liked ? .red : .primary)
                    .frame(width: 42, height: 44)
            }.accessibilityLabel(liked ? "Unlike post" : "Like post").accessibilityIdentifier("post.like.\(photo.id)")
            Button { comments = true } label: {
                HStack(spacing: 5) {
                    Image(systemName: "bubble.left")
                    let count = store.comments(for: photo.id).count
                    if count > 0 { Text(String(count)).font(.caption) }
                }.frame(minWidth: 44, minHeight: 44)
            }.accessibilityLabel("View comments").accessibilityIdentifier("post.comments.\(photo.id)")
            Spacer()
            if photo.kind == .photo, let image = MediaLibrary.shared.image(for: photo.filename, appearance: colorScheme) {
                ShareLink(item: Image(uiImage: image), preview: SharePreview("A reflection", image: Image(uiImage: image))) {
                    Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44)
                }.accessibilityLabel("Share post")
            } else if let url = MediaLibrary.shared.url(for: photo.filename) {
                ShareLink(item: url) { Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44) }
                    .accessibilityLabel("Share post")
            }
            if photo.ownerID == store.me.id {
                Menu {
                    Button("Delete post", role: .destructive) { confirmingDelete = true }
                } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }
                    .accessibilityLabel("Post options").accessibilityIdentifier("post.options.\(photo.id)")
            }
        }.font(.system(size: 20)).buttonStyle(.plain)
            .sheet(isPresented: $comments) { CommentsSheet(photoID: photo.id).journalSheet() }
            .alert("Delete this post?", isPresented: $confirmingDelete) {
                Button("Delete", role: .destructive) { store.removePhoto(photo.id) }
                Button("Cancel", role: .cancel) {}
            } message: { Text("It will be removed from your journal on this device.") }
            .sensoryFeedback(.impact(weight: .light), trigger: liked) { _, _ in store.state.hapticsEnabled }
    }
}
