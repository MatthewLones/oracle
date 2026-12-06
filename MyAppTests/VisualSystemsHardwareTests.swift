import MapboxMaps
import SwiftUI
import MetalKit
import RealityKit
import XCTest
@testable import MyApp

/// Uses the real GPU and bundled assets without changing journal/preferences.
@MainActor final class VisualSystemsHardwareTests: XCTestCase {
    func testCrystalDropProducesGPUFramesOnTheIPhone() async throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("Physical GPU timing is measured separately from Simulator UI.")
        #else
        let window = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first(where: \.isKeyWindow))
        let parent = try XCTUnwrap(window.rootViewController)
        let view = MTKView(frame: CGRect(x: 20, y: 140, width: 292, height: 292), device: MTLCreateSystemDefaultDevice())
        view.colorPixelFormat = .bgra8Unorm; view.autoResizeDrawable = false
        view.preferredFramesPerSecond = 60; view.isOpaque = false
        let renderer = CrystalDropRenderer()
        renderer.prepare(view)
        XCTAssertNil(renderer.initializationError)
        view.delegate = renderer
        parent.view.addSubview(view)
        defer { view.isPaused = true; view.delegate = nil; view.removeFromSuperview() }
        renderer.setPhase(.thinking, animated: true)
        for _ in 0..<150 where renderer.gpuFrameDurations.count < 100 { try await Task.sleep(for: .milliseconds(30)) }
        let samples = renderer.gpuFrameDurations.filter { $0 > 0 }.sorted()
        XCTAssertGreaterThan(samples.count, 20, "The physical GPU must complete actual Crystal Drop frames.")
        if !samples.isEmpty {
            print("TRIBE_CRYSTAL_DROP_GPU_MEDIAN_MS=\(samples[samples.count/2]*1000)")
            print("TRIBE_CRYSTAL_DROP_GPU_P95_MS=\(samples[min(samples.count-1, Int(Double(samples.count)*0.95))]*1000)")
        }
        view.isPaused = true
        let previous = renderer.gpuFrameDurations.count
        try await Task.sleep(for: .milliseconds(180))
        XCTAssertLessThanOrEqual(renderer.gpuFrameDurations.count, previous+3, "Pausing must stop continuous GPU work.")
        #endif
    }
    func testVenueMapsContainRealGeographyAtEveryCuratedCoordinate() throws {
        for adventure in TorontoAdventure.all {
            let geometry = try XCTUnwrap(TorontoMapGeometry.load(adventure.id))
            XCTAssertEqual(geometry.id, adventure.id)
            XCTAssertEqual(geometry.latitude, adventure.coordinate.latitude, accuracy: 0.000001)
            XCTAssertEqual(geometry.longitude, adventure.coordinate.longitude, accuracy: 0.000001)
            XCTAssertGreaterThan(geometry.features.count, 15)
            XCTAssertTrue(geometry.features.contains { $0.kind == "road" })
            XCTAssertTrue(geometry.features.contains { $0.kind == "building" })
            XCTAssertTrue(geometry.features.allSatisfy { $0.points.allSatisfy { $0.count == 2 && $0.allSatisfy(\.isFinite) } })
        }
        let tiff = try XCTUnwrap(TorontoMapGeometry.load("tiff"))
        XCTAssertTrue(tiff.features.contains { $0.name == "King Street West" })
        XCTAssertTrue(tiff.features.contains { $0.name == "John Street" })
    }
    func testOracleTorontoMapRendersRealPitchedBuildings() async throws {
        for id in ["tiff", "allan"] {
            let adventure = try XCTUnwrap(TorontoAdventure.all.first { $0.id == id })
            let rendered = await TorontoMapSnapshots.shared.image(for: adventure, size: CGSize(width: 340, height: 210))
            let image = try XCTUnwrap(rendered)
            XCTAssertGreaterThan(image.size.width, 300)
            XCTAssertGreaterThan(image.pngData()?.count ?? 0, 12000, "Real streets and buildings must render, not a blank placeholder.")
            let attachment = XCTAttachment(image: image); attachment.name = "Oracle Paper City \(id)"; attachment.lifetime = .keepAlways; add(attachment)
        }
    }
    func testMapboxRendersTheCustomStyleOnTheIPhone() async throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("Physical map rendering is checked separately.")
        #else
        XCTAssertTrue(FriendMapStyle.hasToken)
        let window = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first(where: \.isKeyWindow))
        let parent = try XCTUnwrap(window.rootViewController)
        let map = MapView(frame: parent.view.bounds)
        parent.view.addSubview(map)
        defer { map.removeFromSuperview() }
        var loaded = false
        var failure: String?
        let success = map.mapboxMap.onMapLoaded.observeNext { _ in loaded = true }
        let error = map.mapboxMap.onMapLoadingError.observe { event in failure = event.message }
        defer { success.cancel(); error.cancel() }
        map.mapboxMap.setCamera(to: .init(center: SampleFriendLocations.center, zoom: 13, bearing: 0, pitch: 0))
        let start = Date()
        map.mapboxMap.loadStyle(FriendMapStyle.json(dark: false))
        for _ in 0..<300 where !loaded && failure == nil { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertNil(failure)
        XCTAssertTrue(loaded, "The phone must fetch and render the actual custom map style.")
        XCTAssertTrue(map.mapboxMap.layerExists(withId: "street-names"))
        print("TRIBE_MAPBOX_PHYSICAL_LOAD_SECONDS=\(Date().timeIntervalSince(start))")
        let image = try map.snapshot(includeOverlays: true)
        XCTAssertGreaterThan(image.size.width, 200)
        let attachment = XCTAttachment(image: image); attachment.name = "iPhone-Mapbox-Soft-Atlas"; attachment.lifetime = .keepAlways; add(attachment)
        #endif
    }
    func testBookV2ActuallyRendersOnTheIPhone() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("Physical RealityKit rendering is checked separately.")
        #else
        let previousIdleTimer = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = previousIdleTimer }
        let window = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first(where: \.isKeyWindow))
        let originalRoot = try XCTUnwrap(window.rootViewController)
        let motion = TribeBookMotion(); motion.hapticsEnabled = false
        let finished = expectation(description: "The personalized book produces live scene frames")
        var frames = 0
        var reported = false
        let start = Date()
        let setup = Task { @MainActor in
            let person = TribeBookPerson(id: "physical-render-qa", name: "Avery",
                photo: await PortraitThumbnailCache.shared.image("Accounts/justin/avatar.jpg", pixels: 512))
            guard !Task.isCancelled else { return }
            let host = UIHostingController(rootView: BookRenderProbe(person: person, motion: motion, frame: { frames += 1 }) { result in
                guard !reported else { return }; reported = true
                switch result {
                case .failure(let error): XCTFail(error.localizedDescription)
                case .success:
                    XCTAssertGreaterThanOrEqual(frames, 3)
                    print("TRIBE_BOOK_READY_SECONDS=\(Date().timeIntervalSince(start))")
                    print("TRIBE_BOOK_REALITYVIEW_FRAMES=\(frames)")
                }
                finished.fulfill()
            })
            window.rootViewController = host; window.makeKeyAndVisible()
        }
        defer {
            setup.cancel(); reported = true; motion.stop()
            window.rootViewController = originalRoot; window.makeKeyAndVisible()
        }
        // Animation touch coverage belongs to UI tests and the standalone app:
        // RealityKit frame pacing stalls inside XCTest's nested waiter on iOS 26.5.
        wait(for: [finished], timeout: 25)
        #endif
    }

}

@MainActor private struct BookRenderProbe: View {
    let person: TribeBookPerson
    @ObservedObject var motion: TribeBookMotion
    let frame: () -> Void
    let loaded: (Result<Void, Error>) -> Void
    var body: some View {
        TribeBookRenderer(person: person, pose: motion.pose, background: .systemBackground, onLoad: loaded, onFrame: frame)
    }
}
