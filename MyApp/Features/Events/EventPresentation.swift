import Foundation

enum EventSection: String, CaseIterable, Identifiable {
    case available = "Available", going = "Going", past = "Past"
    var id: String { rawValue }

    func events(from events: [TribeEvent], viewerID: String, now: Date) -> [TribeEvent] {
        events.filter { event in
            guard event.audience.permits(ownerID: event.hostID, viewerID: viewerID) else { return false }
            let ended = (event.endDate ?? event.startDate) < now
            switch self {
            case .available: return !ended
            case .going: return !ended && event.goingIDs.contains(viewerID)
            case .past: return ended && event.goingIDs.contains(viewerID)
            }
        }.sorted { self == .past ? $0.startDate > $1.startDate : $0.startDate < $1.startDate }
    }
}

enum EventPresentation {
    static func dateLine(_ event: TribeEvent) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE, MMM d · h:mm a"
        formatter.timeZone = TimeZone(identifier: event.timeZoneID) ?? .current
        let zone = event.timeZoneID == TimeZone.current.identifier ? "" : " · \(formatter.timeZone.abbreviation(for: event.startDate) ?? event.timeZoneID)"
        return formatter.string(from: event.startDate) + zone
    }

    static func timeRange(_ event: TribeEvent) -> String {
        guard let end = event.endDate else { return dateLine(event) }
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.timeZone = TimeZone(identifier: event.timeZoneID) ?? .current
        return dateLine(event) + " – " + formatter.string(from: end)
    }

    static func isDemo(_ event: TribeEvent) -> Bool { event.integrationReferences["provenance"] == "local-demo" }

    /// A data boundary for a future Muse/Dots connector. No action is executed
    /// and no account token or payment instruction is embedded in an event.
    static func agentPayload(_ event: TribeEvent) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(event)
    }
}

extension AppStore {
    /// The demo is an additive local catalog. Its marker is written with the
    /// events so a relaunch never recreates a dismissed/modified sample.
    @discardableResult
    func seedDemoEventsIfNeeded() -> Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--no-demo-events") { return true }
        #endif
        let marker = "tribe-events-demo-v1"
        guard !state.tribe.seededCatalogs.contains(marker) else { return true }
        let calendar = JournalCalendar.calendar
        let now = displayDate
        let nextDay = calendar.date(byAdding: .day, value: 1, to: now) ?? now.addingTimeInterval(86_400)
        let tomorrow = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: nextDay) ?? nextDay
        let futureDay = calendar.date(byAdding: .day, value: 3, to: now) ?? now.addingTimeInterval(259_200)
        let nextWeek = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: futureDay) ?? futureDay
        let pastDay = calendar.date(byAdding: .day, value: -6, to: now) ?? now.addingTimeInterval(-518_400)
        let lastWeek = calendar.date(bySettingHour: 14, minute: 0, second: 0, of: pastDay) ?? pastDay
        let ids = Set(friends.map(\.id)).union([me.id])
        let firstHost = friends.first?.id ?? me.id
        let secondHost = friends.dropFirst().first?.id ?? me.id
        let audience = PublicationAudience(recipientIDs: ids)
        let samples = [
            TribeEvent(id: "tribe-event-demo-lakeside", hostID: firstHost, title: "A walk, then a warm drink",
                details: "An easy walk by the water, with time to catch up afterward. Bring a warm layer and a story from your week.",
                placeName: "Waterfront meeting point · sample location", startDate: tomorrow,
                endDate: tomorrow.addingTimeInterval(5400), audience: audience,
                goingIDs: Set([firstHost, secondHost]), integrationReferences: ["provenance": "local-demo"]),
            TribeEvent(id: "tribe-event-demo-supper", hostID: me.id, title: "A little supper club",
                details: "Cook something simple together. Everyone brings one ingredient and one recommendation: a book, a song, or a place worth visiting.",
                placeName: "Choose a kitchen together", startDate: nextWeek,
                endDate: nextWeek.addingTimeInterval(7200), audience: audience,
                goingIDs: Set([me.id, firstHost]), integrationReferences: ["provenance": "local-demo"]),
            TribeEvent(id: "tribe-event-demo-coffee", hostID: secondHost, title: "Sunday coffee & a catch-up",
                details: "A sample memory of a slow afternoon together. Posts tagged to an event appear here, with their own audience respected.",
                placeName: "A favorite café · sample event", startDate: lastWeek,
                endDate: lastWeek.addingTimeInterval(3600), audience: audience,
                goingIDs: Set([me.id, firstHost, secondHost]), integrationReferences: ["provenance": "local-demo"])
        ]
        var candidate = state
        for event in samples where !candidate.tribe.events.contains(where: { $0.id == event.id }) {
            candidate.tribe.events.append(event)
        }
        candidate.tribe.seededCatalogs.insert(marker)
        return commitState(candidate)
    }
}
