import AVFoundation
import Foundation
import Observation

/// Retains completed media preparation, not just asset metadata: the same
/// AVPlayer, player item, decoded poster, preroll and previews survive paging.
@MainActor @Observable
final class ReelPlaybackPool {
    static let capacity = 4
    private(set) var retainedURLs: [URL] = []
    @ObservationIgnored private var entries: [URL: ReelPlayback] = [:]
    @ObservationIgnored private var windowRevision = UUID()

    var preparedPlayerCount: Int { entries.values.filter { $0.player != nil }.count }

    func playback(for url: URL) -> ReelPlayback {
        if let existing = entries[url] { return existing }
        let playback = ReelPlayback(managedByPool: true)
        entries[url] = playback
        return playback
    }

    func updateWindow(orderedURLs: [URL], focused: URL?) async {
        let unique = orderedURLs.reduce(into: [URL]()) { if !$0.contains($1) { $0.append($1) } }
        guard !unique.isEmpty else { clear(); return }
        let index = focused.flatMap { unique.firstIndex(of: $0) } ?? 0
        let low = max(0, index - 1), high = min(unique.count - 1, index + 2)
        let retained = Array(unique[low...high])
        retainedURLs = retained
        let token = UUID(); windowRevision = token
        for url in Array(entries.keys) where !retained.contains(url) { entries.removeValue(forKey: url)?.dispose() }
        let priority = [index, index + 1, index + 2, index - 1].filter { unique.indices.contains($0) }.map { unique[$0] }
        // Two decoders at a time bound first-frame/preroll work on older phones.
        for start in stride(from: 0, to: priority.count, by: 2) {
            guard windowRevision == token, !Task.isCancelled else { return }
            let batch = priority[start..<min(start + 2, priority.count)].map { ($0, playback(for: $0)) }
            await withTaskGroup(of: Void.self) { group in
                for (url, playback) in batch { group.addTask { @MainActor in await playback.prepare(url: url) } }
            }
        }
    }

    func beginSession() { ReelPlaybackCoordinator.beginFeedSession() }
    func suspendAll() {
        for playback in entries.values { playback.suspend() }
        ReelPlaybackCoordinator.endFeedSession()
    }
    func clear() {
        windowRevision = UUID()
        for playback in entries.values { playback.dispose() }
        entries.removeAll(); retainedURLs = []
    }
}
