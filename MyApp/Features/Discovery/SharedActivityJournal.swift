import Foundation
import Observation

@MainActor @Observable final class SharedActivityJournal {
    struct Visit: Codable, Identifiable {
        let id: String
        let pair: String
        let planID: String
        let date: Date
        var isDemo: Bool = false
    }
    private var visits: [Visit] = []
    private let url: URL
    var errorMessage: String?
    init(url: URL) {
        self.url = url
        if let data = try? Data(contentsOf: url), let saved = try? AppStore.decoder().decode([Visit].self, from: data) { visits = saved }
    }
    #if DEBUG
    func resetPreview() {
        try? FileManager.default.removeItem(at: url)
        visits = []; errorMessage = nil
    }
    #endif
    private func pair(_ owner: String, _ person: String) -> String { [owner, person].sorted().joined(separator: "|") }
    private func seed(_ owner: String, _ person: String) -> Int { pair(owner, person).utf8.reduce(0) { $0 + Int($1) } % TorontoAdventure.all.count }
    func past(owner: String, person: String) -> [Visit] {
        let key = pair(owner, person), index = seed(owner, person)
        let calendar = JournalCalendar.calendar
        let anchor = calendar.date(from: DateComponents(year: 2026, month: 12, day: 6))!
        let demo = [1, 4].enumerated().map { offset, step in
            Visit(id: "demo-\(key)-\(step)", pair: key, planID: TorontoAdventure.all[(index + step) % TorontoAdventure.all.count].id,
                  date: calendar.date(byAdding: .day, value: offset == 0 ? -3 : -10, to: anchor)!, isDemo: true)
        }
        return (visits.filter { $0.pair == key } + demo).sorted { $0.date > $1.date }
    }
    func next(owner: String, person: String) -> [TorontoAdventure] {
        let index = seed(owner, person)
        let completed = Set(past(owner: owner, person: person).map(\.planID))
        return [0, 3, 6].map { TorontoAdventure.all[(index + $0) % TorontoAdventure.all.count] }.filter { !completed.contains($0.id) }
    }
    @discardableResult func markDone(_ plan: TorontoAdventure, owner: String, person: String) -> Bool {
        let key = pair(owner, person)
        guard !past(owner: owner, person: person).contains(where: { $0.planID == plan.id }) else { return true }
        let updated = visits + [Visit(id: UUID().uuidString, pair: key, planID: plan.id, date: Date())]
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(updated).write(to: url, options: .atomic)
            visits = updated; errorMessage = nil; return true
        } catch { errorMessage = "Couldn't save this activity. Try again."; return false }
    }
}
