import AVFoundation
import SwarabhyasCore

/// Plays a rendered loop indefinitely with AVAudioEngine: melody and click
/// each on their own player node (so their volumes are independent), both
/// scheduled with `.loops` and started at the same host time. Their buffers
/// have identical frame counts, so they never drift apart.
///
/// Also owns the audio session and reacts to interruptions (phone calls,
/// Siri), route changes (headphones unplugged) and engine reconfiguration
/// (e.g. a Bluetooth device with a different sample rate).
final class LoopPlayer {
    enum Event {
        /// Playback stopped for a reason outside the app (interruption, route change).
        case stopped
        /// An interruption ended and the system suggests resuming.
        case resumeSuggested
        /// The output changed (e.g. sample rate) and the loop must be rebuilt.
        case needsRestart
    }

    var onEvent: (Event) -> Void = { _ in }

    var melodyVolume: Float = 1 { didSet { melodyNode.volume = melodyVolume } }
    var clickVolume: Float = 1 { didSet { clickNode.volume = clickVolume } }

    private(set) var isPlaying = false
    private(set) var current: RenderedLoop?

    private var engine = AVAudioEngine()
    private var melodyNode = AVAudioPlayerNode()
    private var clickNode = AVAudioPlayerNode()
    private var connectedSampleRate: Double?
    private var observers: [NSObjectProtocol] = []
    /// Incremented on every play/stop so that a render that finishes late is discarded.
    private var generation = 0
    private var wasPlayingBeforeInterruption = false

    init() {
        attachNodes()
        observeSession()
    }

    /// The bundled instruments (a subset of FluidR3 GM).
    static let soundFont = Bundle.main.url(forResource: "Instruments", withExtension: "sf2")

    /// The sample rate the loop should be rendered at.
    var outputSampleRate: Int {
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        return rate > 0 ? Int(rate.rounded()) : 48000
    }

    /// Renders `loop` off the main thread and starts it from beat zero,
    /// replacing whatever was playing. Returns the rendered loop, or nil if
    /// another play or stop superseded this one while it was rendering.
    @discardableResult
    func play(_ loop: Loop, tempo: Int, transpose: Int, subdivisionClicks: Bool, silentResponses: Bool,
              instrument: Instrument) async throws -> RenderedLoop? {
        generation += 1
        let myGeneration = generation
        try activateSession()
        let settings = RenderSettings(tempo: tempo, sampleRate: outputSampleRate, transpose: transpose,
                                      subdivisionClicks: subdivisionClicks, silentResponses: silentResponses)
        let soundFont = Self.soundFont
        let rendered = await Task.detached(priority: .userInitiated) {
            let rendered = Renderer.render(loop, settings: settings)
            guard let program = instrument.program, let soundFont else { return rendered }
            do {
                return rendered.replacingMelody(try SampledMelody.render(rendered, soundFont: soundFont, program: program))
            } catch {
                return rendered  // fall back to the synthesized tone
            }
        }.value
        guard myGeneration == generation else { return nil }  // superseded meanwhile
        try start(rendered)
        return rendered
    }

    /// Starts the current loop again from beat zero, without rendering it
    /// again. Returns it, or nil if nothing is playing yet.
    @discardableResult
    func restart() throws -> RenderedLoop? {
        guard isPlaying, let current else { return nil }
        try start(current)
        return current
    }

    func stop() {
        generation += 1
        melodyNode.stop()
        clickNode.stop()
        engine.stop()
        isPlaying = false
        current = nil
    }

    /// Where in the loop the listener currently is, compensating for output
    /// latency so the display matches what is heard, including over Bluetooth.
    /// Derived from the audio clock; nothing is scheduled from it.
    func position() -> Loop.Position? {
        guard let current, let frame = heardFrame(atHostTime: mach_absolute_time()), frame >= 0
        else { return nil }
        return current.position(atFrame: frame)
    }

    /// The frame of the loop (counted from the start of playback, not
    /// wrapped) that was being heard at a host time, such as a MIDI
    /// timestamp. Extrapolates from the latest render time, so it follows
    /// the audio clock rather than drifting from it.
    func heardFrame(atHostTime hostTime: UInt64) -> Int? {
        guard isPlaying,
              let nodeTime = melodyNode.lastRenderTime, nodeTime.isHostTimeValid,
              let playerTime = melodyNode.playerTime(forNodeTime: nodeTime)
        else { return nil }
        let rate = playerTime.sampleRate
        let elapsed = AVAudioTime.seconds(forHostTime: hostTime) - AVAudioTime.seconds(forHostTime: nodeTime.hostTime)
        let latency = AVAudioSession.sharedInstance().outputLatency
        return Int((Double(playerTime.sampleTime) + (elapsed - latency) * rate).rounded())
    }

    /// For the demo video: passes everything the app plays, as mono samples
    /// with the wall-clock time (seconds since 1970) of the first one.
    func recordOutput(_ deliver: @escaping @Sendable ([Float], Double) -> Void) {
        engine.mainMixerNode.installTap(onBus: 0, bufferSize: 4096, format: nil, block: Self.outputTap(deliver))
    }

    private nonisolated static func outputTap(_ deliver: @escaping @Sendable ([Float], Double) -> Void) -> AVAudioNodeTapBlock {
        { buffer, time in
            guard let channels = buffer.floatChannelData else { return }
            let count = Int(buffer.frameLength), channelCount = Int(buffer.format.channelCount)
            var mono = [Float](repeating: 0, count: count)
            for c in 0..<channelCount {
                for i in 0..<count { mono[i] += channels[c][i] / Float(channelCount) }
            }
            let age = AVAudioTime.seconds(forHostTime: mach_absolute_time()) - AVAudioTime.seconds(forHostTime: time.hostTime)
            deliver(mono, Date().timeIntervalSince1970 - age)
        }
    }

    // MARK: - Engine

    private func attachNodes() {
        engine.attach(melodyNode)
        engine.attach(clickNode)
        melodyNode.volume = melodyVolume
        clickNode.volume = clickVolume
        connectedSampleRate = nil
        observers.append(NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.configurationChanged() }
        })
    }

    private func start(_ rendered: RenderedLoop) throws {
        let sampleRate = Double(rendered.settings.sampleRate)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let melody = Self.buffer(rendered.melody, format: format),
              let click = Self.buffer(rendered.click, format: format)
        else { throw PlayerError.bufferAllocation }

        melodyNode.stop()
        clickNode.stop()
        if connectedSampleRate != sampleRate {
            engine.stop()
            engine.connect(melodyNode, to: engine.mainMixerNode, format: format)
            engine.connect(clickNode, to: engine.mainMixerNode, format: format)
            connectedSampleRate = sampleRate
        }
        if !engine.isRunning {
            engine.prepare()
            try engine.start()
        }
        melodyNode.scheduleBuffer(melody, at: nil, options: .loops)
        clickNode.scheduleBuffer(click, at: nil, options: .loops)
        // Start both players at the same moment, slightly in the future.
        let startTime = AVAudioTime(hostTime: mach_absolute_time() + AVAudioTime.hostTime(forSeconds: 0.05))
        melodyNode.play(at: startTime)
        clickNode.play(at: startTime)
        current = rendered
        isPlaying = true
    }

    private static func buffer(_ samples: [Float], format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))
        else { return nil }
        buffer.frameLength = buffer.frameCapacity
        samples.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        return buffer
    }

    private func configurationChanged() {
        // The engine has stopped itself and the output format may differ.
        connectedSampleRate = nil
        if isPlaying {
            isPlaying = false
            onEvent(.needsRestart)
        }
    }

    // MARK: - Audio session

    private func activateSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default)
        try session.setActive(true)
    }

    private func observeSession() {
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()
        observers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification, object: session, queue: .main
        ) { [weak self] note in
            let info = note.userInfo ?? [:]
            let type = (info[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
            let options = AVAudioSession.InterruptionOptions(rawValue: info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            MainActor.assumeIsolated { self?.interrupted(type: type, options: options) }
        })
        observers.append(center.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: session, queue: .main
        ) { [weak self] note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt)
                .flatMap(AVAudioSession.RouteChangeReason.init)
            MainActor.assumeIsolated { self?.routeChanged(reason: reason) }
        })
        observers.append(center.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification, object: session, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.mediaServicesReset() }
        })
    }

    private func interrupted(type: AVAudioSession.InterruptionType?, options: AVAudioSession.InterruptionOptions) {
        switch type {
        case .began:
            wasPlayingBeforeInterruption = isPlaying
            if isPlaying {
                stop()
                onEvent(.stopped)
            }
        case .ended:
            if wasPlayingBeforeInterruption && options.contains(.shouldResume) {
                onEvent(.resumeSuggested)
            }
            wasPlayingBeforeInterruption = false
        default:
            break
        }
    }

    private func routeChanged(reason: AVAudioSession.RouteChangeReason?) {
        // Apple's guideline: pause when headphones are unplugged, rather than
        // suddenly playing out of the speaker.
        if reason == .oldDeviceUnavailable && isPlaying {
            stop()
            onEvent(.stopped)
        }
    }

    private func mediaServicesReset() {
        // All audio objects are invalid now; build new ones.
        let wasPlaying = isPlaying
        stop()
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
        engine = AVAudioEngine()
        melodyNode = AVAudioPlayerNode()
        clickNode = AVAudioPlayerNode()
        attachNodes()
        observeSession()
        if wasPlaying { onEvent(.needsRestart) }
    }

    enum PlayerError: Error {
        case bufferAllocation
    }
}
