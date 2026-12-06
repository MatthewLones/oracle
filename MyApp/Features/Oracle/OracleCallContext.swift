import Foundation

struct OracleCallContext: Encodable {
    struct Answer: Encodable {
        let question: String
        let answer: String
    }
    struct DemoSection: Encodable {
        let topic: String
        let text: String
    }
    let name: String
    let username: String
    let recentAnswers: [Answer]
    let recentNotes: [String]
    let demoPortrait: [DemoSection]
    let importedContext: [IntegrationItem]

    @MainActor static func make(store: AppStore) -> Self {
        let owner = store.me.id
        let answers = store.reflections.snapshot(for: owner).textAnswers.sorted { $0.date > $1.date }.prefix(5)
        let validIDs = Set(store.photos(for: owner).map(\.id))
        let notes = store.journal.recordings.values.filter { $0.ownerID == owner && validIDs.contains($0.id) && $0.status == .ready }
            .sorted { $0.date > $1.date }.prefix(3).flatMap { $0.bullets.map(\.text) }
        return Self(name: store.me.name, username: store.me.username,
            recentAnswers: answers.map { Answer(question: $0.questionText, answer: String($0.text.prefix(1200))) },
            recentNotes: Array(notes.prefix(8)).map { String($0.prefix(500)) },
            demoPortrait: OraclePortrait.sections(owner).map { DemoSection(topic: $0.title, text: String($0.text.prefix(1800))) },
            importedContext: store.integrations.callContext(ownerID: owner))
    }
    var payload: [String: Any] {
        guard let data = try? JSONEncoder().encode(self), let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return object
    }
}
