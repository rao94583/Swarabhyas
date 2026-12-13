import AVFoundation
import SwarabhyasCore

/// Measures how long MIDI note-ons take to arrive after the instrument's
/// sound: records the microphone while the player plays separated notes,
/// finds where each sound starts, and compares that with the note-on
/// timestamps. Both are host times, so no human timing is involved.
@Observable
final class DelayMeasurer {
    enum State: Equatable {
        case idle
        case recording(notes: Int)
        case done(InputDelay.Measurement)
        case failed(String)
    }

    static let targetNotes = 10
    static let maximumSeconds = 40.0

    private(set) var state = State.idle

    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var samples: [Float] = []
    @ObservationIgnored private var sampleRate = 48000.0
    /// Host time of the first recorded sample, as it reached the microphone.
    @ObservationIgnored private var firstSampleTime: Double?
    @ObservationIgnored private var noteOnTimes: [Double] = []
    @ObservationIgnored private var finishTask: Task<Void, Never>?

    func start() async {
        guard await AVAudioApplication.requestRecordPermission() else {
            state = .failed("Swarabhyas needs microphone access to hear the instrument. Allow it in Settings → Privacy & Security → Microphone.")
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            // Measurement mode turns off the voice processing and gain control.
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker])
            try session.setActive(true)
            let engine = AVAudioEngine()
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0 else { throw MeasureError.noMicrophone }
            sampleRate = format.sampleRate
            samples = []
            noteOnTimes = []
            firstSampleTime = nil
            let inputLatency = session.inputLatency
            input.installTap(onBus: 0, bufferSize: 1024, format: format,
                             block: Self.tap(inputLatency: inputLatency) { [weak self] chunk, when in
                                 DispatchQueue.main.async { self?.append(chunk, at: when) }
                             })
            try engine.start()
            self.engine = engine
            state = .recording(notes: 0)
            finishTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(Self.maximumSeconds))
                self?.finish()
            }
        } catch {
            stopRecording()
            state = .failed("Couldn't start recording: \(error.localizedDescription)")
        }
    }

    /// Records a note-on from the instrument while measuring.
    func noteOn(hostTime: UInt64) {
        guard case .recording = state else { return }
        noteOnTimes.append(AVAudioTime.seconds(forHostTime: hostTime))
        state = .recording(notes: noteOnTimes.count)
        if noteOnTimes.count >= Self.targetNotes {
            // Let the last note's sound be recorded before analyzing.
            finishTask?.cancel()
            finishTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(500))
                self?.finish()
            }
        }
    }

    func cancel() {
        stopRecording()
        state = .idle
    }

    func reset() { state = .idle }

    /// Runs on the audio input thread: copies each buffer out with the host
    /// time (in seconds) at which its first sample reached the microphone.
    private nonisolated static func tap(inputLatency: Double,
                                        _ deliver: @escaping @Sendable ([Float], Double) -> Void) -> AVAudioNodeTapBlock {
        { buffer, time in
            guard let channel = buffer.floatChannelData?[0] else { return }
            let chunk = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
            deliver(chunk, AVAudioTime.seconds(forHostTime: time.hostTime) - inputLatency)
        }
    }

    private func append(_ chunk: [Float], at time: Double) {
        guard engine != nil else { return }
        if firstSampleTime == nil { firstSampleTime = time }
        samples += chunk
    }

    private func finish() {
        guard case .recording = state else { return }
        stopRecording()
        guard let firstSampleTime else {
            state = .failed("Nothing was recorded from the microphone.")
            return
        }
        let rate = Int(sampleRate.rounded())
        let onsets = OnsetDetector.onsets(samples, sampleRate: rate)
        let noteOns = noteOnTimes.map { Int((($0 - firstSampleTime) * sampleRate).rounded()) }
        if let measurement = InputDelay.measure(noteOnFrames: noteOns, onsetFrames: onsets, sampleRate: rate) {
            state = .done(measurement)
        } else {
            state = .failed("Heard \(onsets.count) notes through the microphone and received \(noteOns.count) over MIDI, "
                + "but fewer than \(InputDelay.minimumNotes) matched up. Make sure the instrument's speaker is on, "
                + "hold the phone near it, and play short notes with a gap between them.")
        }
    }

    private func stopRecording() {
        finishTask?.cancel()
        finishTask = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        // Back to playback only; the loop player sets this again before playing.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
    }

    enum MeasureError: LocalizedError {
        case noMicrophone
        var errorDescription: String? { "No microphone input is available." }
    }
}
