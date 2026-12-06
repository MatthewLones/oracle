import XCTest
@testable import MyApp

@MainActor final class IntegrationTests: XCTestCase {
    private func folder() -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }
    private func file(_ string: String, name: String = "conversations.json", in root: URL) throws -> URL {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appending(path: name); try Data(string.utf8).write(to: url); return url
    }
    private let claude = #"[{"uuid":"chat","name":"A good day","chat_messages":[{"uuid":"human","sender":"human","text":"A lake walk helped me slow down.","created_at":"2026-12-06T10:00:00.123Z"},{"uuid":"ai","sender":"assistant","text":"I am an invented assistant claim."}]}]"#
    func testAllReferenceProvidersAndFilesAreAvailable() {
        XCTAssertEqual(IntegrationProvider.allCases.count, 20)
        XCTAssertEqual(Set(IntegrationProvider.allCases.map(\.name)), ["ChatGPT", "Claude", "Meta AI", "Gemini", "Grok", "Instagram", "LinkedIn", "X", "Facebook", "Notion", "Obsidian", "Google Docs", "Apple Notes", "Evernote", "Journals & files", "Google Calendar", "Apple Calendar", "Outlook Calendar", "Apple Reminders", "Todoist"])
    }
    func testClaudeImportPersistsDeduplicatesAndStaysWithItsAccount() async throws {
        let root = folder(), source = try file(claude, in: root)
        let directory = root.appending(path: "library"), library = IntegrationLibrary(directory: directory)
        try await library.importFiles([source], provider: .claude, ownerID: "matt")
        try await library.importFiles([source], provider: .claude, ownerID: "matt")
        let restored = IntegrationLibrary(directory: directory)
        let items = await restored.items(provider: .claude, ownerID: "matt")
        XCTAssertEqual(items.count, 1)
        XCTAssertNotNil(items.first?.date)
        XCTAssertEqual(items.first?.text, "A lake walk helped me slow down.")
        XCTAssertEqual(restored.connection(.claude, ownerID: "matt")?.itemCount, 1)
        XCTAssertTrue(restored.connections(ownerID: "evan").isEmpty)
        XCTAssertEqual(restored.callContext(ownerID: "matt").first?.text, items.first?.text)
        XCTAssertTrue(restored.callContext(ownerID: "evan").isEmpty)
        XCTAssertFalse(items.contains { $0.text.contains("invented assistant") })
        let raw = try FileManager.default.subpathsOfDirectory(atPath: directory.path).filter { $0.hasSuffix(".source") }
        XCTAssertEqual(raw.count, 2, "Keep original exports separately from the deduplicated text index.")
    }
    func testChatGPTOnlyIndexesCallerMessagesAndFailedImportDoesNotReplaceData() async throws {
        let root = folder(), directory = root.appending(path: "library")
        let json = #"[{"id":"chat","title":"Home","mapping":{"a":{"message":{"author":{"role":"user"},"content":{"parts":["Home is a long meal with my friends."]}}},"b":{"message":{"author":{"role":"assistant"},"content":{"parts":["Assistant biography that is not the user."]}}}}}]"#
        let source = try file(json, in: root), library = IntegrationLibrary(directory: directory)
        try await library.importFiles([source], provider: .chatgpt, ownerID: "matt")
        let before = try Data(contentsOf: directory.appending(path: "index.json"))
        let broken = try file("invalid json", name: "broken.json", in: root)
        do { try await library.importFiles([broken], provider: .chatgpt, ownerID: "matt"); XCTFail("A malformed import must fail.") } catch {}
        XCTAssertEqual(try Data(contentsOf: directory.appending(path: "index.json")), before)
        let items = await library.items(provider: .chatgpt, ownerID: "matt")
        XCTAssertEqual(items.count, 1); XCTAssertTrue(items.first?.text.contains("long meal") == true)
        XCTAssertFalse(items.contains { $0.text.contains("Assistant biography") })
        XCTAssertEqual(try String(contentsOf: source, encoding: .utf8), json)
    }
    func testInstagramJSONHTMLNotesAndICSHaveReadableProvenance() throws {
        var instagram = IntegrationFileParser(provider: .instagram)
        try instagram.read(Data(#"{"messages":[{"sender_name":"Matt","content":"Meet at the AGO?","timestamp_ms":1796551200000}]}"#.utf8), filename: "messages/thread/message_1.json")
        XCTAssertEqual(instagram.items.first?.text, "Matt: Meet at the AGO?")
        XCTAssertEqual(instagram.items.first?.source, "messages/thread/message_1.json")
        try instagram.read(Data(#"{"messages":[{"sender_name":"Matt","content":"Meet at the AGO?","timestamp_ms":1796551201000}]}"#.utf8), filename: "messages/thread/message_1.json")
        XCTAssertEqual(Set(instagram.items.map(\.id)).count, 2, "Repeated messages at different times remain distinct.")
        try instagram.read(Data(#"[{"media":[{"uri":"photo.jpg","title":"An afternoon by the lake"}]}]"#.utf8), filename: "posts/posts_1.json")
        XCTAssertTrue(instagram.items.contains { $0.text == "An afternoon by the lake" })
        var notes = IntegrationFileParser(provider: .notion)
        try notes.read(Data("<script>DO NOT IMPORT</script><h1>A note</h1><p>Friends &amp; family.</p>".utf8), filename: "note.html")
        XCTAssertTrue(notes.items.first?.text.contains("Friends & family.") == true)
        XCTAssertFalse(notes.items.first?.text.contains("DO NOT IMPORT") == true)
        var calendar = IntegrationFileParser(provider: .googleCalendar)
        try calendar.read(Data("BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:one\r\nSUMMARY:Walk\r\nDTSTART:20261206T120000Z\r\nLOCATION:Toronto\r\nEND:VEVENT\r\nEND:VCALENDAR".utf8), filename: "calendar.ics")
        XCTAssertEqual(calendar.items.first?.title, "Walk")
        XCTAssertTrue(calendar.items.first?.text.contains("Toronto") == true)
    }
    func testDemoIsExcludedFromCallContextAndToggleAndRemovalPersist() async throws {
        let root = folder(), library = IntegrationLibrary(directory: root)
        try await library.importItems(IntegrationLibrary.demoItems(.claude), provider: .claude, ownerID: "matt", demo: true)
        XCTAssertTrue(library.callContext(ownerID: "matt").isEmpty)
        let real = IntegrationItem(id: "real", title: "A real note", text: "I make time for my family.", source: "journal.md")
        try await library.importItems([real], provider: .claude, ownerID: "matt")
        XCTAssertEqual(library.callContext(ownerID: "matt").first?.id, "real")
        try library.setEnabled(false, provider: .claude, ownerID: "matt")
        XCTAssertTrue(IntegrationLibrary(directory: root).callContext(ownerID: "matt").isEmpty)
        try await library.importItems([real], provider: .instagram, ownerID: "evan")
        try library.remove(.claude, ownerID: "matt")
        XCTAssertTrue(library.connections(ownerID: "matt").isEmpty)
        XCTAssertEqual(library.connections(ownerID: "evan").count, 1)
    }
    func testOnlyEnabledOwnImportsEnterLiveCallPayload() async throws {
        let root = folder(), store = AppStore(persistenceURL: root.appending(path: "state.json"), seed: AppStore.loadSeed())
        let owner = store.me.id
        let note = IntegrationItem(id: "mine", title: "My idea", text: "I want to learn pottery.", source: "ideas.md")
        try await store.integrations.importItems([note], provider: .notion, ownerID: owner)
        try await store.integrations.importItems([IntegrationItem(id: "secret", title: "Other", text: "OTHER ACCOUNT SECRET", source: "other.txt")], provider: .files, ownerID: "other")
        try await store.integrations.importItems(IntegrationLibrary.demoItems(.instagram), provider: .instagram, ownerID: owner, demo: true)
        let payload = OracleCallContext.make(store: store)
        XCTAssertEqual(payload.importedContext.count, 1)
        XCTAssertEqual(payload.importedContext.first?.text, note.text)
        XCTAssertFalse(String(describing: payload.payload).contains("OTHER ACCOUNT SECRET"))
    }
    func testZIPImportsTextWithoutExtractingPathsAndRejectsTraversal() throws {
        let root = folder(); try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let archive = root.appending(path: "claude.zip")
        try Data(base64Encoded: "UEsDBBQAAAAIAPJwhl2rLVDWVgAAAFwAAAASAAAAY29udmVyc2F0aW9ucy5qc29uDcpBCoAwDAXRq5SsxQN05x3cSZGgX1NsKzRVBPHuZjcDb3qpcAZ5Guoi8QZ1tAi3OUOVdyj56SVFWVENyZW5GGl4mu0ocIkPuA1I6lK0lDOjpy984QdQSwMEFAAAAAgA8nCGXSZR9Rc6AAAAOQAAAAkAAABjaGF0Lmh0bWwFwYEJACEIBdBV/gTXAhE0ipgHgWmkB41/79XduoEiZiRZgpXmQjrksn5D8B5fYFKVA3ZLufnUstsPUEsBAhQDFAAAAAgA8nCGXastUNZWAAAAXAAAABIAAAAAAAAAAAAAAIABAAAAAGNvbnZlcnNhdGlvbnMuanNvblBLAQIUAxQAAAAIAPJwhl0mUfUXOgAAADkAAAAJAAAAAAAAAAAAAACAAYYAAABjaGF0Lmh0bWxQSwUGAAAAAAIAAgB3AAAA5wAAAAAA")!.write(to: archive)
        let good = try IntegrationFileParser.prepare([archive], provider: .claude, staging: root.appending(path: "good"))
        XCTAssertEqual(good.items.first?.text, "The lake feels like home.")
        XCTAssertEqual(good.items.count, 1)
        let unsafe = root.appending(path: "unsafe.zip")
        try Data(base64Encoded: "UEsDBBQAAAAIAHBvhl2rLVDWVgAAAFwAAAAOAAAALi4vZXNjYXBlLmpzb24NykEKgDAMBdGrlKzFA3TnHdxJkaBfU2wrNFUE8e5mNwNveqlwBnka6iLxBnW0CLc5Q5V3KPnpJUVZUQ3JlbkYaXia7ShwiQ+4DUjqUrSUM6OnL3zhB1BLAQIUAxQAAAAIAHBvhl2rLVDWVgAAAFwAAAAOAAAAAAAAAAAAAACAAQAAAAAuLi9lc2NhcGUuanNvblBLBQYAAAAAAQABADwAAACCAAAAAAA=")!.write(to: unsafe)
        XCTAssertThrowsError(try IntegrationFileParser.prepare([unsafe], provider: .claude, staging: root.appending(path: "bad")))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appending(path: "escape.json").path))
    }

}
