import AVFoundation
import UIKit

@MainActor enum OracleFeedback {
    enum Kind: Int, Sendable { case tap, start, stop, success }
    private static let bank = OracleSoundBank()
    static func prepare() { bank.prepare() }
    private(set) static var isCalling = false
    static func beginCalling() { isCalling = true; bank.beginCalling() }
    static func endCalling() { isCalling = false; bank.endCalling() }
    static func play(_ kind: Kind, haptics: Bool) {
        if haptics { UIImpactFeedbackGenerator(style: kind == .success ? .medium : .soft).impactOccurred(intensity: 0.7) }
        bank.play(kind)
    }
}

/// Hardware activation and tone preparation never block an interaction frame.
private final class OracleSoundBank: @unchecked Sendable {
    typealias Kind = OracleFeedback.Kind
    private let queue = DispatchQueue(label: "oracle.feedback", qos: .userInteractive)
    private var sounds: [Kind: AVAudioPlayer] = [:]
    private var ringback: AVAudioPlayer?
    func prepare() {
        queue.async {
            for kind in [Kind.tap, .start, .stop, .success] { self.makeSound(kind) }
            self.prepareRingback()
        }
    }
    func play(_ kind: Kind) {
        queue.async {
            self.makeSound(kind)
            self.sounds[kind]?.currentTime = 0
            self.sounds[kind]?.play()
        }
    }
    private func prepareRingback() {
        guard ringback == nil else { return }
        ringback = try? AVAudioPlayer(data: tone(frames: 101430, ring: true))
        ringback?.numberOfLoops = -1; ringback?.volume = 1; ringback?.prepareToPlay()
    }
    func beginCalling() {
        queue.async { self.prepareRingback(); self.ringback?.currentTime = 0; self.ringback?.play() }
    }
    func endCalling() { queue.async { self.ringback?.stop() } }
    private func tone(frames: Int, ring: Bool = false, kind: Kind = .tap) -> Data {
        let rate = 44100
        var samples = Data(capacity: frames * 2)
        for index in 0..<frames {
            let t = Double(index) / Double(rate)
            let local = kind == .success ? t.truncatingRemainder(dividingBy: 0.055) : t
            let frequency = [1550.0, 1250, 940, 1700][kind.rawValue] + (kind == .success ? Double(index / 2425) * 260 : 0)
            let envelope = exp(-local * 65) * min(1, local * 1500)
            let value = ring ? (t < 0.65 ? (sin(t * 440 * .pi * 2) + sin(t * 480 * .pi * 2)) * 0.16 * min(1, t * 200) * min(1, (0.65 - t) * 200) : 0)
                : (sin(t * frequency * .pi * 2) + sin(t * frequency * 2.4 * .pi * 2) * 0.25) * envelope * 0.42
            var sample = Int16(max(-1, min(1, value)) * 32767).littleEndian
            withUnsafeBytes(of: &sample) { samples.append(contentsOf: $0) }
        }
        var data = Data()
        func word(_ value: UInt16) { var v = value.littleEndian; withUnsafeBytes(of: &v) { data.append(contentsOf: $0) } }
        func number(_ value: UInt32) { var v = value.littleEndian; withUnsafeBytes(of: &v) { data.append(contentsOf: $0) } }
        data.append(Data("RIFF".utf8)); number(UInt32(36 + samples.count)); data.append(Data("WAVEfmt ".utf8))
        number(16); word(1); word(1); number(UInt32(rate)); number(UInt32(rate * 2)); word(2); word(16)
        data.append(Data("data".utf8)); number(UInt32(samples.count)); data.append(samples)
        return data
    }
    private func makeSound(_ kind: Kind) {
        guard sounds[kind] == nil else { return }
        let player = try? AVAudioPlayer(data: tone(frames: kind == .success ? 8000 : 3300, kind: kind))
        player?.volume = 1; player?.prepareToPlay(); sounds[kind] = player
    }
}
