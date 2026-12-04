import AVFoundation
import SwiftUI

/// Tiny synthesized UI sounds: no audio assets, generated once and cached as PCM buffers.
/// iOS uses the `.ambient` session, so the ring/silent switch mutes them and other audio keeps playing.
@MainActor
final class SoundFX {
    enum Sound: CaseIterable {
        /// Task or habit checked: two bright, soft notes rising.
        case check
        /// Unchecked: a quiet low tick.
        case uncheck
        /// All habits done: a gentle major arpeggio.
        case success
        /// Focus session complete: a warm bell.
        case chime
        /// Card dropped into a column / day / quadrant.
        case drop
        /// Light selection tick (segment switches).
        case tap
    }

    static let shared = SoundFX()

    static let enabledKey = "sound.enabled"
    static var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    private let engine = AVAudioEngine()
    private var players: [AVAudioPlayerNode] = []
    private var next = 0
    private var buffers: [Sound: AVAudioPCMBuffer] = [:]
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private var configured = false

    private init() {}

    func play(_ sound: Sound) {
        guard SoundFX.isEnabled else { return }
        guard prepare(), let buffer = buffer(for: sound) else { return }
        let player = players[next]
        next = (next + 1) % players.count
        player.stop()
        player.scheduleBuffer(buffer, at: nil)
        player.play()
    }

    // MARK: Engine

    private func prepare() -> Bool {
        if !configured {
            #if os(iOS)
            try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
            #endif
            for _ in 0..<3 {
                let node = AVAudioPlayerNode()
                engine.attach(node)
                engine.connect(node, to: engine.mainMixerNode, format: format)
                players.append(node)
            }
            engine.mainMixerNode.outputVolume = 0.9
            configured = true
        }
        if !engine.isRunning {
            do { try engine.start() } catch { return false }
        }
        return true
    }

    private func buffer(for sound: Sound) -> AVAudioPCMBuffer? {
        if let cached = buffers[sound] { return cached }
        let made = synthesize(sound)
        buffers[sound] = made
        return made
    }

    // MARK: Synthesis

    private struct Note {
        var freq: Double
        var start: Double
        var duration: Double
        var gain: Double
        var decay: Double = 9
    }

    private func notes(for sound: Sound) -> [Note] {
        switch sound {
        case .check:
            return [Note(freq: 1318.5, start: 0, duration: 0.12, gain: 0.16, decay: 22),
                    Note(freq: 1760.0, start: 0.055, duration: 0.22, gain: 0.14, decay: 14)]
        case .uncheck:
            return [Note(freq: 740, start: 0, duration: 0.09, gain: 0.08, decay: 30)]
        case .success:
            return [523.25, 659.25, 783.99, 1046.5].enumerated().map { i, f in
                Note(freq: f, start: Double(i) * 0.07, duration: 0.6, gain: 0.11, decay: 6)
            }
        case .chime:
            return [Note(freq: 880, start: 0, duration: 1.2, gain: 0.14, decay: 3.5),
                    Note(freq: 1318.5, start: 0.0, duration: 1.0, gain: 0.06, decay: 4.5),
                    Note(freq: 1760, start: 0.12, duration: 0.9, gain: 0.05, decay: 5)]
        case .drop:
            return [Note(freq: 196, start: 0, duration: 0.12, gain: 0.22, decay: 30),
                    Note(freq: 392, start: 0, duration: 0.06, gain: 0.05, decay: 45)]
        case .tap:
            return [Note(freq: 2093, start: 0, duration: 0.03, gain: 0.04, decay: 80)]
        }
    }

    private func synthesize(_ sound: Sound) -> AVAudioPCMBuffer? {
        let notes = notes(for: sound)
        let sr = format.sampleRate
        let length = (notes.map { $0.start + $0.duration }.max() ?? 0.1) + 0.02
        let frames = AVAudioFrameCount(length * sr)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let data = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        for i in 0..<Int(frames) { data[i] = 0 }
        for note in notes {
            let start = Int(note.start * sr)
            let count = Int(note.duration * sr)
            let attack = 0.004 * sr
            for n in 0..<count where start + n < Int(frames) {
                let t = Double(n) / sr
                let env = min(1, Double(n) / attack) * exp(-note.decay * t)
                // Fundamental + a soft octave partial for a glassy, friendly timbre.
                let wave = sin(2 * .pi * note.freq * t) + 0.18 * sin(4 * .pi * note.freq * t)
                data[start + n] += Float(wave * env * note.gain)
            }
        }
        return buffer
    }
}
