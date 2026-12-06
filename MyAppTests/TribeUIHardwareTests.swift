import AVFoundation
import MapKit
import SwiftUI
import UIKit
import XCTest
@testable import MyApp

/// Uses the existing signed app as its test host. Each rendered screen receives
/// an isolated store; the owner's journal, preferences and decisions are not edited.
/// Native scroll offsets exercise layout on hardware, not a person's finger gesture.
@MainActor final class TribeUIHardwareTests: XCTestCase {
    private var previousIdleTimerDisabled = false

    override func setUpWithError() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("These screen checks are intended for the physical iPhone.")
        #endif
        previousIdleTimerDisabled = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
    }

    override func tearDownWithError() throws {
        UIApplication.shared.isIdleTimerDisabled = previousIdleTimerDisabled
    }

    private func isolatedStore() -> AppStore {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return AppStore(persistenceURL: folder.appending(path: "state.json"), seed: AppStore.loadSeed())
    }

    private func render<Content: View>(_ content: Content, name: String,
                                     inspect: (UIView) async throws -> Void) async throws {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        let window = try XCTUnwrap(windows.first(where: \.isKeyWindow)
            ?? windows.first { !$0.isHidden && $0.windowLevel == .normal && $0.rootViewController != nil })
        let scene = try XCTUnwrap(window.windowScene)
        let testWindow = UIWindow(windowScene: scene)
        testWindow.frame = window.bounds
        let parent = UIViewController()
        testWindow.rootViewController = parent
        testWindow.makeKeyAndVisible()
        let phase: ScenePhase = scene.activationState == .foregroundActive ? .active : .inactive
        let host = UIHostingController(rootView: content.environment(\.scenePhase, phase))
        parent.addChild(host); parent.view.addSubview(host.view)
        host.view.frame = parent.view.bounds; host.didMove(toParent: parent)
        defer {
            host.willMove(toParent: nil); host.view.removeFromSuperview(); host.removeFromParent()
            testWindow.isHidden = true
            testWindow.rootViewController = nil
            testWindow.windowScene = nil
            window.makeKeyAndVisible()
        }
        host.view.setNeedsLayout(); host.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(900))
        capture(host.view, name: name)
        try await inspect(host.view)
    }

    private func capture(_ view: UIView, name: String) {
        let image = UIGraphicsImageRenderer(bounds: view.bounds).image { _ in
            view.drawHierarchy(in: view.bounds, afterScreenUpdates: false)
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }

    private func subviews<T: UIView>(_ type: T.Type, in view: UIView) -> [T] {
        (view as? T).map { [$0] } ?? view.subviews.flatMap { subviews(type, in: $0) }
    }

    func testTapRecordThenZoomThroughThePreparedPreviewAndHeldShutter() async throws {
        let store = isolatedStore(), camera = CaptureCamera()
        defer { camera.stop() }
        try await render(AddMediaSheet(date: Date(), preparedCamera: camera).environment(store), name: "Phone Zoom Capture") { view in
            for _ in 0..<160 where !camera.ready && camera.error == nil { try await Task.sleep(for: .milliseconds(50)) }
            XCTAssertTrue(camera.ready, camera.error ?? "Camera must become ready.")
            let preview = try XCTUnwrap(subviews(CameraPreviewSurface.PreviewView.self, in: view).first)
            let shutter = try XCTUnwrap(subviews(CaptureShutter.ShutterControl.self, in: view).first { $0.accessibilityIdentifier == "camera-shutter" })
            preview.zoomChanged?(1.5)
            try await Task.sleep(for: .milliseconds(200))
            let beforeValue = await camera.currentDeviceZoomFactor()
            let before = try XCTUnwrap(beforeValue)
            XCTAssertEqual(before, 1.5, accuracy: 0.1, "The prepared preview must drive the camera that is actually running.")
            XCTAssertTrue(shutter.accessibilityActivate())
            XCTAssertTrue(camera.isRecording)
            preview.zoomChanged?(1.8)
            try await Task.sleep(for: .milliseconds(200))
            let pinchValue = await camera.currentDeviceZoomFactor()
            let pinch = try XCTUnwrap(pinchValue)
            XCTAssertEqual(pinch, 1.8, accuracy: 0.1)
            shutter.begin(at: CGPoint(x: 56, y: 700)); shutter.beginHold()
            shutter.move(to: CGPoint(x: 56, y: 630)); shutter.finish(inside: false, cancelled: false)
            try await Task.sleep(for: .milliseconds(350))
            let heldValue = await camera.currentDeviceZoomFactor()
            let held = try XCTUnwrap(heldValue)
            XCTAssertGreaterThan(held, 2.2)
            XCTAssertTrue(camera.isRecording, "Releasing a zoom gesture must keep the tap-started recording running.")
            capture(view, name: "Phone Tap Record Then Zoom")
            camera.stop()
        }
    }

    func testIntegrationHubAndContextRenderOnPhoneWithoutOwnerDataChanges() async throws {
        let store = isolatedStore()
        for provider in [IntegrationProvider.chatgpt, .claude, .instagram] {
            try await store.integrations.importItems([IntegrationItem(id: "layout-fixture", title: "A saved reflection", text: "Time outside helps me slow down and make room for my own thoughts.", source: "reflection.txt")], provider: provider, ownerID: store.me.id)
        }
        XCTAssertEqual(store.integrations.connections(ownerID: store.me.id).count, 3)
        XCTAssertEqual(store.integrations.callContext(ownerID: store.me.id).count, 3)
        try await render(OracleIntegrationsSheet().environment(store), name: "Phone Integrations Hub") { view in
            XCTAssertFalse(subviews(UIScrollView.self, in: view).isEmpty)
        }
        try await render(NavigationStack { IntegrationDetailView(provider: .claude).environment(store) }, name: "Phone Claude Context") { view in
            XCTAssertFalse(subviews(UIScrollView.self, in: view).isEmpty)
        }
    }

    func testShortNotePreviewOnPhoneKeepsMoreOfTheProfileVisible() async throws {
        let store = isolatedStore()
        let demo = try XCTUnwrap(JournalDemoSource.all.first)
        let day = demo.day(relativeTo: store.displayDate)
        let width = UIScreen.main.bounds.width
        let full = UIHostingController(rootView: DailyJournalDayView(personID: store.me.id, day: day).environment(store))
        let preview = DailyJournalDayView(personID: store.me.id, day: day, onReadMore: {}).environment(store)
        let short = UIHostingController(rootView: preview)
        XCTAssertLessThan(short.sizeThatFits(in: CGSize(width: width, height: 5000)).height,
                          full.sizeThatFits(in: CGSize(width: width, height: 5000)).height * 0.7)
        try await render(VStack(alignment: .leading, spacing: 18) {
            Text("Notes").font(JournalStyle.heading(34)).padding(.horizontal, 24)
            preview
            Text("Source files").font(JournalStyle.heading(34)).padding(.horizontal, 24)
            Spacer()
        }.environment(store), name: "Phone Short Note Preview") { _ in }
    }

    func testFirstMeetPlansRenderAsFullSizeCards() async throws {
        let store = isolatedStore()
        let content = DiscoveryActivityCard(active: true, personID: "liam").environment(store).padding(.horizontal, 20)
        let measured = UIHostingController(rootView: content).sizeThatFits(in: CGSize(width: UIScreen.main.bounds.width, height: 5000))
        XCTAssertGreaterThan(measured.height, 1000, "First-meet suggestions must be full activity cards, not compact rows.")
        try await render(ScrollView { content }.environment(store), name: "Phone Full Size First Meet Plans") { view in
            let scroll = try XCTUnwrap(subviews(UIScrollView.self, in: view).first)
            XCTAssertGreaterThan(scroll.contentSize.height, scroll.bounds.height)
            try await Task.sleep(for: .milliseconds(800))
            capture(view, name: "Phone First Meet Activity Card")
        }
    }

    func testPublicStreaksRenderUnderOpenedProfileAvatars() async throws {
        let store = isolatedStore()
        _ = try XCTUnwrap(store.reflections.complete(ownerID: store.me.id, questionID: "small-moment", answerID: "isolated-streak", text: "A quiet walk helped me reflect."))
        let friend = try XCTUnwrap(store.state.seed.people.first { $0.id != store.me.id })
        XCTAssertEqual(store.reflections.streak(for: store.me.id).count, 1)
        XCTAssertEqual(store.reflections.streak(for: friend.id).count, 0)
        let ownCard = OracleProfileCard(person: store.me, onQuestions: {}).environment(store)
        let measured = UIHostingController(rootView: ownCard).sizeThatFits(in: CGSize(width: UIScreen.main.bounds.width, height: 600))
        XCTAssertGreaterThanOrEqual(measured.height, 285)
        XCTAssertLessThan(measured.height, 310, "The identity badge must stay within a compact card.")
        try await render(VStack(spacing: 28) {
            ownCard
            OracleProfileCard(person: friend)
        }.environment(store).frame(maxHeight: .infinity, alignment: .top).padding(.top, 24).background(Color.white), name: "Phone Public Profile Streaks") { _ in }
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
        let card = UIHostingController(rootView: DiscoveryPreviewCard(seed: 0, story: model.foundEntries[0].story).environment(isolatedStore()))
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
        let outgoing = isolatedStore()
        outgoing.connectionPoke = ConnectionPoke(seed: 0)
        try await render(DiscoveryBrowserDrawer(model: model, mode: .search, onMessage: { _ in })
            .environment(outgoing), name: "Phone Outgoing Poke Spacing") { _ in }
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

    func testOracleHomeAndDiscoverHaveSeparateSurfaces() async throws {
        let store = isolatedStore()
        let model = DiscoveryModel(demoMode: true)
        try await render(HomeView(model: model).environment(store), name: "Oracle phone Home") { view in
            XCTAssertGreaterThan(view.bounds.height, 500)
        }
        try await render(DiscoverHome(model: model, pilePresentation: DiscoveryPilePresentation(), open: { _ in }).environment(store), name: "Oracle phone Discover") { view in
            let scroll = try XCTUnwrap(subviews(UIScrollView.self, in: view).first { $0.bounds.height > 300 && $0.contentSize.height > $0.bounds.height * 1.7 })
            scroll.setContentOffset(CGPoint(x: 0, y: scroll.bounds.height), animated: false)
            try await Task.sleep(for: .milliseconds(300))
            capture(view, name: "Oracle phone snapped discovery prompt")
        }
    }

    func testOracleProfilesRenderForEveryBundledAccount() async throws {
        let store = isolatedStore()
        for person in store.people {
            XCTAssertTrue(store.switchAccount(to: person.id))
            try await render(ProfileView(personID: person.id).environment(store), name: "Oracle phone profile \(person.id)") { view in
                XCTAssertFalse(subviews(UIScrollView.self, in: view).isEmpty)
                XCTAssertEqual(store.me.id, person.id)
            }
        }
    }

    func testOracleDailyProfileScrollsThroughAllRecordingHistory() async throws {
        let store = isolatedStore()
        let original = try XCTUnwrap(store.state.seed.photos.first { $0.kind == .video })
        for offset in 1...45 {
            let date = try XCTUnwrap(JournalCalendar.calendar.date(byAdding: .day, value: -offset, to: store.displayDate))
            _ = store.addMedia(filename: original.filename, kind: .video, date: date)
        }
        try await render(ProfileView(personID: store.me.id).environment(store), name: "Oracle phone daily history top") { view in
            let scroll = try XCTUnwrap(subviews(UIScrollView.self, in: view)
                .first { $0.contentSize.height > $0.bounds.height * 2 })
            let initial = scroll.contentOffset.y
            scroll.setContentOffset(CGPoint(x: 0, y: initial + 1400), animated: false)
            try await Task.sleep(for: .milliseconds(600))
            XCTAssertGreaterThan(scroll.contentOffset.y, initial + 1000)
            capture(view, name: "Oracle phone daily history scrolled")
        }
    }


    func testOracleVideoCaptureSavesImmediatelyOnPhoneUsingIsolatedJournal() async throws {
        let store = isolatedStore()
        let originalIDs = Set(store.state.seed.photos.map(\.id))
        var saved = false
        defer {
            for post in store.state.seed.photos where !originalIDs.contains(post.id) {
                if let url = MediaLibrary.shared.url(for: post.filename) { try? FileManager.default.removeItem(at: url) }
            }
        }
        try await render(AddMediaSheet(date: store.displayDate, onSaved: { saved = true }).environment(store),
                         name: "Oracle phone video capture") { view in
            let shutter = try XCTUnwrap(subviews(CaptureShutter.ShutterControl.self, in: view)
                .first { $0.accessibilityIdentifier == "camera-shutter" })
            for _ in 0..<60 where !shutter.admitsTouches { try await Task.sleep(for: .milliseconds(100)) }
            guard shutter.admitsTouches else {
                capture(view, name: "Oracle phone camera readiness")
                XCTFail("Camera shutter unavailable. App: \(UIApplication.shared.applicationState.rawValue), scene: \(view.window?.windowScene?.activationState.rawValue ?? -99), camera permission: \(AVCaptureDevice.authorizationStatus(for: .video).rawValue), microphone permission: \(AVCaptureDevice.authorizationStatus(for: .audio).rawValue), camera disabled: \(shutter.accessibilityTraits.contains(.notEnabled))")
                return
            }
            XCTAssertTrue(shutter.accessibilityActivate())
            for _ in 0..<30 where !shutter.recording { try await Task.sleep(for: .milliseconds(100)) }
            XCTAssertTrue(shutter.recording)
            try await Task.sleep(for: .milliseconds(1200))
            XCTAssertTrue(shutter.accessibilityActivate())
            for _ in 0..<60 where !saved { try await Task.sleep(for: .milliseconds(100)) }
            XCTAssertTrue(saved)
            let added = store.state.seed.photos.filter { !originalIDs.contains($0.id) }
            XCTAssertEqual(added.count, 1)
            XCTAssertEqual(added.first?.kind, .video)
            XCTAssertTrue(store.state.tribe.drafts.isEmpty)
        }
    }


    func testOracleMemoSavesQuestionAudioAndAwardsOnceUsingIsolatedJournal() async throws {
        let store = isolatedStore()
        let originalIDs = Set(store.state.seed.photos.map(\.id))
        let recorder = OracleMemoRecorder()
        defer {
            recorder.finish()
            for post in store.state.seed.photos where !originalIDs.contains(post.id) {
                if let url = MediaLibrary.shared.url(for: post.filename) { try? FileManager.default.removeItem(at: url) }
            }
        }
        let question = try XCTUnwrap(QuestionMasterLibrary.question("small-moment"))
        OracleFeedback.prepare()
        await CaptureAudioSession.shared.prepareForCapture()
        let tapped = ProcessInfo.processInfo.systemUptime
        recorder.toggle(store: store, question: question)
        for _ in 0..<50 where !recorder.audio.isRecording { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertTrue(recorder.audio.isRecording, recorder.errorMessage ?? "Microphone must start.")
        let latency = ProcessInfo.processInfo.systemUptime - tapped
        print("Oracle microphone startup: \(latency) seconds")
        XCTAssertLessThan(latency, 1.5)
        try await Task.sleep(for: .milliseconds(1300))
        recorder.finish(); recorder.finish()
        XCTAssertFalse(recorder.isBusy)
        XCTAssertFalse(store.isCapturingMedia)
        XCTAssertNil(recorder.errorMessage)
        let added = store.state.seed.photos.filter { !originalIDs.contains($0.id) }
        XCTAssertEqual(added.count, 1)
        let post = try XCTUnwrap(added.first)
        XCTAssertEqual(post.kind, .audio)
        XCTAssertEqual(store.postContext(for: post.id)?.questionID, question.id)
        XCTAssertEqual(store.reflections.snapshot(for: store.me.id).awards.count, 1)
        let url = try XCTUnwrap(MediaLibrary.shared.url(for: post.filename))
        let duration = try await AVURLAsset(url: url).load(.duration).seconds
        XCTAssertGreaterThan(duration, 1)
    }

    func testOracleQuestionRewardAndRevealedProfileRenderOnPhone() async throws {
        let store = isolatedStore()
        try await render(OracleQuestionList(onSelect: { _ in }).environment(store), name: "Oracle phone questions") { view in
            XCTAssertFalse(subviews(UIScrollView.self, in: view).isEmpty)
        }
        let award = try XCTUnwrap(store.reflections.complete(ownerID: store.me.id, questionID: "small-moment", answerID: "phone-demo", text: "A quiet walk with a good friend."))
        try await render(ReflectionRewardSheet(award: award).environment(store), name: "Oracle phone reflection reward") { view in
            XCTAssertGreaterThan(view.bounds.width, 300)
        }
        let friend = try XCTUnwrap(store.friends.first)
        try await render(NavigationStack { DiscoveryProfileCard(person: friend) }.environment(store), name: "Oracle phone revealed profile card") { view in
            XCTAssertGreaterThan(view.bounds.width, 300)
        }
    }

    func testOracleDuplexAudioAndCallSaveUsingIsolatedProviderAndJournal() async throws {
        let id = "oracle-hardware-check-\(UUID().uuidString)"
        let person = Person(id: id, name: "Audio check", username: "audio-check", avatar: "", homebase: "")
        let seed = SeedData(currentUserID: id, people: [person], photos: [], messages: [], friendIDs: [])
        let persistence = FileManager.default.temporaryDirectory.appending(path: id).appending(path: "state.json")
        let store = AppStore(persistenceURL: persistence, seed: seed)
        let host = try XCTUnwrap(OracleBackendEndpoint.current().health.host)
        let endpoint = OracleBackendEndpoint(health: URL(string: "http://\(host):8788/health")!,
            socket: URL(string: "ws://\(host):8788/live")!, token: "oracle-hardware-test-only-no-real-credentials")
        let controller = OracleCallController(endpoint: endpoint)
        defer {
            controller.end()
            try? FileManager.default.removeItem(at: persistence.deletingLastPathComponent())
            if let folders = try? FileManager.default.contentsOfDirectory(at: OracleCallArchive.root, includingPropertiesForKeys: nil) {
                for folder in folders {
                    if let data = try? Data(contentsOf: folder.appending(path: "call.json")),
                       let manifest = try? AppStore.decoder().decode(OracleCallManifest.self, from: data), manifest.ownerID == id {
                        try? FileManager.default.removeItem(at: folder)
                    }
                }
            }
        }
        controller.toggle(store: store)
        for _ in 0..<260 where controller.phase == .connecting { try await Task.sleep(for: .milliseconds(100)) }
        guard controller.phase == .active else {
            XCTFail("\(controller.errorMessage ?? "Audio must connect.") \(controller.diagnosticCode ?? "")")
            return
        }
        var peak = 0.0
        for _ in 0..<30 { try await Task.sleep(for: .milliseconds(100)); peak = max(peak, controller.assistantLevel) }
        XCTAssertGreaterThan(peak, 0.01, "The orb meter must use actual rendered speaker audio.")
        XCTAssertTrue(controller.hasAssistantAudio); XCTAssertFalse(OracleFeedback.isCalling)
        controller.end()
        for _ in 0..<100 where controller.phase != .idle { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertNil(controller.errorMessage)
        let post = try XCTUnwrap(store.state.seed.photos.first)
        XCTAssertEqual(post.ownerID, id)
        XCTAssertGreaterThan(post.oracleCall?.duration ?? 0, 1)
        XCTAssertEqual(post.oracleCall?.transcript.last?.text, "Local audio check.")
        XCTAssertFalse(store.isCapturingMedia)
    }

    func testOracleFullScreenVignetteAndMattProfileOnPhone() async throws {
        let store = isolatedStore()
        XCTAssertEqual(store.me.id, "matt")
        XCTAssertEqual(store.me.name, "Matt Lones")
        try await render(RootView().environment(store), name: "Oracle phone normal full screen") { view in
            store.oracleFocused = true
            try await Task.sleep(for: .milliseconds(500))
            self.capture(view, name: "Oracle phone continuous edge vignette")
            XCTAssertTrue(store.oracleFocused)
        }
        try await render(NavigationStack { ProfileView(personID: store.me.id) }.environment(store), name: "Oracle phone compact Matt profile") { view in
            XCTAssertGreaterThan(view.bounds.width, 300)
        }
        try await render(NavigationStack { OracleKnowledgeView(person: store.me) }.environment(store), name: "Oracle phone Matt portrait chapters") { view in
            XCTAssertGreaterThan(OraclePortrait.sections(store.me.id).count, 8)
        }
        try await render(NavigationStack { DiscoveryCardFlow(model: DiscoveryModel(), entryID: "demo-0") }.environment(store), name: "Oracle phone deeper comparison") { view in
            let image = UIGraphicsImageRenderer(bounds: view.bounds).image { _ in view.drawHierarchy(in: view.bounds, afterScreenUpdates: true) }
            let cg = try XCTUnwrap(image.cgImage)
            let data = try XCTUnwrap(cg.dataProvider?.data)
            let bytes = try XCTUnwrap(CFDataGetBytePtr(data))
            let scale = image.scale
            var ink = 0, count = 0
            // Body copy area, excluding headings, divider, seals and controls.
            for y in Int(220 * scale)..<Int(370 * scale) {
                for x in Int(45 * scale)..<Int(165 * scale) {
                    let pixel = y * cg.bytesPerRow + x * (cg.bitsPerPixel / 8)
                    if bytes[pixel] < 110 && bytes[pixel + 1] < 110 && bytes[pixel + 2] < 110 { ink += 1 }
                    count += 1
                }
            }
            XCTAssertGreaterThan(Double(ink) / Double(count), 0.008, "Comparison body copy must actually draw through the flip container.")

        }
        try await render(WrappedDiscoveryCard(person: store.person("evan")!, name: "Matt", open: {}).padding(22).environment(store), name: "Oracle phone personalised note") { _ in }
    }
    func testOracleLiveGreetingThroughConfiguredMacOnPhone() async throws {
        let id = "oracle-hardware-check-\(UUID().uuidString)"
        let person = Person(id: id, name: "Matt Lones", username: "mattlones", avatar: "", homebase: "")
        let seed = SeedData(currentUserID: id, people: [person], photos: [], messages: [], friendIDs: [])
        let persistence = FileManager.default.temporaryDirectory.appending(path: id).appending(path: "state.json")
        let store = AppStore(persistenceURL: persistence, seed: seed)
        let controller = OracleCallController()
        defer {
            controller.end()
            try? FileManager.default.removeItem(at: persistence.deletingLastPathComponent())
            if let folders = try? FileManager.default.contentsOfDirectory(at: OracleCallArchive.root, includingPropertiesForKeys: nil) {
                for folder in folders {
                    if let data = try? Data(contentsOf: folder.appending(path: "call.json")),
                       let manifest = try? AppStore.decoder().decode(OracleCallManifest.self, from: data), manifest.ownerID == id {
                        try? FileManager.default.removeItem(at: folder)
                    }
                }
            }
        }
        let callBegan = Date()
        controller.toggle(store: store, question: QuestionMasterLibrary.question("quiet-gratitude"))
        for _ in 0..<260 where controller.phase == .connecting { try await Task.sleep(for: .milliseconds(100)) }
        guard controller.phase == .active else {
            XCTFail("\(controller.errorMessage ?? "Audio must connect.") \(controller.diagnosticCode ?? "")")
            return
        }
        if !controller.hasAssistantAudio { XCTAssertTrue(OracleFeedback.isCalling, "Ringback must continue until the assistant is actually audible.") }
        var peak = 0.0
        var firstAudible: Date?
        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(100)); peak = max(peak, controller.assistantLevel)
            if controller.hasAssistantAudio, firstAudible == nil { firstAudible = Date() }
        }
        if let firstAudible { print("Oracle first assistant audio milliseconds: \(Int(firstAudible.timeIntervalSince(callBegan) * 1000))") }
        XCTAssertGreaterThan(peak, 0.01, "The orb meter must use actual rendered speaker audio.")
        XCTAssertTrue(controller.hasAssistantAudio); XCTAssertFalse(OracleFeedback.isCalling)
        let opening = controller.fragments.filter { $0.speaker == .assistant }.map(\.text).joined().lowercased()
        XCTAssertTrue(opening.contains("matt")); XCTAssertTrue(opening.contains("grateful") || opening.contains("thankful"))
        let routes = AVAudioSession.sharedInstance().currentRoute.outputs.map { $0.portType.rawValue }
        print("Oracle live output route: \(routes)")
        XCTAssertTrue(AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .builtInSpeaker }, "The built-in speaker should be used for calls: \(routes)")
        controller.end()
        for _ in 0..<100 where controller.phase != .idle { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertNil(controller.errorMessage)
        let post = try XCTUnwrap(store.state.seed.photos.first)
        XCTAssertEqual(post.ownerID, id)
        XCTAssertGreaterThan(post.oracleCall?.duration ?? 0, 1)
        XCTAssertTrue(post.oracleCall?.transcript.contains { $0.speaker == .assistant } == true)
        XCTAssertFalse(store.isCapturingMedia)
    }


    func testDailyJournalProcessesCapturedAudioWithTimedSourcesOnPhone() async throws {
        let store = isolatedStore()
        let originalIDs = Set(store.state.seed.photos.map(\.id))
        let recorder = OracleMemoRecorder()
        defer {
            recorder.finish()
            for post in store.state.seed.photos where !originalIDs.contains(post.id) {
                if let url = MediaLibrary.shared.url(for: post.filename) { try? FileManager.default.removeItem(at: url) }
            }
        }
        recorder.toggle(store: store, question: nil)
        for _ in 0..<50 where !recorder.audio.isRecording { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertTrue(recorder.audio.isRecording)
        try await Task.sleep(for: .milliseconds(1500))
        recorder.finish()
        let post = try XCTUnwrap(store.state.seed.photos.first { !originalIDs.contains($0.id) })
        let host = try XCTUnwrap(OracleBackendEndpoint.current().health.host)
        let endpoint = OracleBackendEndpoint(health: URL(string: "http://\(host):8788/health")!, socket: URL(string: "ws://\(host):8788/live")!, token: "oracle-hardware-test-only-no-real-credentials")
        await store.journal.processPending(store: store, endpoint: endpoint)
        let entry = try XCTUnwrap(store.journal.recordings[post.id])
        XCTAssertEqual(entry.status, .ready, entry.error ?? "Journal must finish.")
        XCTAssertEqual(entry.bullets.first?.reference.postID, post.id)
        XCTAssertEqual(entry.bullets.first?.reference.seconds ?? -1, 0.3, accuracy: 0.05)
        XCTAssertEqual(store.reflections.snapshot(for: store.me.id).awards.first?.points, 25)
        XCTAssertNotNil(MediaLibrary.shared.url(for: post.filename))
        try await render(NavigationStack { ProfileView(personID: store.me.id) }.environment(store), name: "Oracle phone daily journal") { view in
            XCTAssertFalse(subviews(UIScrollView.self, in: view).isEmpty)
        }
    }

}
