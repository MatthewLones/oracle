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

/// A deliberately illustrated Toronto map, with a fixed real venue coordinate.
/// No native map controls, geocoding delay or third-party requests in the card.
struct TorontoPlanMap: View {
    let adventure: TorontoAdventure
    var compact = false
    private var point: CGPoint {
        let coordinates: [String: (Double, Double)] = [
            "ago": (43.6536, -79.3925), "balzacs": (43.6508, -79.3597), "brickworks": (43.6840, -79.3652),
            "pai": (43.6479, -79.3887), "snakes": (43.6655, -79.4096), "rom": (43.6677, -79.3948),
            "tiff": (43.6467, -79.3900), "allan": (43.6617, -79.3748), "riverdale": (43.6709, -79.3542), "drom": (43.6480, -79.4045)]
        let c = coordinates[adventure.id] ?? (43.6532, -79.3832)
        return CGPoint(x: (c.1 + 79.435) / 0.10, y: (43.700 - c.0) / 0.075)
    }
    var body: some View {
        GeometryReader { geometry in
            let pin = CGPoint(x: point.x * geometry.size.width, y: point.y * geometry.size.height)
            ZStack {
                Canvas { context, size in
                    context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.92, green: 0.92, blue: 0.85)))
                    // Lake Ontario and the Don Valley give this little atlas its geography.
                    var lake = Path(); lake.move(to: CGPoint(x: 0, y: size.height * 0.91))
                    lake.addLine(to: CGPoint(x: size.width, y: size.height * 0.76)); lake.addLine(to: CGPoint(x: size.width, y: size.height)); lake.addLine(to: CGPoint(x: 0, y: size.height)); lake.closeSubpath()
                    context.fill(lake, with: .color(Color(red: 0.69, green: 0.81, blue: 0.8)))
                    var valley = Path(); valley.move(to: CGPoint(x: size.width * 0.76, y: 0)); valley.addCurve(to: CGPoint(x: size.width * 0.81, y: size.height * 0.79), control1: CGPoint(x: size.width * 0.58, y: size.height * 0.4), control2: CGPoint(x: size.width * 0.88, y: size.height * 0.5))
                    context.stroke(valley, with: .color(Color(red: 0.73, green: 0.79, blue: 0.64)), style: StrokeStyle(lineWidth: 19, lineCap: .round))
                    for index in 0..<14 {
                        let x = CGFloat(index) * size.width / 12 - size.width * 0.08
                        var street = Path(); street.move(to: CGPoint(x: x, y: 0)); street.addLine(to: CGPoint(x: x + size.width * 0.14, y: size.height * 0.89))
                        context.stroke(street, with: .color(.white.opacity(0.78)), lineWidth: index.isMultiple(of: 3) ? 4 : 1.5)
                    }
                    for index in 0..<10 {
                        let y = CGFloat(index) * size.height / 10
                        var street = Path(); street.move(to: CGPoint(x: 0, y: y)); street.addLine(to: CGPoint(x: size.width, y: y - size.height * 0.1))
                        context.stroke(street, with: .color(.white.opacity(0.9)), lineWidth: index.isMultiple(of: 3) ? 4 : 1.5)
                    }
                    if !compact {
                        for (label, y) in [("BLOOR", 0.43), ("QUEEN", 0.67), ("KING", 0.74)] {
                            context.draw(Text(label).font(.system(size: 7, weight: .semibold)).tracking(1.4).foregroundStyle(DiscoveryStyle.ink.opacity(0.44)), at: CGPoint(x: size.width * 0.22, y: size.height * y))
                        }
                    }
                }
                Circle().fill(DiscoveryStyle.forest.opacity(0.12)).frame(width: 58, height: 58).position(pin)
                Image(systemName: adventure.symbol).font(.system(size: compact ? 14 : 19))
                    .foregroundStyle(.white).frame(width: compact ? 30 : 40, height: compact ? 30 : 40)
                    .background(DiscoveryStyle.forest, in: Circle()).overlay(Circle().stroke(.white, lineWidth: 3))
                    .shadow(color: .black.opacity(0.19), radius: 5, y: 3).position(pin)
                if !compact {
                    Text("TORONTO").font(.system(size: 9, weight: .semibold)).tracking(2.8)
                        .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }.clipped()
        }.accessibilityLabel("Illustrated Toronto map: \(adventure.venue), \(adventure.area)")
    }
}

struct TorontoActivityAttachmentView: View {
    let adventure: TorontoAdventure
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TorontoPlanMap(adventure: adventure, compact: true).frame(height: 90).clipShape(RoundedRectangle(cornerRadius: 12))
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
