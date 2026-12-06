import AVFoundation
import Observation
import SwiftUI
import UIKit

/// A prepared player survives focus changes. Source preparation and preview
/// decoding have their own lifetime; neither is restarted by a scrolling finger.
@MainActor @Observable
final class ReelPlayback {
    private(set) var player: AVPlayer?
    private(set) var isPlaying = false
    private(set) var elapsed: Double = 0
    private(set) var duration: Double = 0
    private(set) var scrubbing = false
    private(set) var boosted = false
    private(set) var holdingPause = false
    private(set) var preview: UIImage?
    private(set) var previewTime: Double = 0
    private(set) var decodedPreviewTime: Double?
    private(set) var firstFrame: UIImage?
    private(set) var ready = false
    private(set) var prepared = false
    private(set) var prerolled = false
    private(set) var displayedFrame = false
    private(set) var cachedPreviewCount = 0
    private(set) var completedPreviewDecodes = 0
    let identity = UUID()
    let managedByPool: Bool
    @ObservationIgnored private var active = false
    @ObservationIgnored private var sourceURL: URL?
    @ObservationIgnored private var observer: Any?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var statusObserver: NSKeyValueObservation?
    @ObservationIgnored private var assetRevision = UUID()
    @ObservationIgnored private var playRevision = UUID()
    @ObservationIgnored private var preparationTask: Task<Void, Never>?
    @ObservationIgnored private var previewWorker: Task<Void, Never>?
    @ObservationIgnored private var generator: AVAssetImageGenerator?
    @ObservationIgnored private var firstFrameGenerator: AVAssetImageGenerator?
    @ObservationIgnored private var previewCache: [Int: UIImage] = [:]
    @ObservationIgnored private var previewOrder: [Int] = []
    @ObservationIgnored private var requestedPreview: Int?
    @ObservationIgnored private var warmingPreviews: [Int] = []
    @ObservationIgnored private var resumeAfterScrub = false
    @ObservationIgnored private var resumeAfterScrubSeek = false
    @ObservationIgnored private var resumeAfterHold = false
    @ObservationIgnored private var haptics = false
    @ObservationIgnored private var scrubOriginTime = 0.0
    @ObservationIgnored private var scrubSeekInFlight = false
    private let previewInterval = 0.1

    init(managedByPool: Bool = false) { self.managedByPool = managedByPool }

    var accessibilityState: String { boosted ? "2x" : isPlaying ? "Playing" : "Paused" }
    var scrubFraction: Double { duration > 0 ? min(1, max(0, elapsed / duration)) : 0 }
    var intendsToPlay: Bool {
        isPlaying || (scrubbing && resumeAfterScrub) || (scrubSeekInFlight && resumeAfterScrubSeek)
            || (holdingPause && resumeAfterHold)
    }

    /// Returns only after a real player item, decoded poster, and successful
    /// preroll are retained. Concurrent requests share the same in-flight work.
    func prepare(url: URL) async {
        configure(url: url)
        if prepared { return }
        if preparationTask == nil {
            let token = assetRevision
            preparationTask = Task { [weak self] in
                guard let self, let player = self.player, let item = player.currentItem else { return }
                async let durationValue = try? item.asset.load(.duration)
                async let poster = self.decodeFirstFrame(token: token)
                let canPlay = await PlayerItemReadiness.wait(for: item)
                guard !Task.isCancelled, self.assetRevision == token, self.player === player else { return }
                self.ready = canPlay
                if canPlay, !self.isPlaying {
                    self.prerolled = await withCheckedContinuation { continuation in
                        player.preroll(atRate: 1) { continuation.resume(returning: $0) }
                    }
                }
                let duration = await durationValue
                let frame = await poster
                guard !Task.isCancelled, self.assetRevision == token, self.player === player else { return }
                if let seconds = duration?.seconds, seconds.isFinite, seconds > 0 { self.duration = seconds }
                if let frame { self.firstFrame = frame; self.cache(frame, at: 0) }
                self.prepared = canPlay && self.firstFrame != nil && (self.prerolled || self.isPlaying)
                self.preparationTask = nil
                if self.duration > 0 {
                    // Seed across the whole recording, then prioritize live
                    // requests ahead of this bounded background queue.
                    self.warmingPreviews = (1...10).map { self.bucket(self.duration * Double($0) / 11) }
                    self.startPreviewWorker()
                }
            }
        }
        await preparationTask?.value
    }

    private func configure(url: URL) {
        guard sourceURL != url else { return }
        dispose(); sourceURL = url
        let asset = AVURLAsset(url: url)
        let item = AVPlayerItem(asset: asset)
        let newPlayer = AVPlayer(playerItem: item)
        // These are local, bundled/imported files. Prepared items should begin
        // immediately instead of waiting for a network-style stall heuristic.
        newPlayer.automaticallyWaitsToMinimizeStalling = false
        newPlayer.isMuted = true
        player = newPlayer
        let thumbnails = AVAssetImageGenerator(asset: asset)
        thumbnails.appliesPreferredTrackTransform = true
        thumbnails.maximumSize = CGSize(width: 160, height: 220)
        thumbnails.requestedTimeToleranceBefore = CMTime(seconds: 0.06, preferredTimescale: 600)
        thumbnails.requestedTimeToleranceAfter = CMTime(seconds: 0.06, preferredTimescale: 600)
        generator = thumbnails
        let poster = AVAssetImageGenerator(asset: asset)
        poster.appliesPreferredTrackTransform = true
        poster.maximumSize = CGSize(width: 450, height: 800)
        firstFrameGenerator = poster
        statusObserver = item.observe(\.status, options: [.initial, .new]) { [weak self, weak newPlayer] item, _ in
            Task { @MainActor in
                guard let self, self.player === newPlayer else { return }
                self.ready = item.status == .readyToPlay
            }
        }
        observer = newPlayer.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.08, preferredTimescale: 600), queue: .main) { [weak self, weak newPlayer] time in
            MainActor.assumeIsolated {
                guard let self, self.player === newPlayer else { return }
                if !self.scrubbing && !self.scrubSeekInFlight { self.elapsed = max(0, time.seconds.isFinite ? time.seconds : 0) }
                if let seconds = newPlayer?.currentItem?.duration.seconds, seconds.isFinite, seconds > 0 { self.duration = seconds }
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self, weak newPlayer] _ in
            Task { @MainActor in
                guard let self, let newPlayer, self.active, self.isPlaying, !self.scrubbing,
                      !self.holdingPause, self.player === newPlayer else { return }
                let sourceToken = self.assetRevision, playToken = self.playRevision
                await newPlayer.seek(to: .zero)
                guard self.active, self.isPlaying, !self.scrubbing, !self.holdingPause, self.player === newPlayer,
                      self.assetRevision == sourceToken, self.playRevision == playToken else { return }
                newPlayer.playImmediately(atRate: self.boosted ? 2 : 1)
            }
        }
    }

    private func decodeFirstFrame(token: UUID) async -> UIImage? {
        guard let firstFrameGenerator else { return nil }
        guard let result = try? await firstFrameGenerator.image(at: .zero),
              !Task.isCancelled, assetRevision == token else { return nil }
        return UIImage(cgImage: result.image)
    }

    func activate(url: URL, active: Bool, autoplay: Bool, haptics: Bool) async {
        self.haptics = haptics
        guard active else { suspend(); return }
        configure(url: url)
        self.active = true
        if autoplay { play() }
        // This unstructured preparation survives cancellation of a view's
        // activation task and is shared with the pool's adjacent-page warmup.
        await prepare(url: url)
    }

    private func play() {
        guard active, !scrubbing, !scrubSeekInFlight, !holdingPause, let player else { return }
        playRevision = UUID()
        isPlaying = true
        ReelPlaybackCoordinator.claim(self)
        if duration > 0, elapsed >= duration - 0.05 {
            let token = playRevision, source = assetRevision
            player.seek(to: .zero) { [weak self, weak player] _ in
                Task { @MainActor in
                    guard let self, let player, self.active, self.isPlaying, !self.scrubbing, !self.holdingPause,
                          self.player === player, self.playRevision == token, self.assetRevision == source else { return }
                    player.playImmediately(atRate: self.boosted ? 2 : 1)
                }
            }
        } else { player.playImmediately(atRate: boosted ? 2 : 1) }
    }

    func toggle() {
        guard active else { return }
        if scrubbing { resumeAfterScrub.toggle(); return }
        if scrubSeekInFlight { resumeAfterScrubSeek.toggle(); return }
        if holdingPause {
            resumeAfterHold.toggle()
            return
        }
        if isPlaying { pause() } else { play() }
    }

    func pause() {
        playRevision = UUID(); isPlaying = false; boosted = false; scrubSeekInFlight = false
        resumeAfterScrub = false; resumeAfterScrubSeek = false; resumeAfterHold = false
        player?.pause()
        ReelPlaybackCoordinator.relinquish(self)
    }

    func setAudioReady(_ ready: Bool) {
        player?.isMuted = !ready || !active || !isPlaying
    }

    func markDisplayedFrame() { displayedFrame = true }

    func holdCenter(_ holding: Bool) {
        guard holding != holdingPause else { return }
        if holding {
            guard active, !scrubbing else { return }
            let resume = intendsToPlay
            boost(false); resumeAfterHold = resume
            holdingPause = true; playRevision = UUID(); scrubSeekInFlight = false
            resumeAfterScrubSeek = false
            isPlaying = false; player?.pause()
        } else {
            holdingPause = false
            let resume = resumeAfterHold; resumeAfterHold = false
            if resume && active && !scrubbing { play() }
        }
    }

    func boost(_ holding: Bool) {
        guard holding != boosted else { return }
        if holding { guard active, isPlaying, !scrubbing, !scrubSeekInFlight, !holdingPause else { return } }
        boosted = holding
        if isPlaying { player?.rate = holding ? 2 : 1 }
        if haptics { UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: holding ? 0.65 : 0.4) }
    }

    func beginScrub(fraction: Double) {
        guard active, !scrubbing, duration > 0, let player else { return }
        boost(false)
        resumeAfterHold = false; holdingPause = false
        // A second acquisition can arrive before the previous release seek
        // completes. Its paused player still carries the prior playback intent.
        let shouldResume = isPlaying || (scrubSeekInFlight && resumeAfterScrubSeek)
        playRevision = UUID(); resumeAfterScrub = shouldResume
        scrubSeekInFlight = false; resumeAfterScrubSeek = false
        player.pause()
        // Cancel an earlier release/replay seek before retaining this frame.
        // Preview generation uses a separate asset generator, never this player.
        player.currentItem?.cancelPendingSeeks()
        let current = player.currentTime().seconds
        scrubOriginTime = current.isFinite ? max(0, current) : elapsed
        isPlaying = false; scrubbing = true
        updateScrub(fraction: fraction)
    }

    func updateScrub(fraction: Double) {
        guard scrubbing, duration > 0 else { return }
        elapsed = min(duration, max(0, fraction * duration))
        previewTime = elapsed
        // Only the thumb, target time and independent miniature preview move.
        // The paused main player's clock/frame stays at scrubOriginTime.
        let target = bucket(elapsed)
        if let cached = previewCache[target] {
            requestedPreview = nil; preview = cached; decodedPreviewTime = Double(target) * previewInterval
        }
        else {
            // Respond immediately with the nearest completed warm frame while
            // the one serial decoder coalesces directly to the latest target.
            if let nearest = previewCache.keys.min(by: { abs($0 - target) < abs($1 - target) }) {
                preview = previewCache[nearest]; decodedPreviewTime = Double(nearest) * previewInterval
            }
            requestedPreview = target
            startPreviewWorker()
        }
    }

    private func bucket(_ time: Double) -> Int { Int((max(0, time) / previewInterval).rounded()) }

    private func cache(_ image: UIImage, at bucket: Int) {
        previewCache[bucket] = image
        previewOrder.removeAll { $0 == bucket }; previewOrder.append(bucket)
        while previewOrder.count > 48 { previewCache.removeValue(forKey: previewOrder.removeFirst()) }
        cachedPreviewCount = previewCache.count
    }

    private func startPreviewWorker() {
        guard previewWorker == nil, let generator else { return }
        let token = assetRevision
        previewWorker = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled, self.assetRevision == token {
                let target: Int
                if let latest = self.requestedPreview { target = latest; self.requestedPreview = nil }
                else if !self.warmingPreviews.isEmpty { target = self.warmingPreviews.removeFirst() }
                else { break }
                if let cached = self.previewCache[target] {
                    if self.scrubbing, target == self.bucket(self.elapsed) {
                        self.preview = cached; self.decodedPreviewTime = Double(target) * self.previewInterval
                    }
                    continue
                }
                // Never cancel/restart this decode for each finger event. Any
                // intermediate requests are replaced by the latest pending one.
                let result = try? await generator.image(at: CMTime(seconds: Double(target) * self.previewInterval, preferredTimescale: 600))
                guard !Task.isCancelled, self.assetRevision == token else { break }
                if let result {
                    let image = UIImage(cgImage: result.image)
                    self.cache(image, at: target); self.completedPreviewDecodes += 1
                    if self.scrubbing {
                        let current = self.bucket(self.elapsed)
                        if let exact = self.previewCache[current] {
                            self.preview = exact; self.decodedPreviewTime = Double(current) * self.previewInterval
                        } else { self.preview = image; self.decodedPreviewTime = Double(target) * self.previewInterval }
                    }
                }
            }
            if self.assetRevision == token { self.previewWorker = nil }
        }
    }

    func endScrub(cancelled: Bool) {
        guard scrubbing else { return }
        let target = elapsed, resume = resumeAfterScrub
        scrubbing = false; requestedPreview = nil; resumeAfterScrub = false
        guard !cancelled, let player else {
            elapsed = scrubOriginTime
            if active && resume { play() } else { pause() }
            return
        }
        // A release commits one seek. Resume only after its frame is available,
        // and reject completions from a superseded scrub, navigation or source.
        let token = UUID(), source = assetRevision
        playRevision = token; scrubSeekInFlight = true; resumeAfterScrubSeek = resume
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self, weak player] finished in
            Task { @MainActor in
                guard let self, let player, self.player === player, self.assetRevision == source,
                      self.playRevision == token, !self.scrubbing else { return }
                let latestResume = self.resumeAfterScrubSeek
                self.scrubSeekInFlight = false; self.resumeAfterScrubSeek = false
                let current = player.currentTime().seconds
                self.elapsed = current.isFinite ? max(0, current) : target
                if finished && self.active && latestResume { self.play() } else { self.pause() }
            }
        }
    }

    /// A citation supersedes every older scrub/loop seek while keeping the
    /// viewer's latest explicit playback intent. The pooled player is reused.
    func seekToCitation(seconds: Double) {
        guard seconds.isFinite, active, duration > 0, let player else { return }
        let resume = intendsToPlay
        boost(false)
        holdingPause = false; resumeAfterHold = false
        scrubbing = false; resumeAfterScrub = false; requestedPreview = nil
        player.pause()
        player.currentItem?.cancelPendingSeeks()
        let target = min(max(0, seconds), max(0, duration - 0.02))
        let token = UUID(), source = assetRevision
        playRevision = token; scrubSeekInFlight = true; resumeAfterScrubSeek = resume
        elapsed = target; isPlaying = false
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self, weak player] finished in
            Task { @MainActor in
                guard let self, let player, self.player === player, self.assetRevision == source,
                      self.playRevision == token, !self.scrubbing else { return }
                let latestResume = self.resumeAfterScrubSeek
                self.scrubSeekInFlight = false; self.resumeAfterScrubSeek = false
                let current = player.currentTime().seconds
                self.elapsed = current.isFinite ? max(0, current) : target
                if finished && self.active && latestResume { self.play() } else { self.pause() }
            }
        }
    }

    func yieldAudio() {
        boosted = false; resumeAfterHold = false; holdingPause = false
        resumeAfterScrub = false; scrubbing = false; requestedPreview = nil
        pause()
    }

    func suspend() {
        active = false; yieldAudio()
        player?.isMuted = true
    }

    func dispose() {
        assetRevision = UUID(); suspend()
        preparationTask?.cancel(); preparationTask = nil
        previewWorker?.cancel(); previewWorker = nil
        generator?.cancelAllCGImageGeneration(); firstFrameGenerator?.cancelAllCGImageGeneration()
        if let observer { player?.removeTimeObserver(observer) }; observer = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }; endObserver = nil
        statusObserver = nil
        player?.cancelPendingPrerolls(); player?.replaceCurrentItem(with: nil); player = nil
        generator = nil; firstFrameGenerator = nil; sourceURL = nil
        previewCache.removeAll(); previewOrder.removeAll(); warmingPreviews.removeAll(); requestedPreview = nil
        firstFrame = nil; preview = nil; decodedPreviewTime = nil; ready = false; prepared = false; prerolled = false; displayedFrame = false
        elapsed = 0; duration = 0; scrubOriginTime = 0; scrubSeekInFlight = false
        cachedPreviewCount = 0; completedPreviewDecodes = 0
    }

    static func time(_ seconds: Double) -> String {
        let safe = seconds.isFinite ? max(0, Int(seconds)) : 0
        return String(format: "%d:%02d", safe / 60, safe % 60)
    }
}

/// One playback lease is prepared ahead of page switches. A switch never waits
/// for audio-session reconfiguration, and warm players remain muted until focus.
@MainActor enum ReelPlaybackCoordinator {
    static weak var current: ReelPlayback?
    private static var lease: UUID?
    private static var leaseTask: Task<Void, Never>?
    private static var leaseRevision = UUID()
    private static var feedSession = false

    static func beginFeedSession() { feedSession = true; warmAudio() }
    static func endFeedSession() {
        feedSession = false
        if current?.managedByPool == true { current?.suspend() }
        if current == nil { releaseAudio() }
    }
    static func claim(_ playback: ReelPlayback) {
        let previous = current; current = playback
        if previous !== playback { previous?.yieldAudio() }
        playback.setAudioReady(lease != nil)
        warmAudio()
    }
    static func relinquish(_ playback: ReelPlayback) {
        guard current === playback else { return }
        current = nil
        if !feedSession { releaseAudio() }
    }
    private static func warmAudio() {
        guard lease == nil, leaseTask == nil else { return }
        let token = leaseRevision
        leaseTask = Task {
            let acquired = try? await CaptureAudioSession.shared.acquire(recording: false)
            guard leaseRevision == token, feedSession || current != nil else {
                if let acquired { CaptureAudioSession.shared.release(acquired) }; return
            }
            lease = acquired; leaseTask = nil
            current?.setAudioReady(acquired != nil)
        }
    }
    private static func releaseAudio() {
        leaseRevision = UUID(); leaseTask?.cancel(); leaseTask = nil
        if let lease { CaptureAudioSession.shared.release(lease) }; lease = nil
    }
}

@MainActor private final class PlayerItemReadiness {
    private var observation: NSKeyValueObservation?
    private var continuation: CheckedContinuation<Bool, Never>?
    private var timeout: Task<Void, Never>?
    static func wait(for item: AVPlayerItem) async -> Bool {
        let waiter = PlayerItemReadiness()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                waiter.continuation = continuation
                waiter.observation = item.observe(\.status, options: [.initial, .new]) { item, _ in
                    Task { @MainActor in
                        if item.status != .unknown { waiter.finish(item.status == .readyToPlay) }
                    }
                }
                waiter.timeout = Task { try? await Task.sleep(for: .seconds(5)); waiter.finish(false) }
            }
        } onCancel: { Task { @MainActor in waiter.finish(false) } }
    }
    private func finish(_ result: Bool) {
        guard let continuation else { return }
        self.continuation = nil; observation = nil; timeout?.cancel(); timeout = nil
        continuation.resume(returning: result)
    }
}
