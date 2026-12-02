import AVFoundation
import Foundation
import Speech

/// The mic on the Nutrition tab's dictation box: live speech-to-text into the box.
/// Tap once to start (asks for mic + speech permission the first time), tap again to
/// stop; the screen then sends what was heard. Uses the device's language, falling
/// back to English when the device language has no recognizer.
@MainActor
@Observable
final class NutritionSpeech {
    private(set) var isRecording = false
    /// What's been heard so far in this recording.
    private(set) var transcript = ""
    /// Set when dictation can't run (permission denied, no recognizer).
    private(set) var problem: String?

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let recognizer = SFSpeechRecognizer() ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))

    func start() async {
        problem = nil
        transcript = ""
        let speech = await withCheckedContinuation { (cont: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0) }
        }
        guard speech == .authorized else {
            problem = "Turn on Speech Recognition for Intent in Settings to dictate."
            return
        }
        guard await AVAudioApplication.requestRecordPermission() else {
            problem = "Turn on the microphone for Intent in Settings to dictate."
            return
        }
        guard let recognizer, recognizer.isAvailable else {
            problem = "Dictation isn't available right now. Type it instead."
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            self.request = request
            // The tap runs on the audio thread; the request is only appended to there.
            nonisolated(unsafe) let tapRequest = request
            let input = engine.inputNode
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in
                tapRequest.append(buffer)
            }
            engine.prepare()
            try engine.start()
            isRecording = true

            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                let text = result?.bestTranscription.formattedString
                let done = error != nil || (result?.isFinal ?? false)
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if let text { self.transcript = text }
                    if done { self.stop() }
                }
            }
        } catch {
            stop()
            problem = "Couldn't start the microphone. Type it instead."
        }
    }

    func stop() {
        guard isRecording || task != nil else { return }
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.finish()
        request = nil
        task = nil
        isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
