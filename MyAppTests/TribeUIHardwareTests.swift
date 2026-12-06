import MapKit
import SwiftUI
import UIKit
import XCTest
@testable import MyApp

/// Uses the existing signed app as its test host. Each rendered screen receives
/// an isolated store; the owner's journal, preferences and decisions are not edited.
/// Native scroll offsets exercise layout on hardware, not a person's finger gesture.
@MainActor final class TribeUIHardwareTests: XCTestCase {
    override func setUpWithError() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("These screen checks are intended for the physical iPhone.")
        #endif
    }

    private func isolatedStore() -> AppStore {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return AppStore(persistenceURL: folder.appending(path: "state.json"), seed: AppStore.loadSeed())
    }

    private func render<Content: View>(_ content: Content, name: String,
                                     inspect: (UIView) async throws -> Void) async throws {
        let window = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow))
        let scene = try XCTUnwrap(window.windowScene)
        let testWindow = UIWindow(windowScene: scene)
        testWindow.frame = window.bounds
        let parent = UIViewController()
        testWindow.rootViewController = parent
        testWindow.makeKeyAndVisible()
        let host = UIHostingController(rootView: content)
        parent.addChild(host); parent.view.addSubview(host.view)
        host.view.frame = parent.view.bounds; host.didMove(toParent: parent)
        defer {
            host.willMove(toParent: nil); host.view.removeFromSuperview(); host.removeFromParent()
            testWindow.isHidden = true
            window.makeKeyAndVisible()
        }
        host.view.setNeedsLayout(); host.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(900))
        capture(host.view, name: name)
        try await inspect(host.view)
    }

    private func capture(_ view: UIView, name: String) {
        let image = UIGraphicsImageRenderer(bounds: view.bounds).image { _ in
            view.drawHierarchy(in: view.bounds, afterScreenUpdates: true)
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }

    private func subviews<T: UIView>(_ type: T.Type, in view: UIView) -> [T] {
        (view as? T).map { [$0] } ?? view.subviews.flatMap { subviews(type, in: $0) }
    }

    func testDiscoveryQueuesAndContentHeightCardsRenderAndScroll() async throws {
        let model = DiscoveryModel(demoMode: true)
        try await render(DiscoverHome(model: model, pilePresentation: DiscoveryPilePresentation(), open: { _ in })
            .environment(isolatedStore()), name: "Phone Discovery overview") { view in
            XCTAssertEqual(model.foundEntries.count, 8)
            XCTAssertEqual(model.pending(outgoing: true).count, 3)
            let scroll = try XCTUnwrap(subviews(UIScrollView.self, in: view).first)
            XCTAssertGreaterThan(scroll.contentSize.height, view.bounds.height * 1.7)
        }
        let card = UIHostingController(rootView: DiscoveryPreviewCard(seed: 0, story: model.foundEntries[0].story))
        let width = UIScreen.main.bounds.width - 56
        let cardHeight = card.sizeThatFits(in: CGSize(width: width, height: 2000)).height
        XCTAssertGreaterThan(cardHeight, 120)
        XCTAssertLessThan(cardHeight, UIScreen.main.bounds.height * 0.65)
        try await render(DiscoveryBrowserDrawer(model: model, mode: .incoming, onMessage: { _ in })
            .environment(isolatedStore()), name: "Phone Found You before scrolling") { view in
            let scroll = try XCTUnwrap(subviews(UIScrollView.self, in: view)
                .first { $0.contentSize.height > $0.bounds.height + 150 })
            XCTAssertLessThan(scroll.contentSize.height, CGFloat(model.foundEntries.count) * (cardHeight + 70))
            let before = scroll.contentOffset.y
            scroll.setContentOffset(CGPoint(x: 0, y: before + 280), animated: true)
            try await Task.sleep(for: .milliseconds(700))
            XCTAssertGreaterThan(scroll.contentOffset.y, before + 200)
            capture(view, name: "Phone Found You after scrolling")
        }
    }

    func testMapFillsThePhoneContentAreaAndCanZoom() async throws {
        let map = FriendsMapView(locations: MapLocationStore(persistenceURL: nil))
        try await render(map.environment(isolatedStore()), name: "Phone map") { view in
            let native = try XCTUnwrap(subviews(MKMapView.self, in: view).first)
            XCTAssertGreaterThan(native.bounds.height, view.bounds.height * 0.8)
            XCTAssertGreaterThan(native.bounds.width, view.bounds.width * 0.95)
            let original = native.region.span.latitudeDelta
            native.setRegion(MKCoordinateRegion(center: native.region.center,
                span: MKCoordinateSpan(latitudeDelta: original / 2, longitudeDelta: native.region.span.longitudeDelta / 2)), animated: false)
            try await Task.sleep(for: .milliseconds(300))
            XCTAssertLessThan(native.region.span.latitudeDelta, original)
        }
    }

    /// Screenshots are retained for visual review; this does not claim to
    /// automate taps or query SwiftUI's inaccessible in-process accessibility tree.
    func testProfileQuestionsEventsTribesAndOracleRenderReadOnly() async throws {
        let store = isolatedStore()
        try await render(NavigationStack { ProfileView(personID: store.me.id) }.environment(store),
                         name: "Phone profile TBD") { view in
            XCTAssertFalse(subviews(UIScrollView.self, in: view).isEmpty)
        }
        try await render(QuestionMasterDrawer().environment(store), name: "Phone three questions") { view in
            let scroll = try XCTUnwrap(subviews(UIScrollView.self, in: view).first)
            XCTAssertGreaterThan(scroll.contentSize.height, 300)
            XCTAssertLessThan(scroll.contentSize.height, view.bounds.height * 2)
        }
        XCTAssertTrue(store.seedDemoEventsIfNeeded())
        let event = try XCTUnwrap(store.visibleEvents.first)
        try await render(NavigationStack { EventFeedCard(event: event) }.environment(store),
                         name: "Phone event profile header") { view in
            XCTAssertGreaterThan(view.bounds.width, 300)
        }
        try await render(NavigationStack { EventsView() }.environment(store), name: "Phone events") { view in
            XCTAssertFalse(subviews(UIScrollView.self, in: view).isEmpty)
        }
        try await render(NavigationStack { FriendsView(showsHeading: false) }.environment(store),
                         name: "Phone tribes") { view in
            let scroll = try XCTUnwrap(subviews(UIScrollView.self, in: view).first)
            scroll.setContentOffset(CGPoint(x: 0, y: max(0, scroll.contentSize.height - scroll.bounds.height)), animated: false)
            try await Task.sleep(for: .milliseconds(200))
            capture(view, name: "Phone New tribe footer")
        }
        try await render(OracleDrawer(model: DiscoveryModel()).environment(store), name: "Phone Oracle composer") { view in
            XCTAssertFalse(subviews(UIScrollView.self, in: view).isEmpty)
        }
    }
}
