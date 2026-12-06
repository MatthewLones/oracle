import AVFoundation
import ImageIO
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import XCTest
@testable import MyApp

@MainActor
final class MessageMediaTests: XCTestCase {
    private func animatedGIF() throws -> Data {
        let data = NSMutableData()
        let output = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, 2, nil))
        CGImageDestinationSetProperties(output, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for color in [UIColor.red, UIColor.blue] {
            let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { renderer in
                color.setFill(); renderer.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
            }
            CGImageDestinationAddImage(output, try XCTUnwrap(image.cgImage),
                                      [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1]] as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(output))
        return data as Data
    }

    func testGIFImportPreservesAnimationBytesAndDoesNotCreateJournalPosts() throws {
        let data = try animatedGIF()
        XCTAssertTrue(ChatGIFDecoder.isAnimatedGIF(data))
        let decoded = try XCTUnwrap(ChatGIFDecoder.decode(data))
        XCTAssertEqual(decoded.images?.count, 2)
        let attachment = try ChatPickedAttachment.data(data, .gif, "gif").persist(using: MediaLibrary.shared)
        let file = try XCTUnwrap(MediaLibrary.shared.url(for: attachment.filename))
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertEqual(try Data(contentsOf: file), data)
        let stateURL = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).appending(path: "chat.json")
        defer { try? FileManager.default.removeItem(at: stateURL.deletingLastPathComponent()) }
        let store = AppStore(persistenceURL: stateURL)
        let originalPosts = store.state.seed.photos
        let id = try XCTUnwrap(store.sendMessage("", to: "tristan", replyToPhotoID: "tristan-reflection-2026-12-03", attachment: attachment))
        XCTAssertEqual(store.state.seed.photos, originalPosts)
        let restored = AppStore(persistenceURL: stateURL)
        let sent = try XCTUnwrap(restored.messages(with: "tristan").first(where: { $0.id == id }))
        XCTAssertEqual(sent.attachment?.kind, .gif)
        XCTAssertEqual(sent.replyToPhotoID, "tristan-reflection-2026-12-03")
        XCTAssertEqual(sent.attachment?.filename, attachment.filename)
    }

    func testStaticImagesAreNotAcceptedAsAnimatedGIFs() throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { renderer in
            UIColor.green.setFill(); renderer.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        let png = try XCTUnwrap(image.pngData())
        XCTAssertFalse(ChatGIFDecoder.isAnimatedGIF(png))
        XCTAssertThrowsError(try MediaLibrary.shared.storeChatMedia(png, kind: .gif))
        XCTAssertNil(ChatGIFDecoder.decode(png))
    }

    func testVoiceTemporaryDiscardDoesNotDeleteSentAttachmentAndTranscriptionUpdatesLater() throws {
        let temporary = try CapturePreviewFixtures.audio()
        let audio = CaptureAudio()
        audio.recordingURL = temporary
        let attachment = try ChatPickedAttachment.file(temporary, .audio).persist(using: MediaLibrary.shared)
        let persisted = try XCTUnwrap(MediaLibrary.shared.url(for: attachment.filename))
        defer { try? FileManager.default.removeItem(at: persisted) }
        let before = try Data(contentsOf: persisted)
        audio.discard()
        XCTAssertFalse(FileManager.default.fileExists(atPath: temporary.path))
        XCTAssertEqual(try Data(contentsOf: persisted), before)
        let stateURL = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).appending(path: "chat.json")
        defer { try? FileManager.default.removeItem(at: stateURL.deletingLastPathComponent()) }
        let store = AppStore(persistenceURL: stateURL)
        let id = try XCTUnwrap(store.sendMessage("", to: "jiv", attachment: attachment))
        XCTAssertNil(store.messages(with: "jiv").first(where: { $0.id == id })?.attachment?.transcription)
        store.updateMessageTranscription("A real asynchronous result", messageID: id)
        let restored = AppStore(persistenceURL: stateURL)
        XCTAssertEqual(restored.messages(with: "jiv").first(where: { $0.id == id })?.attachment?.transcription, "A real asynchronous result")
    }

    func testLegacyMessagesRemainReadableWithoutAttachmentFields() throws {
        let old: [String: Any] = ["id": "old", "senderID": "evan", "recipientID": "jiv", "text": "Saved message", "date": 0]
        let message = try JSONDecoder().decode(ChatMessage.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertEqual(message.text, "Saved message")
        XCTAssertNil(message.attachment)
        var future = old
        future["attachment"] = ["filename": "future", "kind": "future-kind"]
        let tolerant = try JSONDecoder().decode(ChatMessage.self, from: JSONSerialization.data(withJSONObject: future))
        XCTAssertEqual(tolerant.id, "old")
        XCTAssertNil(tolerant.attachment)
    }

    func testOutgoingVoiceWaveformRendersVisibleInkInLightAndDark() throws {
        for scheme in [ColorScheme.light, .dark] {
            let content = ChatVoiceWaveform(samples: Array(repeating: 0.8, count: 64), ink: JournalStyle.background)
                .frame(width: 128, height: 32).background(Color.primary).environment(\.colorScheme, scheme)
            let renderer = ImageRenderer(content: content)
            renderer.scale = 1
            let image = try XCTUnwrap(renderer.uiImage?.cgImage)
            var pixels = [UInt8](repeating: 0, count: 128 * 32 * 4)
            try pixels.withUnsafeMutableBytes { bytes in
                let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: 128, height: 32,
                    bitsPerComponent: 8, bytesPerRow: 128 * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.draw(image, in: CGRect(x: 0, y: 0, width: 128, height: 32))
            }
            // Sample the center of a bar and the bubble above it. The previous
            // semantic-primary drawing made these pixels the same color.
            let bar = Double(pixels[(16 * 128 + 4) * 4])
            let background = Double(pixels[(1 * 128 + 4) * 4])
            XCTAssertGreaterThan(abs(bar - background), 150, "Outgoing waveform lost contrast in \(scheme)")
            let attachment = XCTAttachment(image: UIImage(cgImage: image))
            attachment.name = "Voice-waveform-\(scheme)"; attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

}
