import Foundation

/// Prepared from the supplied recordings using local transcription and review.
/// New recordings intentionally return no canned summary.
enum SampleSummaryCatalog {
    private struct Entry: Decodable { let text: String; let seconds: Double }
    private static let catalog: [String: [Entry]] = {
        guard let url = Bundle.main.url(forResource: "Summaries", withExtension: "json", subdirectory: "Media"),
              let data = try? Data(contentsOf: url),
              let entries = try? JSONDecoder().decode([String: [Entry]].self, from: data) else { return [:] }
        return entries
    }()
    static func bullets(for post: JournalPhoto) -> [SummaryBullet] {
        (catalog[post.filename] ?? []).enumerated().map { index, entry in
            SummaryBullet(id: "\(post.id)-highlight-\(index)", text: entry.text,
                          reference: SourceReference(postID: post.id, seconds: entry.seconds))
        }
    }
}
