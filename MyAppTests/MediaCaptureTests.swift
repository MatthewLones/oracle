import AVFoundation
import CoreImage
import CoreMedia
import UIKit
import XCTest
@testable import MyApp

@MainActor
final class MediaCaptureTests: XCTestCase {
    private let pixelContext = CIContext()
    func testHoldZoomIsContinuousReversibleAndBounded() {
        XCTAssertEqual(CaptureCamera.zoomForDrag(0, origin: 1), 1)
        XCTAssertEqual(CaptureCamera.zoomForDrag(140, origin: 1), 2, accuracy: 0.001)
        XCTAssertEqual(CaptureCamera.zoomForDrag(280, origin: 1), 4, accuracy: 0.001)
        XCTAssertEqual(CaptureCamera.zoomForDrag(140, origin: 2), 4, accuracy: 0.001)
        XCTAssertEqual(CaptureCamera.zoomForDrag(-140, origin: 2), 1, accuracy: 0.001)
        XCTAssertEqual(CaptureCamera.zoomForDrag(1000, origin: 1), 6)
        XCTAssertEqual(CaptureCamera.zoomForDrag(-1000, origin: 1), 1)
    }

    func testNoteFirstParagraphIsTitleAndRemainingTextIsBody() throws {
        let text = "A title\nThe body of the note.\nAnother paragraph."
        let styled = NoteTypography.text(text, bodySize: 20)
        let title = try XCTUnwrap(styled.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
        let bodyIndex = (text as NSString).range(of: "The body").location
        let body = try XCTUnwrap(styled.attribute(.font, at: bodyIndex, effectiveRange: nil) as? UIFont)
        XCTAssertEqual(title.pointSize, 30)
        XCTAssertTrue(title.fontDescriptor.symbolicTraits.contains(.traitBold))
        XCTAssertEqual(body.pointSize, 20)
        XCTAssertFalse(body.fontDescriptor.symbolicTraits.contains(.traitBold))
        XCTAssertEqual(styled.string, text)
    }

    func testSelectedNoteSizeIsPreservedInRenderedImage() {
        let text = "A title\n" + String(repeating: "A body paragraph with enough words to fill several lines.\n", count: 18)
        let small = NoteCardRenderer.image(text: text, fontSize: 17)
        let large = NoteCardRenderer.image(text: text, fontSize: 28)
        XCTAssertEqual(small.size.width, 1080)
        XCTAssertEqual(large.size.width, small.size.width)
        XCTAssertGreaterThan(large.size.height, small.size.height)
    }

    func testNoteDraftSurvivesReopeningWithoutPublishingOrChangingAnotherDay() throws {
        let name = "MediaCaptureTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let date = Date(timeIntervalSince1970: 1_796_400_000)
        let next = try XCTUnwrap(JournalCalendar.calendar.date(byAdding: .day, value: 1, to: date))
        NoteDraftStore(defaults: defaults).save("An unfinished title\nStill writing.", ownerID: "test-owner", date: date)
        XCTAssertEqual(NoteDraftStore(defaults: defaults).text(ownerID: "test-owner", date: date), "An unfinished title\nStill writing.")
        XCTAssertEqual(NoteDraftStore(defaults: defaults).text(ownerID: "test-owner", date: next), "")
        XCTAssertEqual(NoteDraftStore(defaults: defaults).text(ownerID: "other-owner", date: date), "")
        NoteDraftStore(defaults: defaults).clear(ownerID: "test-owner", date: date)
        XCTAssertEqual(NoteDraftStore(defaults: defaults).text(ownerID: "test-owner", date: date), "")
    }

    func testSplitCompositionMatchesPreviewAndSwappingPrimarySwapsTheHalves() {
        let red = CIImage(color: CIColor(red: 1, green: 0, blue: 0)).cropped(to: CGRect(x: 0, y: 0, width: 80, height: 120))
        let blue = CIImage(color: CIColor(red: 0, green: 0, blue: 1)).cropped(to: CGRect(x: 0, y: 0, width: 120, height: 80))
        let size = CGSize(width: 100, height: 160)
        let split = CaptureFrameCompositor.image(primary: red, secondary: blue, size: size)
        let swapped = CaptureFrameCompositor.image(primary: blue, secondary: red, size: size)
        XCTAssertEqual(split.extent, CGRect(origin: .zero, size: size))
        XCTAssertGreaterThan(pixel(split, at: CGPoint(x: 50, y: 120))[0], 240)
        XCTAssertGreaterThan(pixel(split, at: CGPoint(x: 50, y: 40))[2], 240)
        XCTAssertGreaterThan(pixel(swapped, at: CGPoint(x: 50, y: 120))[2], 240)
        XCTAssertGreaterThan(pixel(swapped, at: CGPoint(x: 50, y: 40))[0], 240)
    }

    /// Generated color buffers and PCM only: no camera, microphone, permissions, or device media access.
    func testOneMovieKeepsAudioAndMonotonicFramesAcrossRepeatedPrimarySwitches() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "writer-test-\(UUID().uuidString).mov")
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try CaptureMovieWriter(url: url, size: CGSize(width: 160, height: 240))
        let red = try makeFrame(CIColor(red: 1, green: 0, blue: 0))
        let blue = try makeFrame(CIColor(red: 0, green: 0, blue: 1))
        for index in 0..<60 {
            let time = CMTime(value: Int64(index), timescale: 30)
            let first = (index / 5).isMultiple(of: 2) ? red : blue
            let second = (index / 5).isMultiple(of: 2) ? blue : red
            var attempts = 0
            while try !writer.appendVideo(first, secondary: (20..<40).contains(index) ? second : nil, at: time) {
                attempts += 1
                if attempts > 1000 { writer.cancel(); XCTFail("The generated video encoder did not become ready."); return }
                try await Task.sleep(nanoseconds: 2_000_000)
            }
            try writer.appendAudio(makeAudioSample(startFrame: index * 1470, frameCount: 1470))
        }
        let saved: URL = try await withCheckedThrowingContinuation { continuation in
            writer.finish { continuation.resume(with: $0) }
        }
        XCTAssertEqual(saved, url)
        let movie = XCTAttachment(contentsOfFile: saved)
        movie.name = "Generated-Continuous-Camera-Switches.mov"
        movie.lifetime = .keepAlways
        add(movie)
        let asset = AVURLAsset(url: saved)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(videoTracks.count, 1, "Every camera switch must stay in one video track.")
        XCTAssertEqual(audioTracks.count, 1, "Camera switches must preserve the continuous microphone track.")
        let audioTrack = try XCTUnwrap(audioTracks.first)
        let audioRange = try await audioTrack.load(.timeRange)
        XCTAssertGreaterThan(audioRange.duration.seconds, 1.9, "A present but mostly empty audio track is insufficient.")
        XCTAssertLessThan(audioRange.duration.seconds, 2.1)
        let audioReader = try AVAssetReader(asset: asset)
        let pcm = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM])
        audioReader.add(pcm)
        XCTAssertTrue(audioReader.startReading())
        var decodedSamples = 0
        var firstAudioTime = CMTime.invalid
        var lastAudioEnd = CMTime.invalid
        while let sample = pcm.copyNextSampleBuffer() {
            let time = CMSampleBufferGetPresentationTimeStamp(sample)
            if !firstAudioTime.isValid { firstAudioTime = time }
            lastAudioEnd = CMTimeAdd(time, CMSampleBufferGetDuration(sample))
            decodedSamples += CMSampleBufferGetNumSamples(sample)
        }
        XCTAssertEqual(audioReader.status, .completed)
        XCTAssertGreaterThanOrEqual(decodedSamples, 85_995, "Almost all 88,200 generated PCM samples must survive.")
        XCTAssertLessThan(decodedSamples, 92_610)
        XCTAssertGreaterThan(CMTimeSubtract(lastAudioEnd, firstAudioTime).seconds, 1.9)
        let duration = try await asset.load(.duration).seconds
        XCTAssertGreaterThan(duration, 1.8)
        XCTAssertLessThan(duration, 2.3)
        let videoTrack = try XCTUnwrap(videoTracks.first)
        let reader = try AVAssetReader(asset: asset)
        // Decode display frames; compressed readers can also return codec/edit samples.
        let output = AVAssetReaderTrackOutput(track: videoTrack,
            outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        XCTAssertTrue(reader.startReading())
        var previous = CMTime.invalid
        var frames = 0
        while let sample = output.copyNextSampleBuffer() {
            let time = CMSampleBufferGetPresentationTimeStamp(sample)
            if previous.isValid { XCTAssertGreaterThan(CMTimeCompare(time, previous), 0) }
            XCTAssertEqual(time.seconds, Double(frames) / 30, accuracy: 0.001)
            let decoded = try XCTUnwrap(CMSampleBufferGetImageBuffer(sample))
            let image = CIImage(cvPixelBuffer: decoded)
            let top = pixel(image, at: CGPoint(x: 80, y: 180))
            let bottom = pixel(image, at: CGPoint(x: 80, y: 60))
            let redPrimary = (frames / 5).isMultiple(of: 2)
            XCTAssertGreaterThan(top[redPrimary ? 0 : 2], 200, "Frame \(frames) must show the selected primary camera color.")
            XCTAssertLessThan(top[redPrimary ? 2 : 0], 60)
            let redSecondary = (20..<40).contains(frames) ? !redPrimary : redPrimary
            XCTAssertGreaterThan(bottom[redSecondary ? 0 : 2], 200, "Split layout must preserve the second camera's actual pixels.")
            XCTAssertLessThan(bottom[redSecondary ? 2 : 0], 60)
            previous = time
            frames += 1
        }
        XCTAssertEqual(reader.status, .completed)
        XCTAssertEqual(frames, 60)
    }

    private func pixel(_ image: CIImage, at point: CGPoint) -> [UInt8] {
        var value = [UInt8](repeating: 0, count: 4)
        pixelContext.render(image, toBitmap: &value, rowBytes: 4,
                           bounds: CGRect(origin: point, size: CGSize(width: 1, height: 1)), format: .RGBA8,
                           colorSpace: CGColorSpaceCreateDeviceRGB())
        return value
    }

    private func makeFrame(_ color: CIColor) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(kCFAllocatorDefault, 96, 128, kCVPixelFormatType_32BGRA,
                                        [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
        XCTAssertEqual(status, kCVReturnSuccess)
        let result = try XCTUnwrap(buffer)
        CIContext().render(CIImage(color: color).cropped(to: CGRect(x: 0, y: 0, width: 96, height: 128)), to: result)
        return result
    }

    private func makeAudioSample(startFrame: Int, frameCount: Int) throws -> CMSampleBuffer {
        var asbd = AudioStreamBasicDescription(mSampleRate: 44_100, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, mBytesPerPacket: 4,
            mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0)
        var format: CMAudioFormatDescription?
        XCTAssertEqual(CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &asbd,
            layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &format), noErr)
        let description = try XCTUnwrap(format)
        var block: CMBlockBuffer?
        XCTAssertEqual(CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil,
            blockLength: frameCount * 4, blockAllocator: kCFAllocatorDefault, customBlockSource: nil,
            offsetToData: 0, dataLength: frameCount * 4, flags: 0, blockBufferOut: &block), kCMBlockBufferNoErr)
        let data = try XCTUnwrap(block)
        XCTAssertEqual(CMBlockBufferAssureBlockMemory(data), kCMBlockBufferNoErr)
        let values = (0..<frameCount).map { Float(sin(Double(startFrame + $0) * 2 * .pi * 330 / 44_100) * 0.1) }
        values.withUnsafeBytes { bytes in
            XCTAssertEqual(CMBlockBufferReplaceDataBytes(with: bytes.baseAddress!, blockBuffer: data,
                                                        offsetIntoDestination: 0, dataLength: bytes.count), kCMBlockBufferNoErr)
        }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 44_100),
            presentationTimeStamp: CMTime(value: Int64(startFrame), timescale: 44_100), decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        XCTAssertEqual(CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: data,
            formatDescription: description, sampleCount: frameCount, sampleTimingEntryCount: 1,
            sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sample), noErr)
        return try XCTUnwrap(sample)
    }

}
