import AVFoundation
import CoreImage
import CoreVideo
import Foundation

/// Aspect-fill composition is shared by live capture and synthetic-frame unit tests.
enum CaptureFrameCompositor {
    static func image(primary: CIImage, secondary: CIImage? = nil, size: CGSize) -> CIImage {
        let bounds = CGRect(origin: .zero, size: size)
        guard let secondary else { return fit(primary, in: bounds) }
        let upper = CGRect(x: 0, y: size.height / 2, width: size.width, height: size.height / 2)
        let lower = CGRect(x: 0, y: 0, width: size.width, height: size.height / 2)
        return fit(primary, in: upper).composited(over: fit(secondary, in: lower)).cropped(to: bounds)
    }

    private static func fit(_ image: CIImage, in rect: CGRect) -> CIImage {
        let extent = image.extent
        guard extent.width > 0, extent.height > 0 else { return CIImage(color: .black).cropped(to: rect) }
        let scale = max(rect.width / extent.width, rect.height / extent.height)
        let normalized = image.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return normalized.transformed(by: CGAffineTransform(translationX: rect.midX - normalized.extent.width / 2,
                                                             y: rect.midY - normalized.extent.height / 2)).cropped(to: rect)
    }
}

/// One writer and one continuous capture-clock timeline survive every front/back switch.
/// All methods are confined to CaptureCamera's serial queue (or one serial test context).
final class CaptureMovieWriter {
    let url: URL
    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private let audio: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let size: CGSize
    private var started = false
    private var finished = false
    private var lastVideoTime = CMTime.invalid
    private var firstVideoTime = CMTime.invalid
    private var pendingAudio: [CMSampleBuffer] = []

    init(url: URL, size: CGSize = CGSize(width: 720, height: 1280)) throws {
        self.url = url
        self.size = size
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 4_000_000, AVVideoExpectedSourceFrameRateKey: 30, AVVideoAllowFrameReorderingKey: false]
        ])
        audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 96_000
        ])
        video.expectsMediaDataInRealTime = true
        audio.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height),
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]
        ])
        guard writer.canAdd(video), writer.canAdd(audio) else { throw CaptureFailure.unavailable }
        writer.add(video)
        writer.add(audio)
        guard writer.startWriting() else { throw writer.error ?? CaptureFailure.unavailable }
    }

    @discardableResult
    func appendVideo(_ primary: CVPixelBuffer, secondary: CVPixelBuffer? = nil, at time: CMTime) throws -> Bool {
        guard !finished, time.isValid, !time.isIndefinite else { return false }
        if lastVideoTime.isValid, CMTimeCompare(time, lastVideoTime) <= 0 { return false }
        if !started {
            writer.startSession(atSourceTime: time)
            firstVideoTime = time
            started = true
        }
        guard writer.status == .writing else { throw writer.error ?? CaptureFailure.unavailable }
        try drainAudio()
        guard video.isReadyForMoreMediaData, let pool = adaptor.pixelBufferPool else { return false }
        var destination: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &destination) == kCVReturnSuccess,
              let destination else { return false }
        let image = CaptureFrameCompositor.image(primary: CIImage(cvPixelBuffer: primary),
                                                 secondary: secondary.map { CIImage(cvPixelBuffer: $0) }, size: size)
        context.render(image, to: destination, bounds: CGRect(origin: .zero, size: size), colorSpace: CGColorSpaceCreateDeviceRGB())
        guard adaptor.append(destination, withPresentationTime: time) else { throw writer.error ?? CaptureFailure.unavailable }
        lastVideoTime = time
        return true
    }

    func appendAudio(_ sample: CMSampleBuffer) throws {
        guard started, !finished, CMTimeCompare(CMSampleBufferGetPresentationTimeStamp(sample), firstVideoTime) >= 0 else { return }
        guard writer.status == .writing else { throw writer.error ?? CaptureFailure.unavailable }
        try drainAudio()
        guard pendingAudio.count < 128 else { throw CaptureWriterFailure.audioBackpressure }
        pendingAudio.append(sample)
        try drainAudio()
    }

    private func drainAudio() throws {
        while audio.isReadyForMoreMediaData, let sample = pendingAudio.first {
            guard audio.append(sample) else { throw writer.error ?? CaptureFailure.unavailable }
            pendingAudio.removeFirst()
        }
    }

    func finish(_ completion: @escaping @Sendable (Result<URL, Error>) -> Void) {
        guard !finished else { return }
        finished = true
        guard started else {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: url)
            completion(.failure(CaptureFailure.unavailable))
            return
        }
        video.markAsFinished()
        let drain = CaptureAudioFinishDrain(writer: writer, input: audio, pending: pendingAudio, url: url, completion: completion)
        pendingAudio = []
        drain.start()
    }

    func cancel() {
        guard !finished else { return }
        finished = true
        writer.cancelWriting()
        try? FileManager.default.removeItem(at: url)
    }
}


private enum CaptureWriterFailure: LocalizedError {
    case audioBackpressure
    var errorDescription: String? { "The audio encoder couldn't keep up with this recording. Please try again." }
}

/// After finish(), exclusive ownership of pending audio moves to this bounded background drain.
private final class CaptureAudioFinishDrain: @unchecked Sendable {
    private let queue = DispatchQueue(label: "journal.movie-finalize", qos: .userInitiated)
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private var pending: [CMSampleBuffer]
    private let url: URL
    private let completion: @Sendable (Result<URL, Error>) -> Void
    private let deadline = Date().addingTimeInterval(3)

    init(writer: AVAssetWriter, input: AVAssetWriterInput, pending: [CMSampleBuffer], url: URL,
         completion: @escaping @Sendable (Result<URL, Error>) -> Void) {
        self.writer = writer; self.input = input; self.pending = pending; self.url = url; self.completion = completion
    }
    func start() { queue.async { self.drain() } }
    private func drain() {
        guard writer.status == .writing else { fail(writer.error ?? CaptureFailure.unavailable); return }
        while input.isReadyForMoreMediaData, let sample = pending.first {
            guard input.append(sample) else { fail(writer.error ?? CaptureFailure.unavailable); return }
            pending.removeFirst()
        }
        if pending.isEmpty {
            input.markAsFinished()
            writer.finishWriting { [self] in
                if writer.status == .completed { completion(.success(url)) }
                else { fail(writer.error ?? CaptureFailure.unavailable) }
            }
        } else if Date() >= deadline { fail(CaptureWriterFailure.audioBackpressure) }
        else { queue.asyncAfter(deadline: .now() + 0.005) { self.drain() } }
    }
    private func fail(_ error: Error) {
        if writer.status == .writing { writer.cancelWriting() }
        try? FileManager.default.removeItem(at: url)
        completion(.failure(error))
    }
}
