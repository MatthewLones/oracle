import MapKit
import MapboxMaps
import SwiftUI

struct FriendsMapView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var locations: MapLocationStore
    @State private var session: FriendsMapSession
    @State private var profile: Person?
    @State private var visible = false
    @State private var choosingSpot = false
    @State private var feedback = 0
    @State private var loadError: String?
    @State private var loaded = false
    @State private var scrubStart: CGFloat?

    init(locations: MapLocationStore? = nil, session: FriendsMapSession? = nil) {
        _locations = State(initialValue: locations ?? MapLocationStore())
        _session = State(initialValue: session ?? FriendsMapSession())
    }
    private var pins: [SampleMapPin] {
        let ids = session.filterID.flatMap { filter in store.tribes.circles.first(where: { $0.id == filter })?.memberIDs }
        return SampleFriendLocations.pins(personIDs: ids ?? store.friends.map(\.id))
    }
    private var selected: Person? { session.selectedID.flatMap { store.person($0) } }

    var body: some View {
        @Bindable var session = session
        ZStack(alignment: .bottom) {
            if FriendMapStyle.hasToken { vectorMap }
            else {
                ContentUnavailableView("Map is getting ready", systemImage: "map", description: Text("Your friends will appear here when the map connection is configured."))
            }
            VStack {
                HStack {
                    Menu {
                        Button("All friends") { session.filterID = nil }
                        ForEach(store.tribes.circles) { tribe in Button(tribe.name) { session.filterID = tribe.id } }
                    } label: {
                        Label(session.filterID.flatMap { id in store.tribes.circles.first(where: { $0.id == id })?.name } ?? "All friends", systemImage: "person.2.fill")
                            .font(.system(size: 13, weight: .semibold)).padding(.horizontal, 15).padding(.vertical, 12)
                            .background(.regularMaterial, in: Capsule())
                    }.accessibilityIdentifier("map.filter")
                    Spacer()
                    Button { fly(to: SampleFriendLocations.center, zoom: 12.8) } label: { Image(systemName: "person.2.circle.fill").font(.system(size: 25)) }
                        .accessibilityLabel("Show friends").accessibilityIdentifier("map.recenter.friends")
                    if let own = locations.ownPosition {
                        Button { fly(to: own.coordinate, zoom: 14) } label: { Image(systemName: "location.circle.fill").font(.system(size: 25)) }
                            .accessibilityLabel("My location").accessibilityIdentifier("map.recenter.self")
                    }
                    Menu {
                        Button("Choose a spot", systemImage: "mappin") { choosingSpot = true }
                            .accessibilityIdentifier("map.manual")
                        Button(locations.preferences.usesDeviceLocation ? "Stop device location" : "Use device location", systemImage: "location") {
                            _ = locations.setUsesDeviceLocation(!locations.preferences.usesDeviceLocation)
                        }.accessibilityIdentifier("map.device")
                    } label: { Image(systemName: "ellipsis.circle.fill").font(.system(size: 25)) }.accessibilityLabel("Map options")
                }.padding(14)
                Spacer()
                HStack { Spacer(); zoomControls }.padding(.horizontal, 14)
                if let selected {
                    HStack(spacing: 13) {
                        MapPortrait(person: selected, size: 48)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(selected.name).font(.headline)
                            Text(selected.id == store.me.id ? (locations.ownPositionUsesDevice ? "Device location" : locations.ownPosition?.label ?? "Your chosen location") : "Sample location").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Open profile") { profile = selected }.font(.system(size: 13, weight: .semibold))
                            .accessibilityIdentifier("map.open.profile")
                        Button { withAnimation { session.selectedID = nil } } label: { Image(systemName: "xmark.circle.fill") }.accessibilityLabel("Dismiss friend")
                    }.padding(16).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 25))
                        .padding(.horizontal, 14).padding(.top, 10)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                if let error = locations.error ?? loadError {
                    Text(error).font(.caption).padding(12).background(.regularMaterial, in: Capsule()).accessibilityIdentifier("map.location.error")
                }
                Text("Friend locations are samples").font(.system(size: 10)).foregroundStyle(.secondary)
                    .padding(.vertical, 8).accessibilityIdentifier("map.sample.disclosure")
            }.padding(.bottom, 25)
        }
        .background(JournalStyle.background)
        .navigationDestination(item: $profile) { person in
            ProfileView(personID: person.id, suppliedPerson: person).navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
        }
        .sheet(isPresented: $choosingSpot) {
            ManualMapPositionPicker(initial: locations.ownPosition ?? SavedMapPosition(latitude: SampleFriendLocations.center.latitude, longitude: SampleFriendLocations.center.longitude, label: "My chosen spot", updatedAt: Date())) {
                let saved = locations.saveManualPosition($0)
                if saved { fly(to: $0.coordinate, zoom: 14) }
                return saved
            }
        }
        .onAppear {
            visible = true; locations.setVisible(scenePhase == .active)
            if !session.initialized {
                session.initialized = true
                if let own = locations.ownPosition { fly(to: own.coordinate, zoom: 13) }
            }
        }
        .onDisappear { session.remember(); visible = false; locations.setVisible(false) }
        .onChange(of: session.filterID) { _, _ in session.selectedID = nil }
        .onChange(of: scenePhase) { _, phase in locations.setVisible(visible && phase == .active) }
        .sensoryFeedback(.selection, trigger: feedback) { _, _ in store.state.hapticsEnabled }
        .accessibilityElement(children: .contain).accessibilityIdentifier("friends.map")
    }

    private var vectorMap: some View {
        @Bindable var session = session
        let groups = FriendMapClustering.groups(pins, zoom: session.zoomBucket, selected: session.selectedID)
        return MapboxMaps.Map(viewport: $session.viewport) {
            ForEvery(groups) { group in
                MapViewAnnotation(coordinate: group.coordinate) {
                    if group.pins.count == 1, let pin = group.pins.first, let person = store.person(pin.id) {
                        personPin(person)
                    } else {
                        Button { fly(to: group.coordinate, zoom: min(18, session.zoom+1.8)); feedback += 1 } label: {
                            Text("\(group.pins.count)").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                                .frame(width: 48, height: 48).background(Color(red: 0.25, green: 0.53, blue: 0.72), in: Circle())
                                .overlay(Circle().stroke(.white, lineWidth: 3)).shadow(radius: 4, y: 2)
                        }.accessibilityLabel("\(group.pins.count) friends, zoom in").accessibilityIdentifier("map.cluster.\(group.id)")
                    }
                }.allowOverlap(true).priority(group.pins.contains(where: { $0.id == session.selectedID }) ? 10 : 0)
            }
            if let own = locations.ownPosition {
                MapViewAnnotation(coordinate: own.coordinate) { personPin(store.me, own: true) }.allowOverlap(true).priority(20)
            }
        }
        .mapStyle(MapboxMaps.MapStyle(json: FriendMapStyle.json(dark: colorScheme == .dark)))
        .gestureOptions(GestureOptions(rotateEnabled: false, pitchEnabled: false))
        .onCameraChanged { event in
            session.center = event.cameraState.center; session.zoom = event.cameraState.zoom
            let bucket = (Double(event.cameraState.zoom)*2).rounded()/2
            if session.zoomBucket != bucket { session.zoomBucket = bucket }
        }
        .onMapLoaded { _ in loaded = true; loadError = nil }
        .onMapLoadingError { _ in loadError = "Couldn't load the map. Check your connection and try again." }
        .accessibilityValue(loaded ? "Map loaded" : "Loading map")
    }
    private func personPin(_ person: Person, own: Bool = false) -> some View {
        let selected = session.selectedID == person.id
        return Button {
            withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.72)) { session.selectedID = person.id }
            feedback += 1
        } label: {
            MapPortrait(person: person, size: own ? 49 : 44)
                .overlay(Circle().stroke(own ? Color.green : .white, lineWidth: 3))
                .shadow(color: .black.opacity(0.18), radius: 5, y: 3)
                .scaleEffect(selected ? 1.18 : 1).padding(9)
        }.buttonStyle(.plain).accessibilityLabel("\(person.name), \(own ? "your location" : "sample location")")
            .accessibilityIdentifier("map.person.\(own ? "self" : person.id)")
    }
    private var zoomControls: some View {
        VStack(spacing: 0) {
            Button { fly(to: session.center, zoom: min(19, session.zoom+1)) } label: { Image(systemName: "plus").frame(width: 42, height: 42) }.accessibilityLabel("Zoom in").accessibilityIdentifier("map.zoom.in")
            Capsule().fill(.secondary.opacity(0.25)).frame(width: 3, height: 48).frame(width: 42, height: 60).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 1).onChanged { value in
                    if scrubStart == nil { scrubStart = session.zoom }
                    session.viewport = .camera(center: session.center, zoom: min(19, max(2, (scrubStart ?? 13)-value.translation.height/65)), bearing: 0, pitch: 0)
                }.onEnded { _ in scrubStart = nil })
                .accessibilityElement().accessibilityLabel("Map zoom").accessibilityValue(String(format: "%.1f", session.zoomBucket))
                .accessibilityAdjustableAction { direction in fly(to: session.center, zoom: session.zoom + (direction == .increment ? 1 : -1)) }
                .accessibilityIdentifier("map.zoom.scrubber")
            Button { fly(to: session.center, zoom: max(2, session.zoom-1)) } label: { Image(systemName: "minus").frame(width: 42, height: 42) }.accessibilityLabel("Zoom out").accessibilityIdentifier("map.zoom.out")
        }.font(.system(size: 17, weight: .semibold)).background(.regularMaterial, in: Capsule())
    }
    private func fly(to center: CLLocationCoordinate2D, zoom: CGFloat) {
        if reduceMotion { session.viewport = .camera(center: center, zoom: zoom, bearing: 0, pitch: 0) }
        else { withViewportAnimation(.easeInOut(duration: 0.5)) { session.viewport = .camera(center: center, zoom: zoom, bearing: 0, pitch: 0) } }
    }
}

private struct MapPortrait: View {
    let person: Person
    var size: CGFloat
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFill() }
            else { Text(person.initials).font(.system(size: size*0.30, weight: .medium)).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.gray.opacity(0.25)) }
        }.frame(width: size, height: size).clipShape(Circle())
            .task(id: person.avatar) { image = await PortraitThumbnailCache.shared.image(person.avatar) }
    }
}
