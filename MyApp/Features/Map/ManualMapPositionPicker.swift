import MapboxMaps
import SwiftUI

struct ManualMapPositionPicker: View {
    let initial: SavedMapPosition
    let onSave: (SavedMapPosition) -> Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var viewport: Viewport = .camera(center: SampleFriendLocations.center, zoom: 14)
    @State private var center = SampleFriendLocations.center
    @State private var label = "My chosen spot"
    @State private var failure = false
    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text("Move the map until the pin marks your spot.").font(.subheadline).foregroundStyle(.secondary)
                    .padding(.horizontal, 20).multilineTextAlignment(.center)
                MapboxMaps.Map(viewport: $viewport)
                    .mapStyle(MapboxMaps.MapStyle(json: FriendMapStyle.json(dark: colorScheme == .dark)))
                    .gestureOptions(GestureOptions(rotateEnabled: false, pitchEnabled: false))
                    .onCameraChanged { center = $0.cameraState.center }
                    .overlay { Image(systemName: "mappin.circle.fill").font(.system(size: 42)).foregroundStyle(.green, .white).offset(y: -20).shadow(radius: 4).allowsHitTesting(false) }
                    .clipShape(RoundedRectangle(cornerRadius: 22)).padding(.horizontal, 16)
                    .accessibilityIdentifier("map.manual.canvas")
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Name this spot", text: $label).textFieldStyle(.roundedBorder).accessibilityIdentifier("map.manual.name")
                    HStack {
                        Button("Kingston") { move(to: SampleFriendLocations.center) }
                        Button("Toronto") { move(to: .init(latitude: 43.6532, longitude: -79.3832)) }
                        Spacer()
                    }.font(.footnote).buttonStyle(.bordered)
                    Text(String(format: "%.4f, %.4f · A manually chosen place, not live tracking", center.latitude, center.longitude))
                        .font(.caption).foregroundStyle(.secondary)
                    if failure { Text("Couldn't save this choice. Your previous spot is unchanged.").font(.caption).foregroundStyle(.red) }
                    Button {
                        let clean = label.trimmingCharacters(in: .whitespacesAndNewlines)
                        let choice = SavedMapPosition(latitude: center.latitude, longitude: center.longitude,
                            label: clean.isEmpty ? "My chosen spot" : String(clean.prefix(80)), updatedAt: Date())
                        if onSave(choice) { dismiss() } else { failure = true }
                    } label: {
                        Text("Use this spot").font(.body.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 50)
                            .background(Color.primary, in: RoundedRectangle(cornerRadius: 16)).foregroundStyle(JournalStyle.background)
                    }.buttonStyle(.plain).accessibilityIdentifier("map.manual.save")
                }.padding(.horizontal, 20).padding(.bottom, 16)
            }.padding(.top, 10).background(JournalStyle.background)
                .navigationTitle("Choose a spot").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } } }
        }.onAppear { center = initial.coordinate; label = initial.label; move(to: initial.coordinate) }
    }
    private func move(to coordinate: CLLocationCoordinate2D) {
        center = coordinate; viewport = .camera(center: coordinate, zoom: 14, bearing: 0, pitch: 0)
    }
}
