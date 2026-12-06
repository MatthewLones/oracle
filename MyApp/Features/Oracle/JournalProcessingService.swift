import AVFoundation
import Foundation

enum JournalProcessingError: LocalizedError {
    case sourceMissing, unavailable, invalidCitations
    var errorDescription: String? {
        switch self {
        case .sourceMissing: "The source recording is no longer available."
        case .unavailable: "Connect your Mac to finish this journal entry."
        case .invalidCitations: "This entry needs another pass to link its sources."
        }
    }
}

struct JournalProcessingService {
    let endpoint: OracleBackendEndpoint
    private struct TranscriptResponse: Decodable { let segments: [JournalTranscriptSegment] }
    private struct SummaryResponse: Decodable {
        struct Bullet: Decodable { let text: String; let segmentIDs: [String] }
        let bullets: [Bullet]
    }
    private func request(_ route: String) -> URLRequest {
        var request = URLRequest(url: endpoint.health.deletingLastPathComponent().appending(path: "journal/\(route)"))
        request.httpMethod = "POST"; request.timeoutInterval = 90
        request.setValue("Bearer \(endpoint.token)", forHTTPHeaderField: "Authorization")
        return request
    }
    @MainActor func transcribe(_ url: URL) async throws -> [JournalTranscriptSegment] {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0 else { return [] }
        var segments: [JournalTranscriptSegment] = []
        var offset = 0.0
        while offset < duration {
            try Task.checkCancellation()
            guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else { throw JournalProcessingError.sourceMissing }
            let length = min(240, duration - offset)
            export.timeRange = CMTimeRange(start: CMTime(seconds: offset, preferredTimescale: 600), duration: CMTime(seconds: length, preferredTimescale: 600))
            let temporary = FileManager.default.temporaryDirectory.appending(path: "journal-\(UUID().uuidString).m4a")
            defer { try? FileManager.default.removeItem(at: temporary) }
            try await export.export(to: temporary, as: .m4a)
            let size = (try temporary.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0
            guard size > 0, size <= 24 * 1024 * 1024 else { throw JournalProcessingError.unavailable }
            var upload = request("transcribe"); upload.setValue("audio/mp4", forHTTPHeaderField: "Content-Type")
            let (data, response) = try await URLSession.shared.upload(for: upload, fromFile: temporary)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw JournalProcessingError.unavailable }
            let result = try JSONDecoder().decode(TranscriptResponse.self, from: data)
            for segment in result.segments {
                guard segment.start.isFinite, segment.end.isFinite, segment.start >= 0, segment.end >= segment.start,
                      segment.start <= length, !segment.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                segments.append(JournalTranscriptSegment(id: "\(Int(offset * 1000))-\(segment.id)", start: offset + segment.start,
                    end: min(duration, offset + segment.end), text: segment.text))
            }
            offset += length
        }
        return segments
    }
    func summarize(_ segments: [JournalTranscriptSegment], postID: String) async throws -> [SummaryBullet] {
        guard !segments.isEmpty else { return [] }
        var request = request("summarize")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["segments": segments])
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw JournalProcessingError.unavailable }
        let summary = try JSONDecoder().decode(SummaryResponse.self, from: data)
        let known = Dictionary(segments.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return try summary.bullets.enumerated().map { index, bullet in
            let citations = bullet.segmentIDs.compactMap { known[$0] }
            guard !bullet.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !citations.isEmpty, citations.count == bullet.segmentIDs.count, let time = citations.map(\.start).min() else { throw JournalProcessingError.invalidCitations }
            return SummaryBullet(id: "\(postID)-journal-\(index)", text: bullet.text, reference: SourceReference(postID: postID, seconds: time))
        }
    }
}
