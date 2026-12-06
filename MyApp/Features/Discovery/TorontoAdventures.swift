import SwiftUI

/// Curated demo plans. Venue links are official; no availability or booking is implied.
struct TorontoAdventure: Identifiable, Codable, Hashable {
    let id: String
    let title: String
    let venue: String
    let area: String
    let symbol: String
    let detail: String
    let website: String
    var url: URL { URL(string: website)! }
    var mapURL: URL {
        var parts = URLComponents(string: "https://www.google.com/maps/search/")!
        parts.queryItems = [URLQueryItem(name: "api", value: "1"), URLQueryItem(name: "query", value: "\(venue), Toronto, Ontario")]
        return parts.url!
    }
    static let all: [Self] = [
        .init(id: "ago", title: "An afternoon at the gallery", venue: "Art Gallery of Ontario", area: "Grange Park", symbol: "paintpalette", detail: "Pick a favourite work, then compare notes over coffee.", website: "https://ago.ca/visit/hours-location-admission"),
        .init(id: "balzacs", title: "Coffee and a Distillery wander", venue: "Balzac’s Distillery District", area: "Distillery District", symbol: "cup.and.saucer", detail: "A coffee, the cobbled lanes, and time for a proper conversation.", website: "https://balzacs.com/pages/distillery-district"),
        .init(id: "brickworks", title: "A market and ravine morning", venue: "Evergreen Brick Works", area: "Don Valley", symbol: "leaf", detail: "Browse the market and explore the paths around the old brick works.", website: "https://www.evergreen.ca/evergreen-brick-works/"),
        .init(id: "pai", title: "Share a Thai dinner", venue: "PAI Downtown", area: "18 Duncan Street", symbol: "fork.knife", detail: "Order a few Northern Thai dishes to share and take your time.", website: "https://www.paitoronto.com/"),
        .init(id: "snakes", title: "A friendly board-game rivalry", venue: "Snakes & Lattes Annex", area: "600 Bloor Street West", symbol: "dice", detail: "Pick something neither of you has played and learn it together.", website: "https://www.snakesandlattes.com/annex"),
        .init(id: "rom", title: "Get curious at the ROM", venue: "Royal Ontario Museum", area: "Bloor & Queen’s Park", symbol: "building.columns", detail: "Choose a gallery each and show the other what catches your eye.", website: "https://www.rom.on.ca/visit"),
        .init(id: "tiff", title: "A film and a long debrief", venue: "TIFF Lightbox", area: "350 King Street West", symbol: "film", detail: "Choose a screening together, then trade your takes afterwards.", website: "https://www.tiff.net/visit"),
        .init(id: "allan", title: "A greenhouse escape", venue: "Allan Gardens Conservatory", area: "Garden District", symbol: "tree", detail: "A slower wander among the plants, right in the middle of the city.", website: "https://www.toronto.ca/explore-enjoy/parks-recreation/places-spaces/beaches-gardens-attractions/gardens-and-horticulture/conservatories/allan-gardens-conservatory/"),
        .init(id: "riverdale", title: "A skyline walk", venue: "Riverdale Park East", area: "550 Broadview Avenue", symbol: "sun.horizon", detail: "Walk the park together and find a spot to take in the skyline.", website: "https://www.toronto.ca/wp-content/uploads/2021/09/8e97-EastYorkFINAL-web-AODA.pdf#page=20"),
        .init(id: "drom", title: "Find a new favourite live act", venue: "Drom Taberna", area: "Queen West", symbol: "music.note", detail: "Choose a show from the live programme and make an evening of it.", website: "https://www.dromtaberna.com/")
    ]
    static func plans(for personID: String) -> [Self] {
        let index = profileIDs.firstIndex(of: personID) ?? personID.utf8.reduce(0) { $0 + Int($1) } % all.count
        return [all[index % all.count], all[(index + 3) % all.count], all[(index + 6) % all.count]]
    }
    static let profileIDs = ["evan", "matt", "sophie", "talia", "tristan", "jiv", "liam", "justin", "brett", "juan"]
    static func personID(seed: Int, excluding ownerID: String? = nil) -> String {
        let people = profileIDs.filter { $0 != ownerID }
        return people[abs(seed) % people.count]
    }
    static func summary(for personID: String) -> String {
        OraclePortrait.summary(personID)
    }
}

struct TorontoActivityAttachmentView: View {
    let adventure: TorontoAdventure
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TorontoPlanMap(adventure: adventure, compact: true).frame(height: 90).clipShape(RoundedRectangle(cornerRadius: 12))
            TorontoMapCredit()
            Text(adventure.title).font(JournalStyle.heading(22)).tracking(-0.4)
            Text(adventure.venue).font(.system(size: 12, weight: .medium))
            Text(adventure.area).font(.system(size: 11)).foregroundStyle(.secondary)
        }.padding(12).frame(maxWidth: 270, alignment: .leading)
            .background(JournalStyle.surface, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(JournalStyle.line, lineWidth: 0.7))
    }
}

struct TorontoAdventureView: View {
    let adventure: TorontoAdventure
    let onMessage: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TorontoPlanMap(adventure: adventure).frame(height: 180).clipShape(RoundedRectangle(cornerRadius: 18))
            TorontoMapCredit()
            Text(adventure.title).font(JournalStyle.heading(27)).tracking(-0.6)
            VStack(alignment: .leading, spacing: 6) {
                Text(adventure.venue).font(.system(size: 15, weight: .semibold))
                Text(adventure.area).font(.system(size: 12)).foregroundStyle(.secondary)
                Text(adventure.detail).font(.system(size: 14)).lineSpacing(4).padding(.top, 5)
            }
            HStack(spacing: 22) {
                Link(destination: adventure.mapURL) { Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond") }
                Link(destination: adventure.url) { Label("Details", systemImage: "arrow.up.right") }
                Spacer()
                Button(action: onMessage) { Image(systemName: "bubble.left").frame(width: 44, height: 40) }
                    .buttonStyle(.plain).accessibilityLabel("Plan \(adventure.title) in chat").accessibilityIdentifier("discovery.activity.chat.\(adventure.id)")
            }.font(.system(size: 13, weight: .medium)).foregroundStyle(DiscoveryStyle.forest)
        }.padding(20).background(JournalStyle.surface, in: RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(JournalStyle.line, lineWidth: 0.7))
    }
}
