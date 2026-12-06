import MetalKit
import RealityKit
import XCTest
@testable import MyApp

@MainActor final class VisualSystemsTests: XCTestCase {
    func testClustersSplitAsYouZoomAndKeepTheSelectedPersonSeparate() {
        let pins = [SampleMapPin(id: "a", latitude: 44.23, longitude: -76.49),
                    SampleMapPin(id: "b", latitude: 44.2301, longitude: -76.4901),
                    SampleMapPin(id: "c", latitude: 44.25, longitude: -76.52)]
        XCTAssertEqual(FriendMapClustering.groups(pins, zoom: 12, selected: nil).count, 2)
        XCTAssertEqual(FriendMapClustering.groups(pins, zoom: 19, selected: nil).count, 3)
        let selected = FriendMapClustering.groups(pins, zoom: 12, selected: "a")
        XCTAssertTrue(selected.contains { $0.pins.map(\.id) == ["a"] })
        XCTAssertEqual(selected.flatMap(\.pins).map(\.id).sorted(), ["a", "b", "c"])
        XCTAssertEqual(FriendMapClustering.groups(pins.reversed(), zoom: 12, selected: nil).map(\.id),
                       FriendMapClustering.groups(pins, zoom: 12, selected: nil).map(\.id))
    }
    func testClustersAtTheDateLineStayAtTheDateLine() {
        let pins = [SampleMapPin(id: "east", latitude: 0, longitude: 179.999),
                    SampleMapPin(id: "west", latitude: 0, longitude: -179.999)]
        let groups = FriendMapClustering.groups(pins, zoom: 3, selected: nil)
        XCTAssertEqual(groups.count, 1)
        XCTAssertGreaterThan(abs(groups[0].coordinate.longitude), 179)
    }
    func testBookFacesForwardBeforeItsHingeOpensAndDrawerStarts() {
        let aligned = TribeBookPose(progress: 0.30, yaw: 2.9, pitch: -0.8)
        XCTAssertEqual(aligned.alignment, 1, accuracy: 0.0001)
        XCTAssertEqual(aligned.hingeRadians, 0, accuracy: 0.0001)
        XCTAssertEqual(aligned.drawerProgress, 0)
        let open = TribeBookPose(progress: 1)
        XCTAssertEqual(open.drawerProgress, 1)
        XCTAssertEqual(open.bookOpacity, 0)
        XCTAssertLessThan(open.hingeRadians, -2)
        let motion = TribeBookMotion()
        motion.orbit(yaw: 11, pitch: 20)
        XCTAssertLessThanOrEqual(abs(motion.pose.yaw), .pi)
        XCTAssertEqual(motion.pose.pitch, 1.15)
        motion.scrub(0.58)
        let halfway = motion.pose
        motion.scrub(1); motion.scrub(0.58)
        XCTAssertEqual(motion.pose.hingeRadians, halfway.hingeRadians)
        XCTAssertEqual(motion.pose.drawerProgress, halfway.drawerProgress)
    }
    func testPersonalizedNormalMapChangesWithNameAndLeavesPhotoFlat() async throws {
        let first = try await TribeCoverTexture.makeNormal(.init(id: "test", name: "Olivia"), height: 256)
        let second = try await TribeCoverTexture.makeNormal(.init(id: "test", name: "Matthew"), height: 256)
        let a = try XCTUnwrap(first.dataProvider?.data) as Data
        let b = try XCTUnwrap(second.dataProvider?.data) as Data
        XCTAssertEqual(first.width, 192); XCTAssertEqual(first.height, 256)
        XCTAssertNotEqual(a, b)
        let center = (Int(256*0.355)*192+96)*4
        XCTAssertLessThanOrEqual(abs(Int(a[center])-128), 1)
        XCTAssertLessThanOrEqual(abs(Int(a[center+1])-128), 1)
        XCTAssertEqual(a[center+2], 255)
    }
    func testCrystalDropUsesFiniteBlueSeedsAndQuadraticEndpoints() {
        for phase in CrystalDropPhase.allCases {
            let seed = CrystalDropPreset.values(phase)
            XCTAssertEqual(seed.count, 136)
            XCTAssertTrue(seed.allSatisfy(\.isFinite))
            XCTAssertEqual(seed[15], 20, "Crystal Drop is the blueDrop flow, not a different preset.")
            XCTAssertGreaterThan(seed[17], 0, "All states retain a halo.")
        }
        XCTAssertGreaterThan(CrystalDropPreset.thinking[21], CrystalDropPreset.idle[21])
        XCTAssertEqual(CrystalDropPreset.quadratic(0), 0)
        XCTAssertEqual(CrystalDropPreset.quadratic(1), 1)
        XCTAssertEqual(CrystalDropPreset.quadratic(0.5), 0.5)
        XCTAssertLessThan(CrystalDropPreset.quadratic(0.2), 0.2)
    }
    func testActualV2MeshAndPersonalizedMaterialLoad() async throws {
        let start = Date()
        let model = try await TribeBookResources.shared.model()
        for name in ["FrontHinge", "FrontCover", "BackCover", "Spine", "PageBlock"] {
            XCTAssertNotNil(model.findEntity(named: name), "Missing articulated part: \(name)")
        }
        let person = TribeBookPerson(id: "qa-only", name: "Avery Longname")
        let material = try await TribeBookResources.shared.material(person)
        XCTAssertNotNil(material.baseColor.texture)
        XCTAssertNotNil(material.normal.texture)
        print("TRIBE_V2_BOOK_LOAD_AND_MATERIAL_SECONDS=\(Date().timeIntervalSince(start))")
    }
}
