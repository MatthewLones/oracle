import UIKit
import XCTest
@testable import MyApp

@MainActor
final class ProfileAvatarStorageTests: XCTestCase {
    private func image(_ color: UIColor, size: CGSize = CGSize(width: 1600, height: 2400)) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            color.setFill(); context.fill(CGRect(origin: .zero, size: size))
        }
    }

    private func own(_ filename: String) throws -> URL {
        let file = try XCTUnwrap(MediaLibrary.shared.url(for: filename))
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        return file
    }

    func testAvatarStorageNormalizesOrientationAndBoundsSquarePixels() throws {
        let source = try XCTUnwrap(image(.red).cgImage)
        let rotated = UIImage(cgImage: source, scale: 1, orientation: .left)
        let name = try MediaLibrary.shared.storeProfileAvatar(rotated)
        XCTAssertTrue(name.hasPrefix("ProfileAvatars/"))
        let file = try own(name)
        let stored = try XCTUnwrap(UIImage(contentsOfFile: file.path))
        XCTAssertEqual(stored.imageOrientation, .up)
        XCTAssertEqual(stored.cgImage?.width, 1024)
        XCTAssertEqual(stored.cgImage?.height, 1024)
    }

    func testAvatarReplacementPreservesEarlierFileAndAllJournalContent() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let journal = directory.appending(path: "journal.json")
        let store = AppStore(persistenceURL: journal)
        store.updateProfile(name: "Keep my name", username: "keep_handle", homebase: "Kingston")
        store.updateProfileAge(21)
        store.sendMessage("Keep this conversation", to: "tristan")
        // Compare with the already persisted journal; its existing ISO8601
        // encoding stores dates to whole seconds before any avatar mutation.
        let baseline = AppStore(persistenceURL: journal)
        let photos = baseline.state.seed.photos, messages = baseline.state.seed.messages
        let otherPeople = store.people.filter { $0.id != store.me.id }
        let first = try MediaLibrary.shared.storeProfileAvatar(image(.red))
        let firstFile = try own(first)
        let firstBytes = try Data(contentsOf: firstFile)
        XCTAssertTrue(store.updateProfileAvatar(first))
        let second = try MediaLibrary.shared.storeProfileAvatar(image(.blue))
        _ = try own(second)
        XCTAssertNotEqual(first, second)
        XCTAssertTrue(store.updateProfileAvatar(second))
        let restored = AppStore(persistenceURL: journal)
        XCTAssertEqual(restored.me.avatar, second)
        XCTAssertEqual(restored.me.name, "Keep my name")
        XCTAssertEqual(restored.me.username, "keep_handle")
        XCTAssertEqual(restored.me.homebase, "Kingston")
        XCTAssertEqual(restored.me.age, 21)
        XCTAssertEqual(restored.state.seed.photos, photos)
        XCTAssertEqual(restored.state.seed.messages, messages)
        XCTAssertEqual(restored.people.filter { $0.id != restored.me.id }, otherPeople)
        XCTAssertEqual(try Data(contentsOf: firstFile), firstBytes)
    }

    func testMissingOrUnreadableAvatarDoesNotChangeProfile() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let store = AppStore(persistenceURL: directory.appending(path: "journal.json"))
        let person = store.me
        XCTAssertFalse(store.updateProfileAvatar("ProfileAvatars/missing.jpg"))
        XCTAssertFalse(store.updateProfileAvatar("../journal-state.json"))
        let invalid = "ProfileAvatars/\(UUID().uuidString).jpg"
        let file = try MediaLibrary.destination(for: invalid)
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        try Data("unreadable image".utf8).write(to: file)
        XCTAssertFalse(store.updateProfileAvatar(invalid))
        XCTAssertEqual(store.me, person)
    }
}
