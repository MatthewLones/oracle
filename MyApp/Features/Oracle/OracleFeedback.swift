import AudioToolbox
import UIKit

@MainActor enum OracleFeedback {
    enum Kind: Int { case tap, start, stop, success }
    private static var sounds: [Kind: SystemSoundID] = [:]
    static func play(_ kind: Kind, haptics: Bool) {
        if haptics { UIImpactFeedbackGenerator(style: kind == .success ? .medium : .soft).impactOccurred(intensity: 0.7) }
        if sounds[kind] == nil {
            let rate = 44100, frames = kind == .success ? 5200 : 1700
            var samples = Data()
            for index in 0..<frames {
                let t = Double(index) / Double(rate)
                let local = kind == .success ? t.truncatingRemainder(dividingBy: 0.035) : t
                let frequency = [1550.0, 1250, 940, 1700][kind.rawValue] + (kind == .success ? Double(index / 1544) * 260 : 0)
                let envelope = exp(-local * 160) * min(1, local * 5000)
                let value = (sin(t * frequency * .pi * 2) + sin(t * frequency * 2.4 * .pi * 2) * 0.25) * envelope * 0.1
                var sample = Int16(value * 32767).littleEndian
                withUnsafeBytes(of: &sample) { samples.append(contentsOf: $0) }
            }
            var data = Data()
            func word(_ value: UInt16) { var v = value.littleEndian; withUnsafeBytes(of: &v) { data.append(contentsOf: $0) } }
            func number(_ value: UInt32) { var v = value.littleEndian; withUnsafeBytes(of: &v) { data.append(contentsOf: $0) } }
            data.append(Data("RIFF".utf8)); number(UInt32(36 + samples.count)); data.append(Data("WAVEfmt ".utf8))
            number(16); word(1); word(1); number(UInt32(rate)); number(UInt32(rate * 2)); word(2); word(16)
            data.append(Data("data".utf8)); number(UInt32(samples.count)); data.append(samples)
            let url = URL.cachesDirectory.appending(path: "oracle-click-\(kind.rawValue).wav")
            if (try? data.write(to: url)) != nil {
                var id: SystemSoundID = 0
                if AudioServicesCreateSystemSoundID(url as CFURL, &id) == kAudioServicesNoError { sounds[kind] = id }
            }
        }
        if let sound = sounds[kind] { AudioServicesPlaySystemSound(sound) }
    }
}
