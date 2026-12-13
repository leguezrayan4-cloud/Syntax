import AVFoundation
import Speech
import SwiftUI

/// Dictée vocale (Speech framework) et lecture à voix haute des réponses.
@MainActor
final class SpeechService: ObservableObject {
    static let shared = SpeechService()

    @Published private(set) var isRecording = false
    @Published var transcript = ""
    @Published var errorText: String?
    /// Niveaux sonores récents (0...1) pour la forme d'onde.
    @Published private(set) var levels: [CGFloat] = []

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "fr-FR"))
    private let audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    private init() {}

    func toggle() {
        if isRecording {
            stop()
        } else {
            Task { await start() }
        }
    }

    func start() async {
        guard !isRecording else { return }
        errorText = nil
        transcript = ""
        levels = []

        let speechStatus: SFSpeechRecognizerAuthorizationStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
        guard speechStatus == .authorized else {
            errorText = "Autorise la reconnaissance vocale dans Réglages > Syntax."
            return
        }

        let micGranted: Bool = await withCheckedContinuation { continuation in
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
        guard micGranted else {
            errorText = "Autorise le micro dans Réglages > Syntax."
            return
        }

        guard let recognizer, recognizer.isAvailable else {
            errorText = "Reconnaissance vocale indisponible."
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            self.request = request

            let input = audioEngine.inputNode
            let format = input.outputFormat(forBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                request.append(buffer)
                let level = syntaxAudioLevel(buffer)
                Task { @MainActor in SpeechService.shared.pushLevel(level) }
            }

            audioEngine.prepare()
            try audioEngine.start()
            isRecording = true
            Haptics.play(.navigation)

            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                Task { @MainActor in
                    guard let self else { return }
                    if let result {
                        self.transcript = result.bestTranscription.formattedString
                    }
                    if error != nil || (result?.isFinal ?? false) {
                        self.stop()
                    }
                }
            }
        } catch {
            errorText = "Impossible de démarrer la dictée."
            stop()
        }
    }

    func stop() {
        guard isRecording || audioEngine.isRunning else {
            isRecording = false
            return
        }
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func pushLevel(_ value: CGFloat) {
        levels.append(value)
        if levels.count > 120 { levels.removeFirst(levels.count - 120) }
    }

    func resetTranscript() {
        transcript = ""
    }
}

/// Niveau sonore (RMS) d'un buffer audio, ramené entre 0 et 1.
func syntaxAudioLevel(_ buffer: AVAudioPCMBuffer) -> CGFloat {
    guard let data = buffer.floatChannelData?[0] else { return 0 }
    let n = Int(buffer.frameLength)
    guard n > 0 else { return 0 }
    var sum: Float = 0
    for i in 0..<n { sum += data[i] * data[i] }
    let rms = (sum / Float(n)).squareRoot()
    return CGFloat(min(1, rms * 6))
}

/// Lecture à voix haute des réponses de l'assistant.
enum Speaker {
    private static let synthesizer = AVSpeechSynthesizer()

    static func speak(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        try? session.setActive(true)

        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: String(clean.prefix(4000)))
        utterance.voice = bestFrenchVoice()
        utterance.rate = 0.5
        synthesizer.speak(utterance)
    }

    static func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    /// La voix française la plus qualitative installée sur l'iPhone (Améliorée > Premium > standard).
    private static func bestFrenchVoice() -> AVSpeechSynthesisVoice? {
        let french = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("fr") }
        return french.max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: "fr-FR")
    }
}
