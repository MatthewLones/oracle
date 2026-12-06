import CoreLocation
import XCTest
@testable import MyApp

@MainActor final class TribeMapTests: XCTestCase {
    func testManualPositionPersistsWithoutEnablingDeviceLocation() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let url = folder.appending(path: "map.json")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = MapLocationStore(persistenceURL: url)
        let choice = SavedMapPosition(latitude: 43.65, longitude: -79.38, label: "Coffee", updatedAt: Date(timeIntervalSince1970: 100))
        XCTAssertTrue(store.saveManualPosition(choice))
        let restored = MapLocationStore(persistenceURL: url)
        XCTAssertEqual(restored.ownPosition, choice)
        XCTAssertFalse(restored.preferences.usesDeviceLocation)
        XCTAssertFalse(restored.ownPositionUsesDevice)
    }

    func testInvalidCoordinateDoesNotReplaceTheSavedChoice() {
        let store = MapLocationStore(persistenceURL: nil)
        let good = SavedMapPosition(latitude: 44, longitude: -76, label: "Chosen", updatedAt: Date())
        XCTAssertTrue(store.saveManualPosition(good))
        XCTAssertFalse(store.saveManualPosition(SavedMapPosition(latitude: .nan, longitude: 10, label: "Bad", updatedAt: Date())))
        XCTAssertFalse(store.saveManualPosition(SavedMapPosition(latitude: 91, longitude: 10, label: "Bad", updatedAt: Date())))
        XCTAssertEqual(store.ownPosition, good)
    }

    func testUnreadableMapFileIsNeverOverwritten() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let url = folder.appending(path: "map.json")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = Data("future or broken map data".utf8)
        try original.write(to: url)
        let store = MapLocationStore(persistenceURL: url)
        XCTAssertFalse(store.saveManualPosition(SavedMapPosition(latitude: 44, longitude: -76, label: "New", updatedAt: Date())))
        XCTAssertEqual(try Data(contentsOf: url), original)
        XCTAssertNotNil(store.error)
    }

    func testZoomScrubIsDirectionalBoundedAndFinite() {
        XCTAssertLessThan(MapZoomPolicy.span(starting: 0.1, verticalTranslation: -70), 0.1)
        XCTAssertGreaterThan(MapZoomPolicy.span(starting: 0.1, verticalTranslation: 70), 0.1)
        XCTAssertEqual(MapZoomPolicy.span(.infinity), 0.04)
        XCTAssertEqual(MapZoomPolicy.span(-1), MapZoomPolicy.minimumSpan)
        XCTAssertEqual(MapZoomPolicy.span(100), MapZoomPolicy.maximumSpan)
        XCTAssertTrue(MapZoomPolicy.span(starting: .nan, verticalTranslation: .infinity).isFinite)
    }

    func testSamplePinsAreStableDeduplicatedAndNeverUseDevicePosition() {
        let first = SampleFriendLocations.pins(personIDs: ["justin", "brett", "justin"])
        let reordered = SampleFriendLocations.pins(personIDs: ["brett", "justin"])
        XCTAssertEqual(first.map(\.id), ["brett", "justin"])
        XCTAssertEqual(first.map(\.latitude), reordered.map(\.latitude))
        XCTAssertEqual(first.map(\.longitude), reordered.map(\.longitude))
        XCTAssertTrue(first.allSatisfy { abs($0.latitude - SampleFriendLocations.center.latitude) < 0.05 })
    }
}
