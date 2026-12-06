import XCTest
import LeatherBook
import RealityKit
@testable import MyApp

@MainActor final class ProfileBookTests: XCTestCase {
    private func temporaryURL() -> URL {
        FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).appending(path: "journal.json")
    }

    func testOldJournalWithoutAgeOrReplyReferencePreservesEverything() throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let original = AppStore(persistenceURL: url)
        original.updateProfile(name: "My name", username: "my_handle", homebase: "Kingston")
        let id = original.addMedia(filename: "Imports/keep.mov", kind: .video, date: Date())
        original.sendMessage("A conversation", to: "tristan")
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var seed = try XCTUnwrap(object["seed"] as? [String: Any])
        var people = try XCTUnwrap(seed["people"] as? [[String: Any]])
        for index in people.indices { people[index].removeValue(forKey: "age") }
        var messages = try XCTUnwrap(seed["messages"] as? [[String: Any]])
        for index in messages.indices { messages[index].removeValue(forKey: "replyToPhotoID") }
        seed["people"] = people; seed["messages"] = messages; object["seed"] = seed
        try JSONSerialization.data(withJSONObject: object).write(to: url, options: .atomic)
        let restored = AppStore(persistenceURL: url)
        XCTAssertNil(restored.me.age)
        XCTAssertEqual(restored.me.username, "my_handle")
        XCTAssertEqual(restored.me.homebase, "Kingston")
        XCTAssertNotNil(restored.photo(id))
        XCTAssertEqual(restored.state.seed.photos.map(\.id), original.state.seed.photos.map(\.id))
        XCTAssertEqual(restored.state.seed.photos.map(\.filename), original.state.seed.photos.map(\.filename))
        XCTAssertEqual(restored.state.seed.messages.map(\.id), original.state.seed.messages.map(\.id))
        XCTAssertEqual(restored.state.seed.messages.map(\.text), original.state.seed.messages.map(\.text))
        restored.updateProfileAge(21)
        XCTAssertEqual(AppStore(persistenceURL: url).me.age, 21)
        restored.updateProfileAge(nil)
        XCTAssertNil(AppStore(persistenceURL: url).me.age)
    }

    func testPostReplyRemainsSeparateFromAnAttachmentAndValidatesAuthor() {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = AppStore(persistenceURL: url)
        let id = "tristan-reflection-2026-12-03"
        let count = store.messages(with: "tristan").count
        store.sendMessage("", to: "tristan", replyToPhotoID: id)
        XCTAssertEqual(store.messages(with: "tristan").count, count)
        store.sendMessage("I remember this", to: "tristan", replyToPhotoID: id)
        XCTAssertEqual(store.messages(with: "tristan").last?.replyToPhotoID, id)
        XCTAssertNil(store.messages(with: "tristan").last?.photoID)
        XCTAssertEqual(AppStore(persistenceURL: url).messages(with: "tristan").last?.replyToPhotoID, id)
        store.sendMessage("Another conversation", to: "jiv", replyToPhotoID: id)
        XCTAssertNil(store.messages(with: "jiv").last?.replyToPhotoID)
    }

    func testSuppliedBookSpecAndPaperAreAvailableAndSampleProseIsLong() throws {
        let spec = try BookSpec.load()
        XCTAssertEqual(spec.openDurationFrames, 60)
        XCTAssertEqual(spec.fps, 30)
        XCTAssertGreaterThan(spec.pageHeight, spec.pageWidth)
        let scene = BookScene(name: "Book of Evan")
        XCTAssertNotNil(scene.paperImage)
        XCTAssertGreaterThan(JournalTranscript.paragraphs(for: 0).joined(separator: " ").split(separator: " ").count, 600)
    }

    func testSuppliedBookRigLoadsOnThePhysicalDevice() async throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("Measures actual device model loading; the Simulator book is covered by its UI flow.")
        #else
        let scene = BookScene(name: "Book of Evan")
        scene.showsDesk = false
        scene.hapticsEnabled = false
        let start = Date()
        try await scene.load()
        let elapsed = Date().timeIntervalSince(start)
        print("RETRO_BOOK_DEVICE_LOAD_SECONDS=\(elapsed)")
        XCTAssertTrue(scene.isLoaded)
        func animationCount(_ entity: Entity) -> Int {
            entity.availableAnimations.count + entity.children.reduce(0) { $0 + animationCount($1) }
        }
        XCTAssertGreaterThan(animationCount(scene.root), 0, "The supplied rigged Open animation must be loaded.")
        XCTAssertNotNil(scene.paperImage)
        for _ in 0..<300 where scene.engravedName != scene.name && scene.engravingError == nil {
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(scene.engravedName, "Book of Evan", scene.engravingError ?? "Personalized Leather material was not assigned.")
        print("RETRO_BOOK_DEVICE_ENGRAVED_SECONDS=\(Date().timeIntervalSince(start))")
        XCTAssertLessThan(elapsed, 20, "Optional engraving and environment processing must not gate the real cover.")
        #endif
    }
}
