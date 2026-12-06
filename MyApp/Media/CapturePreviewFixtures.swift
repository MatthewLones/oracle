#if DEBUG
import AVFoundation
import CoreVideo
import UIKit

/// Explicit UI-test fixtures exercise the normal review/save paths without camera or microphone hardware.
/// None of this generator or its launch-argument handling is compiled into Release builds.
@MainActor
enum CapturePreviewFixtures {
    enum Kind: String, CaseIterable { case photo, video, audio }

    static var requestedKind: Kind? {
        Kind.allCases.first { ProcessInfo.processInfo.arguments.contains("--capture-fixture-\($0.rawValue)") }
    }

    static func photo() -> UIImage { frame(progress: 0.35, size: CGSize(width: 720, height: 1280)) }

    static func audio() throws -> URL {
        let url = temporaryURL(extension: "m4a")
        do {
            let sampleRate = 44_100.0
            var file: AVAudioFile? = try AVAudioFile(forWriting: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: 1
            ])
            guard let format = file?.processingFormat,
                  let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(sampleRate * 6)),
                  let samples = buffer.floatChannelData?[0] else { throw CaptureFailure.unavailable }
            buffer.frameLength = buffer.frameCapacity
            for index in 0..<Int(buffer.frameLength) {
                let time = Double(index) / sampleRate
                let fade = min(1, time * 10, (6 - time) * 10)
                let phrase = 0.12 + 0.88 * pow(max(0, sin(time * .pi * 0.75)), 2)
                let syllable = 0.35 + 0.65 * abs(sin(time * .pi * 3.2))
                let envelope = fade * phrase * syllable
                samples[index] = Float(sin(time * 2 * .pi * 330) * 0.12 * envelope)
            }
            try file?.write(from: buffer)
            file = nil // Finalize the AAC container before the normal player opens it.
            return url
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    static func video() async throws -> URL {
        let url = temporaryURL(extension: "mov")
        let width = 360
        let height = 640
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ])
        guard writer.canAdd(input) else { throw CaptureFailure.unavailable }
        writer.add(input)
        do {
            guard writer.startWriting() else { throw writer.error ?? CaptureFailure.unavailable }
            writer.startSession(atSourceTime: .zero)
            for index in 0..<72 {
                try Task.checkCancellation()
                while !input.isReadyForMoreMediaData {
                    guard writer.status == .writing else { throw writer.error ?? CaptureFailure.unavailable }
                    try await Task.sleep(nanoseconds: 2_000_000)
                }
                guard let pool = adaptor.pixelBufferPool else { throw CaptureFailure.unavailable }
                var pixelBuffer: CVPixelBuffer?
                guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixelBuffer) == kCVReturnSuccess,
                      let pixelBuffer else { throw CaptureFailure.unavailable }
                CVPixelBufferLockBaseAddress(pixelBuffer, [])
                let image = frame(progress: Double(index) / 71, size: CGSize(width: CGFloat(width), height: CGFloat(height)))
                guard let context = CGContext(data: CVPixelBufferGetBaseAddress(pixelBuffer), width: width, height: height,
                                              bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue),
                      let cgImage = image.cgImage else {
                    CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
                    throw CaptureFailure.unavailable
                }
                context.draw(cgImage, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
                CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
                guard adaptor.append(pixelBuffer, withPresentationTime: CMTime(value: Int64(index), timescale: 12)) else {
                    throw writer.error ?? CaptureFailure.unavailable
                }
            }
            input.markAsFinished()
            await writer.finishWriting()
            guard writer.status == .completed else { throw writer.error ?? CaptureFailure.unavailable }
            return url
        } catch {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    private static func temporaryURL(extension suffix: String) -> URL {
        FileManager.default.temporaryDirectory.appending(path: "capture-fixture-\(UUID().uuidString).\(suffix)")
    }

    private static func frame(progress: Double, size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let bounds = CGRect(origin: .zero, size: size)
            UIColor(red: 0.46, green: 0.68, blue: 0.83, alpha: 1).setFill()
            renderer.fill(bounds)
            UIColor(red: 0.13, green: 0.34, blue: 0.28, alpha: 1).setFill()
            renderer.fill(CGRect(x: 0, y: size.height * 0.56, width: size.width, height: size.height * 0.44))
            UIColor(red: 0.88, green: 0.81, blue: 0.63, alpha: 1).setFill()
            renderer.fill(CGRect(x: size.width * 0.42, y: size.height * 0.56, width: size.width * 0.16, height: size.height * 0.44))
            UIColor(red: 0.98, green: 0.87, blue: 0.48, alpha: 1).setFill()
            renderer.cgContext.fillEllipse(in: CGRect(x: size.width * (0.08 + 0.68 * progress), y: size.height * 0.16,
                                                     width: size.width * 0.21, height: size.width * 0.21))
        }
    }
}
#endif
