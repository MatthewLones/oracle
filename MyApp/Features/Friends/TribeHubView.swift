import SwiftUI

struct TribeHubView: View {
    var mapSession: FriendsMapSession
    var mapLocations: MapLocationStore
    private enum Destination: String, CaseIterable { case map = "Map", events = "Events", tribes = "Tribes" }
    @State private var destination: Destination = .map
    @Environment(AppStore.self) private var store
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ForEach(Destination.allCases, id: \.self) { item in
                    Button { destination = item } label: {
                        Text(item.rawValue).font(.system(size: 14, weight: .semibold))
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                            .foregroundStyle(destination == item ? JournalStyle.background : Color.primary)
                            .background(destination == item ? Color.primary : JournalStyle.surface, in: Capsule())
                    }.buttonStyle(.plain).accessibilityAddTraits(destination == item ? .isSelected : [])
                        .accessibilityIdentifier("tribe.section.\(item.rawValue.lowercased())")
                }
            }.padding(.horizontal, 16).padding(.bottom, 12)
            Group {
                switch destination {
                case .map: FriendsMapView(locations: mapLocations, session: mapSession)
                case .events: EventsView()
                case .tribes: FriendsView(showsHeading: false)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }.sensoryFeedback(.selection, trigger: destination) { _, _ in store.state.hapticsEnabled }
    }
}
