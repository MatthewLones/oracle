import AVFoundation
import Foundation

/// Serializes file writes and audio conversion away from the interface thread.
final class OracleCallAudio: @unchecked Sendable {
    struct Tracks: Sendable { let microphone: URL; let assistant: URL; let duration: Double }
    var onMicrophone: (@Sendable (Data, Double) -> Void)?
    var onSpeakerLevel: (@Sendable (Double) -> Void)?
    var onFailure: (@Sendable () -> Void)?
    private let queue = DispatchQueue(label: "oracle.call.audio", qos: .userInitiated)
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let pcm = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 24000, channels: 1, interleaved: true)!
    private let playbackFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24000, channels: 1, interleaved: false)!
    private var inputConverter: AVAudioConverter?
    private var outputConverter: AVAudioConverter?
    private var microphone: TimedAudioTrack?
    private var assistant: TimedAudioTrack?
    private var running = false
    private var prepared = false
    private var inputTap = false
    private var outputTap = false
    private var queuedFrames = 0
    private var epoch: UInt64 = 0

    /// Build voice-processing I/O while the network handshake is in flight.
    /// No microphone tap, recording or playback starts during preparation.
    func prepare() async throws {
        try await withCheckedThrowingContinuation { (reply: CheckedContinuation<Void, Error>) in
            queue.async {
                do { try self.prepareGraph(); reply.resume() }
                catch { self.tearDown(); reply.resume(throwing: error) }
            }
        }
    }
    private func prepareGraph() throws {
        guard !prepared else { return }
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: playbackFormat)
        try engine.inputNode.setVoiceProcessingEnabled(true)
        // Voice-processing setup can restore the receiver route. Choose the
        // built-in speaker after that setup, before negotiating tap formats.
        let session = AVAudioSession.sharedInstance()
        try session.overrideOutputAudioPort(.speaker)
        let inputFormat = engine.inputNode.outputFormat(forBus: 0)
        let outputFormat = engine.mainMixerNode.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, outputFormat.sampleRate > 0,
              let input = AVAudioConverter(from: inputFormat, to: pcm),
              let output = AVAudioConverter(from: outputFormat, to: pcm) else { throw CaptureFailure.unavailable }
        inputConverter = input; outputConverter = output
        engine.prepare()
        prepared = true
    }

    func start(in folder: URL) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    self.epoch = mach_absolute_time()
                    self.microphone = try TimedAudioTrack(url: folder.appending(path: "microphone.caf"), format: self.pcm, epoch: self.epoch)
                    self.assistant = try TimedAudioTrack(url: folder.appending(path: "assistant.caf"), format: self.pcm, epoch: self.epoch)
                    try self.prepareGraph()
                    let inputFormat = self.engine.inputNode.outputFormat(forBus: 0)
                    let outputFormat = self.engine.mainMixerNode.outputFormat(forBus: 0)
                    self.running = true
                    self.engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, time in
                        guard let copy = Self.copy(buffer), let self else { return }
                        let hostTime = time.hostTime
                        self.queue.async { self.consume(copy, at: hostTime, microphone: true) }
                    }
                    self.inputTap = true
                    self.engine.mainMixerNode.installTap(onBus: 0, bufferSize: 1024, format: outputFormat) { [weak self] buffer, time in
                        guard let copy = Self.copy(buffer), let self else { return }
                        let hostTime = time.hostTime
                        self.queue.async { self.consume(copy, at: hostTime, microphone: false) }
                    }
                    self.outputTap = true
                    self.engine.prepare()
                    try self.engine.start()
                    // Starting Voice I/O can apply its route policy again.
                    try AVAudioSession.sharedInstance().overrideOutputAudioPort(.speaker)
                    self.player.play()
                    continuation.resume()
                } catch {
                    self.tearDown()
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func play(_ data: Data) {
        queue.async {
            guard self.running, data.count % 2 == 0, !data.isEmpty else { return }
            let count = data.count / 2
            guard self.queuedFrames + count <= 24000 * 8,
                  let buffer = AVAudioPCMBuffer(pcmFormat: self.playbackFormat, frameCapacity: AVAudioFrameCount(count)),
                  let channel = buffer.floatChannelData?[0] else { self.onFailure?(); return }
            buffer.frameLength = AVAudioFrameCount(count)
            data.withUnsafeBytes { raw in
                for index in 0..<count {
                    let bits = UInt16(raw[index * 2]) | UInt16(raw[index * 2 + 1]) << 8
                    channel[index] = Float(Int16(bitPattern: bits)) / 32768
                }
            }
            self.queuedFrames += count
            self.player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                guard let self else { return }
                self.queue.async { self.queuedFrames = max(0, self.queuedFrames - count) }
            }
        }
    }

    func stop() async -> Tracks? {
        await withCheckedContinuation { continuation in
            queue.async {
                let microphone = self.microphone, assistant = self.assistant
                self.tearDown()
                guard let microphone, let assistant else { continuation.resume(returning: nil); return }
                microphone.close(); assistant.close()
                continuation.resume(returning: Tracks(microphone: microphone.url, assistant: assistant.url,
                    duration: Double(max(microphone.frames, assistant.frames)) / 24000))
            }
        }
    }

    private func tearDown() {
        running = false
        engine.stop(); player.stop()
        if inputTap { engine.inputNode.removeTap(onBus: 0); inputTap = false }
        if outputTap { engine.mainMixerNode.removeTap(onBus: 0); outputTap = false }
        microphone?.close(); assistant?.close()
        queuedFrames = 0
    }

    private func consume(_ input: AVAudioPCMBuffer, at hostTime: UInt64, microphone isMicrophone: Bool) {
        guard running, let converter = isMicrophone ? inputConverter : outputConverter else { return }
        let capacity = AVAudioFrameCount(ceil(Double(input.frameLength) * 24000 / input.format.sampleRate)) + 16
        guard let converted = AVAudioPCMBuffer(pcmFormat: pcm, frameCapacity: capacity) else { return }
        var supplied = false
        var conversionError: NSError?
        let status = converter.convert(to: converted, error: &conversionError) { _, result in
            if supplied { result.pointee = .noDataNow; return nil }
            supplied = true; result.pointee = .haveData; return input
        }
        guard status != .error, conversionError == nil, converted.frameLength > 0,
              let samples = converted.int16ChannelData?[0] else { return }
        do {
            try (isMicrophone ? microphone : assistant)?.append(converted, at: hostTime)
        } catch { onFailure?(); return }
        let count = Int(converted.frameLength)
        var sum = 0.0
        for index in 0..<count { let value = Double(samples[index]) / 32768; sum += value * value }
        let level = min(1, max(0, sqrt(sum / Double(count)) * 6))
        if isMicrophone {
            onMicrophone?(Data(bytes: samples, count: count * 2), level)
        } else { onSpeakerLevel?(level) }
    }

    private static func copy(_ source: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let target = AVAudioPCMBuffer(pcmFormat: source.format, frameCapacity: source.frameLength) else { return nil }
        target.frameLength = source.frameLength
        let input = UnsafeMutableAudioBufferListPointer(source.mutableAudioBufferList)
        let output = UnsafeMutableAudioBufferListPointer(target.mutableAudioBufferList)
        for index in 0..<min(input.count, output.count) {
            if let from = input[index].mData, let to = output[index].mData {
                memcpy(to, from, Int(input[index].mDataByteSize))
            }
        }
        return target
    }
}

private final class TimedAudioTrack {
    let url: URL
    private let format: AVAudioFormat
    private let epoch: UInt64
    private var file: AVAudioFile?
    private(set) var frames: Int64 = 0

    init(url: URL, format: AVAudioFormat, epoch: UInt64) throws {
        self.url = url; self.format = format; self.epoch = epoch
        file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatInt16, interleaved: true)
    }
    func append(_ buffer: AVAudioPCMBuffer, at hostTime: UInt64) throws {
        guard let file else { return }
        let seconds = max(0, AVAudioTime.seconds(forHostTime: hostTime) - AVAudioTime.seconds(forHostTime: epoch))
        let target = Int64(seconds * 24000)
        // Only bridge ordinary callback gaps; don't manufacture a long recording after a clock discontinuity.
        let missing = min(max(0, target - frames), 24000)
        var remaining = missing
        while remaining > 0 {
            let count = AVAudioFrameCount(min(4096, remaining))
            guard let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count), let samples = silence.int16ChannelData?[0] else { return }
            silence.frameLength = count
            samples.initialize(repeating: 0, count: Int(count))
            try file.write(from: silence); frames += Int64(count); remaining -= Int64(count)
        }
        try file.write(from: buffer)
        frames += Int64(buffer.frameLength)
    }
    func close() { file = nil }
}

@MainActor
enum OracleCallArchive {
    static var root: URL { URL.documentsDirectory.appending(path: "Media/OracleCalls", directoryHint: .isDirectory) }

    static func prepare(_ manifest: OracleCallManifest) throws -> URL {
        let folder = root.appending(path: manifest.id, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try checkpoint(manifest, in: folder)
        return folder
    }
    static func checkpoint(_ manifest: OracleCallManifest, in folder: URL) throws {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(manifest).write(to: folder.appending(path: "call.json"), options: .atomic)
    }
    static func mix(in folder: URL) async throws -> (filename: String, duration: Double) {
        let destination = folder.appending(path: "audio.m4a")
        if FileManager.default.fileExists(atPath: destination.path),
           let duration = try? await AVURLAsset(url: destination).load(.duration).seconds, duration.isFinite, duration > 0 {
            return ("OracleCalls/\(folder.lastPathComponent)/audio.m4a", duration)
        }
        let composition = AVMutableComposition()
        var parameters: [AVAudioMixInputParameters] = []
        for name in ["microphone.caf", "assistant.caf"] {
            let asset = AVURLAsset(url: folder.appending(path: name))
            guard let duration = try? await asset.load(.duration), duration.seconds.isFinite, duration.seconds > 0,
                  let source = try? await asset.loadTracks(withMediaType: .audio).first,
                  let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            try track.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: source, at: .zero)
            let parameter = AVMutableAudioMixInputParameters(track: track)
            parameter.setVolume(0.85, at: .zero); parameters.append(parameter)
        }
        guard !parameters.isEmpty,
              let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetAppleM4A) else { throw CaptureFailure.unavailable }
        let mix = AVMutableAudioMix(); mix.inputParameters = parameters; export.audioMix = mix
        let temporary = folder.appending(path: "export.m4a")
        try? FileManager.default.removeItem(at: temporary)
        try await export.export(to: temporary, as: .m4a)
        let duration = try await AVURLAsset(url: temporary).load(.duration).seconds
        guard duration.isFinite, duration > 0 else { throw CaptureFailure.unavailable }
        // Replace a damaged final export only after a complete replacement exists.
        if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
        try FileManager.default.moveItem(at: temporary, to: destination)
        return ("OracleCalls/\(folder.lastPathComponent)/audio.m4a", duration)
    }
}
