import XCTest
@testable import MyApp

@MainActor final class ChatPersistenceTests: XCTestCase {
    private func stateURL() -> URL {
        FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).appending(path: "journal.json")
    }

    func testUnknownFutureAttachmentDoesNotResetTheJournalOrMessage() throws {
        let url = stateURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = AppStore(persistenceURL: url)
        store.updateProfile(name: "Preserved name", username: "preserved_handle", homebase: "Kingston")
        let id = try XCTUnwrap(store.sendMessage("Keep this conversation", to: "tristan"))
        let originals = store.state.seed.photos.map(\.id)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var seed = try XCTUnwrap(object["seed"] as? [String: Any])
        var messages = try XCTUnwrap(seed["messages"] as? [[String: Any]])
        let index = try XCTUnwrap(messages.firstIndex { $0["id"] as? String == id })
        messages[index]["attachment"] = ["filename": "Chat/future.dat", "kind": "future-kind"]
        seed["messages"] = messages; object["seed"] = seed
        try JSONSerialization.data(withJSONObject: object).write(to: url)
        let restored = AppStore(persistenceURL: url)
        XCTAssertEqual(restored.me.username, "preserved_handle")
        XCTAssertEqual(restored.state.seed.photos.map(\.id), originals)
        XCTAssertEqual(restored.messages(with: "tristan").last?.text, "Keep this conversation")
        XCTAssertNil(restored.messages(with: "tristan").last?.attachment)
    }

}
