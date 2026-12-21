import Foundation
import Combine

/// Central orchestrator for the record → transcribe → post-process → inject pipeline.
///
/// All state mutations happen on the `@MainActor` so the `@Published` properties
/// can be safely observed from SwiftUI without extra hops.
@MainActor
final class DictationController: ObservableObject {
    enum State: Equatable {
        case idle, recording, transcribing, postProcessing, injecting, failed
    }

    @Published private(set) var state: State = .idle

    private let recorder: any Recording
    private let transcriber: Transcribing
    private let postProcessor: (any TextCleaning)?
    private let injector: TextInjector
    private let overlay: OverlayWindow
    private var target: InsertionTarget?

    /// Set to `false` to skip LLM post-processing even when a `postProcessor` is available.
    var llmEnabled: Bool = true

    var recordingMode: RecordingMode = .toggle
    var maxRecordingSeconds: TimeInterval = 60
    var defaults = UserDefaults.standard
    private var recordingMonitor: Task<Void, Never>?
    private var previewTask: Task<Void, Never>?
    private var levelSubscription: AnyCancellable?
    private var activity = RecordingActivity()
    private var language: String?
    private var summarize = false
    private let summarizer = LLMPostProcessor(timeoutSeconds: 6, summarize: true)

    init(
        recorder: any Recording,
        transcriber: Transcribing,
        postProcessor: (any TextCleaning)?,
        injector: TextInjector,
        overlay: OverlayWindow
    ) {
        self.recorder = recorder
        self.transcriber = transcriber
        self.postProcessor = postProcessor
        self.injector = injector
        self.overlay = overlay
    }

    // MARK: - Public API

    func handleHotKey(pressed: Bool) async {
        switch recordingMode {
        case .pushToTalk:
            if pressed {
                await startRecording()
            } else {
                await stopAndProcess()
            }
        case .toggle:
            // React only to the press edge; ignore release.
            guard pressed else { return }
            if state == .idle {
                await startRecording()
            } else if state == .recording {
                Log.info("DictationController:manual toggle stop")
                await stopAndProcess()
            }
            // While transcribing/injecting, ignore taps to avoid double-triggering.
        }
    }

    // MARK: - Private pipeline steps

    private func startRecording() async {
        guard state == .idle else { return }
        do {
            guard let focused = injector.capture() else {
                await fail(message: "Select an editable field")
                return
            }
            target = focused
            try recorder.start()
            state = .recording
            overlay.state.phase = .recording
            overlay.show()
            startRecordingMonitor()
        } catch {
            await fail(message: "Mic error: \(error.localizedDescription)")
        }
    }

    private func startRecordingMonitor() {
        let start = ProcessInfo.processInfo.systemUptime
        let auto = recordingMode == .toggle
        let lead = auto ? (defaults.object(forKey: Preferences.leadKey) as? Int ?? Preferences.defaultLead) : 0
        let pause = auto ? (defaults.object(forKey: Preferences.pauseKey) as? Int ?? Preferences.defaultPause) : 0
        let preview = defaults.object(forKey: Preferences.previewKey) as? Bool ?? true
        language = Preferences.language
        summarize = llmEnabled && defaults.bool(forKey: Preferences.summaryKey)
        activity = RecordingActivity()
        levelSubscription = recorder.levelPublisher
            .receive(on: RunLoop.main)
            .sink { [weak self] level in
                self?.activity.observe(level: level, at: ProcessInfo.processInfo.systemUptime - start)
            }

        recordingMonitor = Task { [weak self] in
            var nextPreview: TimeInterval = 1.0
            var lastPreviewSound: TimeInterval = -1
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled, let self, self.state == .recording else { return }
                let elapsed = ProcessInfo.processInfo.systemUptime - start
                let remaining = activity.remaining(at: elapsed, lead: lead, pause: pause, limit: maxRecordingSeconds)
                if remaining <= 0 {
                    triggerStopFromMonitor()
                    return
                }
                let seconds = Int(ceil(remaining))
                let display = seconds <= 3 ? seconds : nil
                if overlay.state.countdown != display { overlay.state.countdown = display }
                if overlay.state.heardSpeech != activity.hasSpeech {
                    overlay.state.heardSpeech = activity.hasSpeech
                }
                guard preview, activity.hasSpeech, let lastSound = activity.lastSound,
                      lastSound > lastPreviewSound, elapsed >= nextPreview, previewTask == nil else { continue }
                lastPreviewSound = lastSound
                nextPreview = elapsed + 1.0
                startPreview()
            }
        }
    }

    /// Keep a single decode in flight. A slow Mac skips ticks instead of queuing audio.
    private func startPreview() {
        let samples = recorder.recentSamples(limit: 16_000 * 10)
        guard samples.count >= 8_000 else { return }
        previewTask = Task { [weak self, transcriber, language] in
            let draft = try? await transcriber.preview(samples: samples, language: language)
            guard !Task.isCancelled, let self, self.state == .recording else { return }
            self.previewTask = nil
            guard let draft, !draft.isEmpty else { return }
            self.overlay.state.preview = String(draft.suffix(300))
        }
    }

    /// Hop the stop-and-process call into a fresh Task so the recordingMonitor
    /// task can be cancelled by stopRecordingMonitor() without that cancellation
    /// propagating into the awaited transcribe call.
    private func triggerStopFromMonitor() {
        Task { @MainActor [weak self] in
            await self?.stopAndProcess()
        }
    }

    private func stopRecordingMonitor() {
        recordingMonitor?.cancel()
        recordingMonitor = nil
        levelSubscription?.cancel()
        levelSubscription = nil
    }

    private func stopAndProcess() async {
        guard state == .recording else { return }
        stopRecordingMonitor()
        state = .transcribing
        let pending = previewTask
        previewTask = nil
        pending?.cancel()
        let capturedSamples = recorder.stop()
        overlay.state.phase = .transcribing
        overlay.clearPreview()
        // Actors can re-enter across await. Do not start a second WhisperKit decode.
        await pending?.value

        // Trim trailing silence (captured by the auto-stop) before transcription
        // so Whisper doesn't hallucinate "outro" phrases over the silence.
        let samples = AudioTrimming.trimLeadingSilence(AudioTrimming.trimTrailingSilence(capturedSamples))
        let durationSeconds = Double(samples.count) / 16_000.0
        Log.info("DictationController:captured \(capturedSamples.count) samples, trimmed to \(samples.count) (\(String(format: "%.2f", durationSeconds))s)")

        if samples.count < 16_000 / 2 { // less than 0.5 s of audio
            await fail(message: "Too short — hold longer")
            return
        }

        guard AudioTrimming.containsSignal(samples) else {
            // A real microphone always picks up some noise. Exact zeros mean the
            // system delivered no signal at all, e.g. while a call app such as
            // Teams has the microphone muted, so say that instead of blaming
            // the speaker.
            let digitalSilence = samples.allSatisfy { $0 == 0 }
            await fail(message: digitalSilence ? "No signal from mic — muted elsewhere?" : "No speech detected")
            return
        }

        let transcript: String
        do {
            transcript = try await transcriber.transcribe(samples: samples, language: language)
        } catch {
            await fail(message: "Transcription failed")
            return
        }

        // Strip known Whisper hallucinations (subtitle credits, trailing "Vielen
        // Dank") as a safety net in case any slipped past the silence trim.
        let raw = HallucinationFilter.strip(transcript)

        if raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            await fail(message: "No speech detected")
            return
        }

        var text = raw
        if llmEnabled, let post = postProcessor {
            state = .postProcessing
            overlay.state.phase = summarize ? .summarizing : .postProcessing
            let processor: any TextCleaning = summarize ? summarizer : post
            text = (try? await processor.clean(text: raw)) ?? raw
        }

        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            await fail(message: "Empty after cleanup")
            return
        }

        state = .injecting
        overlay.state.phase = .injecting
        Log.info("DictationController:injecting \(text.count) chars")
        guard injector.inject(text, into: target) else {
            await fail(message: "Could not insert safely")
            return
        }

        try? await Task.sleep(nanoseconds: 700_000_000)
        await reset()
    }

    private func fail(message: String) async {
        stopRecordingMonitor()
        state = .failed
        Log.warn("DictationController:take failed")
        overlay.state.phase = .error(message)
        // When recording never started the overlay was never shown, so setting
        // the phase alone would leave the failure invisible.
        overlay.show()
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        await reset()
    }

    private func reset() async {
        target = nil
        state = .idle
        overlay.hide()
    }
}
