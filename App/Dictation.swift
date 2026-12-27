import Foundation
import Speech
import AVFoundation

/// Turns speech into text for the box at the top of the app.
@MainActor final class Dictation: ObservableObject {
    @Published var on = false
    @Published var text = ""
    @Published var problem = ""
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?, task: SFSpeechRecognitionTask?, quiet: Task<Void, Never>?, turn = 0

    func toggle(language: String) { on ? stop() : start(language) }

    private func start(_ language: String) {
        problem = ""; text = ""
        Task {
            let speech = await Self.askSpeech(), mic = await AVAudioApplication.requestRecordPermission()
            guard speech, mic else { problem = L("Allow the microphone and speech recognition in Settings.", "Autorise le micro et la reconnaissance vocale dans Réglages."); return }
            guard let r = SFSpeechRecognizer(locale: Locale(identifier: language)), r.isAvailable else { problem = L("Dictation isn't available right now.", "La dictée n'est pas disponible pour l'instant."); return }
            do {
                let s = AVAudioSession.sharedInstance()
                try s.setCategory(.record, mode: .measurement, options: .duckOthers); try s.setActive(true, options: .notifyOthersOnDeactivation)
                let q = SFSpeechAudioBufferRecognitionRequest(); q.shouldReportPartialResults = true; q.addsPunctuation = true; request = q
                Self.tap(engine.inputNode, q); engine.prepare(); try engine.start(); on = true; turn += 1; let mine = turn
                task = Self.listen(r, q) { [weak self] said, over in Task { @MainActor in
                    guard let self, self.turn == mine else { return }
                    if let said { self.text = said; self.wait() }
                    if over { self.stop() }
                } }
                wait(8)
            } catch { problem = error.localizedDescription; stop() }
        }
    }

    /// Stops by itself after a silence.
    private func wait(_ s: Double = 2.5) { quiet?.cancel(); quiet = Task { try? await Task.sleep(for: .seconds(s)); if !Task.isCancelled { stop() } } }

    func stop() {
        quiet?.cancel(); turn += 1
        if engine.isRunning { engine.stop(); engine.inputNode.removeTap(onBus: 0) }
        request?.endAudio(); task?.cancel(); request = nil; task = nil; on = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // These run on the system's own queues, so they stay off the main actor.
    nonisolated private static func askSpeech() async -> Bool { await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) } } }
    nonisolated private static func tap(_ n: AVAudioInputNode, _ q: SFSpeechAudioBufferRecognitionRequest) { n.removeTap(onBus: 0); n.installTap(onBus: 0, bufferSize: 1024, format: n.outputFormat(forBus: 0)) { b, _ in q.append(b) } }
    nonisolated private static func listen(_ r: SFSpeechRecognizer, _ q: SFSpeechAudioBufferRecognitionRequest, _ f: @escaping @Sendable (String?, Bool) -> Void) -> SFSpeechRecognitionTask {
        r.recognitionTask(with: q) { x, e in f(x?.bestTranscription.formattedString, e != nil || x?.isFinal == true) }
    }
}
