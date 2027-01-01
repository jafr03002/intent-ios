import AVFoundation
import Foundation
import Speech

/// The mic on the Nutrition tab's dictation box: live speech-to-text into the box.
/// Tap once to start (asks for mic + speech permission the first time), tap again to
/// stop; the screen then sends what was heard. Uses the device's language, falling
/// back to English when the device language has no recognizer.
///
/// Every callback the system makes (authorization, the audio tap, recognition results)
/// arrives on a background thread. Under Swift 6 a closure written inside this
/// @MainActor class is main-actor isolated, and calling it off the main thread traps,
/// so those closures are built in the nonisolated helpers at the bottom instead.
@MainActor
@Observable
final class NutritionSpeech {
    private(set) var isRecording = false
    /// What's been heard so far in this recording.
    private(set) var transcript = ""
    /// Set when dictation can't run (permission denied, no recognizer).
    private(set) var problem: String?

    /// How loud it is, for the ribbon and the button's ring.
    let meter = VoiceMeter()

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var tapInstalled = false
    private let recognizer = SFSpeechRecognizer() ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))

    /// `vocabulary`: food words to favour over sound-alikes (see NutritionVocabulary).
    func start(vocabulary: [String] = NutritionVocabulary.baseline) async {
        problem = nil
        transcript = ""
        guard await Self.requestSpeechAuthorization() == .authorized else {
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
            // Biases recognition towards food names: "feta", not "theater".
            request.contextualStrings = vocabulary
            self.request = request

            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            // No input (0 Hz / 0 channels) would make installTap throw an ObjC exception.
            guard format.sampleRate > 0, format.channelCount > 0 else {
                stop()
                problem = "Couldn't start the microphone. Type it instead."
                return
            }
            meter.reset()
            Self.installTap(on: input, format: format, feeding: request, meter: meter)
            tapInstalled = true
            engine.prepare()
            try engine.start()
            isRecording = true

            task = Self.recognitionTask(recognizer: recognizer, request: request) { [weak self] text, done in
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
        guard isRecording || task != nil || tapInstalled else { return }
        if engine.isRunning { engine.stop() }
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        request?.endAudio()
        task?.finish()
        request = nil
        task = nil
        isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: - Nonisolated callbacks (called by the system off the main thread)

    nonisolated private static func requestSpeechAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0) }
        }
    }

    nonisolated private static func installTap(
        on input: AVAudioInputNode,
        format: AVAudioFormat,
        feeding request: SFSpeechAudioBufferRecognitionRequest,
        meter: VoiceMeter
    ) {
        // The request is only appended to here, on the audio thread.
        nonisolated(unsafe) let request = request
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
            meter.hear(buffer)
        }
    }

    nonisolated private static func recognitionTask(
        recognizer: SFSpeechRecognizer,
        request: SFSpeechAudioBufferRecognitionRequest,
        onUpdate: @escaping @Sendable (String?, Bool) -> Void
    ) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            onUpdate(result?.bestTranscription.formattedString, error != nil || (result?.isFinal ?? false))
        }
    }
}
