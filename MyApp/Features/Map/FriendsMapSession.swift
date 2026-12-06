import CoreLocation
import MapboxMaps
import Observation

@MainActor @Observable final class FriendsMapSession {
    var viewport: Viewport = .camera(center: SampleFriendLocations.center, zoom: 12.8, bearing: 0, pitch: 0)
    var zoomBucket = 13.0
    var selectedID: String?
    var filterID: String?
    var initialized = false
    @ObservationIgnored var center = SampleFriendLocations.center
    @ObservationIgnored var zoom: CGFloat = 12.8
    func remember() { viewport = .camera(center: center, zoom: zoom, bearing: 0, pitch: 0) }
}

struct FriendMapGroup: Identifiable {
    let pins: [SampleMapPin]
    var id: String { pins.map(\.id).sorted().joined(separator: ":") }
    var coordinate: CLLocationCoordinate2D {
        .init(latitude: pins.map(\.latitude).reduce(0,+)/Double(pins.count),
              longitude: atan2(pins.map { sin($0.longitude * .pi / 180) }.reduce(0,+), pins.map { cos($0.longitude * .pi / 180) }.reduce(0,+)) * 180 / .pi)
    }
}

enum FriendMapClustering {
    /// Web-Mercator screen distance, for the map's fixed zero-bearing/flat camera.
    static func groups(_ pins: [SampleMapPin], zoom: Double, selected: String?) -> [FriendMapGroup] {
        let world = 512 * pow(2, min(20, max(0, zoom)))
        func point(_ p: SampleMapPin) -> CGPoint {
            let lat = min(85, max(-85, p.latitude)) * .pi / 180
            return CGPoint(x: (p.longitude+180)/360*world,
                           y: (1-log(tan(lat)+1/cos(lat)) / .pi)/2*world)
        }
        var groups: [[SampleMapPin]] = []
        for pin in pins.sorted(by: { $0.id < $1.id }) {
            if pin.id == selected { groups.append([pin]); continue }
            let position = point(pin)
            let matches = groups.indices.filter { index in
                !groups[index].contains(where: { $0.id == selected }) && groups[index].contains { other in
                    let q = point(other)
                    let dx = min(abs(q.x-position.x), world-abs(q.x-position.x))
                    return hypot(dx, q.y-position.y) < 66
                }
            }
            if let first = matches.first {
                var combined = groups[first] + [pin]
                for index in matches.dropFirst().reversed() { combined += groups.remove(at: index) }
                groups[first] = combined
            } else { groups.append([pin]) }
        }
        return groups.map { FriendMapGroup(pins: $0) }
    }
}
