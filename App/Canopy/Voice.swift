import AVFoundation
import Intelligence

/// Speaks, and makes music quieter while it does.
@MainActor
final class Voice: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var tone: AVAudioPlayer?
    private var waiting = 0

    override init() {
        super.init()
        synthesizer.delegate = self
        // "Ducking" lowers other sound instead of stopping it; navigation prompts do the same.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
    }

    func say(_ text: String, _ language: Language, urgent: Bool = false, tone level: AlertLevel? = nil) {
        guard !text.isEmpty else { return }
        if urgent { synthesizer.stopSpeaking(at: .word) }
        try? AVAudioSession.sharedInstance().setActive(true)
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == (language == .portuguese ? "pt-PT" : "en-GB") }.max { $0.quality.rawValue < $1.quality.rawValue }
            ?? AVSpeechSynthesisVoice(language: language.rawValue)
        if let level {
            tone = try? AVAudioPlayer(data: Self.sound(level))
            tone?.play()
            u.preUtteranceDelay = level == .warning ? 0.75 : 0.4
        }
        waiting += 1
        synthesizer.speak(u)
    }

    func silence() { synthesizer.stopSpeaking(at: .immediate); tone?.stop() }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { Task { @MainActor in done() } }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) { Task { @MainActor in done() } }
    private func done() {
        waiting = max(0, waiting - 1)
        // Gives the sound back to the music.
        if waiting == 0 { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }

    /// A short tone made here: one note for a caution, three rising ones for a warning.
    private static func sound(_ level: AlertLevel) -> Data {
        let rate = 22_050.0
        let notes: [Double] = level == .warning ? [880, 1108, 1318] : [740]
        var samples: [Int16] = []
        for f in notes {
            let n = Int(rate * 0.18)
            for i in 0..<n { samples.append(Int16(sin(2 * .pi * f * Double(i) / rate) * 11_000 * sin(.pi * Double(i) / Double(n)))) }
        }
        var d = Data("RIFF".utf8)
        func add<T: FixedWidthInteger>(_ x: T) { withUnsafeBytes(of: x.littleEndian) { d.append(contentsOf: $0) } }
        add(UInt32(36 + samples.count * 2)); d += Data("WAVEfmt ".utf8); add(UInt32(16)); add(UInt16(1)); add(UInt16(1))
        add(UInt32(rate)); add(UInt32(rate * 2)); add(UInt16(2)); add(UInt16(16)); d += Data("data".utf8); add(UInt32(samples.count * 2))
        samples.forEach { add($0) }
        return d
    }
}
