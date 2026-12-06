import CoreLocation
import Foundation
import Observation

struct SavedMapPosition: Codable, Equatable, Sendable {
    var latitude: Double
    var longitude: Double
    var label: String
    var updatedAt: Date

    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
    var isValid: Bool {
        latitude.isFinite && longitude.isFinite && (-90...90).contains(latitude) && (-180...180).contains(longitude)
    }
}

struct MapPreferences: Codable, Equatable {
    var version = 1
    var manualPosition: SavedMapPosition? = nil
    var usesDeviceLocation = false
}

/// A local map preference store. Friend coordinates never come from this device
/// location manager, and no location is uploaded or shared by this prototype.
@MainActor @Observable
final class MapLocationStore: NSObject, CLLocationManagerDelegate {
    private(set) var preferences = MapPreferences()
    private(set) var devicePosition: SavedMapPosition?
    private(set) var authorization: CLAuthorizationStatus = .notDetermined
    private(set) var error: String?
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private let persistenceURL: URL?
    @ObservationIgnored private var visible = false
    @ObservationIgnored private var originalUnreadable = false

    nonisolated static var defaultPersistenceURL: URL {
        URL.applicationSupportDirectory.appending(path: "Retro", directoryHint: .isDirectory).appending(path: "map-v1.json")
    }

    init(persistenceURL: URL? = MapLocationStore.defaultPersistenceURL) {
        self.persistenceURL = persistenceURL
        super.init()
        if let persistenceURL, FileManager.default.fileExists(atPath: persistenceURL.path) {
            do {
                let decoded = try JSONDecoder().decode(MapPreferences.self, from: Data(contentsOf: persistenceURL))
                guard decoded.version <= 1, decoded.manualPosition?.isValid != false else {
                    originalUnreadable = true
                    error = "Your saved map preference couldn't be read. Its original file is preserved."
                    configureManager()
                    return
                }
                preferences = decoded
            } catch {
                originalUnreadable = true
                self.error = "Your saved map preference couldn't be read. Its original file is preserved."
            }
        }
        configureManager()
    }

    private func configureManager() {
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        manager.distanceFilter = 25
        authorization = manager.authorizationStatus
    }

    var ownPosition: SavedMapPosition? {
        if preferences.usesDeviceLocation, let devicePosition { return devicePosition }
        return preferences.manualPosition
    }

    var ownPositionUsesDevice: Bool { preferences.usesDeviceLocation && devicePosition != nil }

    func setVisible(_ value: Bool) {
        visible = value
        updateLocationActivity()
    }

    @discardableResult
    func saveManualPosition(_ position: SavedMapPosition) -> Bool {
        guard position.isValid else { error = "Choose a valid point on the map."; return false }
        var next = preferences
        next.manualPosition = position
        next.usesDeviceLocation = false
        guard commit(next) else { return false }
        updateLocationActivity()
        return true
    }

    @discardableResult
    func setUsesDeviceLocation(_ enabled: Bool) -> Bool {
        if enabled, authorization == .denied || authorization == .restricted {
            error = "Device location is unavailable. Choose a spot manually, or allow location in iPhone Settings."
            return false
        }
        var next = preferences
        next.usesDeviceLocation = enabled
        guard commit(next) else { return false }
        if enabled, authorization == .notDetermined { manager.requestWhenInUseAuthorization() }
        updateLocationActivity()
        return true
    }

    private func updateLocationActivity() {
        if visible && preferences.usesDeviceLocation && (authorization == .authorizedWhenInUse || authorization == .authorizedAlways) {
            manager.startUpdatingLocation()
        } else { manager.stopUpdatingLocation() }
    }

    private func commit(_ next: MapPreferences) -> Bool {
        guard !originalUnreadable else { return false }
        if let persistenceURL {
            do {
                try FileManager.default.createDirectory(at: persistenceURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(next).write(to: persistenceURL, options: .atomic)
            } catch {
                self.error = "Couldn't save your map preference. Your previous choice is unchanged."
                return false
            }
        }
        preferences = next
        error = nil
        return true
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.authorization = status
            if status == .denied || status == .restricted {
                self.devicePosition = nil
                if self.preferences.usesDeviceLocation {
                    var next = self.preferences
                    next.usesDeviceLocation = false
                    _ = self.commit(next)
                }
                self.error = "Device location is off. You can still choose a spot manually."
            }
            self.updateLocationActivity()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last, location.horizontalAccuracy >= 0 else { return }
        let value = SavedMapPosition(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude,
                                     label: "Device location", updatedAt: location.timestamp)
        Task { @MainActor [weak self] in
            guard let self, self.visible, self.preferences.usesDeviceLocation, value.isValid else { return }
            self.devicePosition = value
            self.error = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let message = (error as? CLError)?.code == .locationUnknown
            ? "Finding your location… You can also choose a spot manually."
            : "Couldn't get a device location. Choose a spot manually or try again."
        Task { @MainActor [weak self] in
            guard let self, self.visible, self.preferences.usesDeviceLocation else { return }
            self.error = message
        }
    }
}

enum MapZoomPolicy {
    static let minimumSpan = 0.003
    static let maximumSpan = 30.0
    static func span(_ value: Double) -> Double {
        guard value.isFinite else { return 0.04 }
        return min(maximumSpan, max(minimumSpan, value))
    }
    static func span(starting: Double, verticalTranslation: Double) -> Double {
        let translation = verticalTranslation.isFinite ? min(1000, max(-1000, verticalTranslation)) : 0
        return span(span(starting) * exp(translation / 105))
    }
    static func level(for span: Double) -> Int { Int(log2(360 / self.span(span)).rounded()) }
}

struct SampleMapPin: Identifiable {
    let id: String
    let latitude: Double
    let longitude: Double
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

enum SampleFriendLocations {
    static let center = CLLocationCoordinate2D(latitude: 44.2298, longitude: -76.4930)
    /// Deliberately fictional positions around Kingston, never inferred from media.
    static func pins(personIDs: [String]) -> [SampleMapPin] {
        let offsets: [(Double, Double)] = [(-0.006,-0.007),(0.006,0.006),(-0.002,0.009),(0.009,-0.009),
                                         (-0.010,0.002),(0.002,-0.013),(0.012,0.003),(-0.007,0.012),(0.004,-0.003)]
        return Array(Set(personIDs)).sorted().enumerated().map { index, id in
            let offset = offsets[index % offsets.count]
            let ring = Double(index / offsets.count) * 0.003
            return SampleMapPin(id: id, latitude: center.latitude + offset.0 + ring,
                                longitude: center.longitude + offset.1 + ring)
        }
    }
}
