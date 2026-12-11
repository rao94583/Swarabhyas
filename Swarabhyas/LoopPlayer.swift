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

    /// The sample rate the loop should be rendered at.
    var outputSampleRate: Int {
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        return rate > 0 ? Int(rate.rounded()) : 48000
    }

    /// Renders `loop` off the main thread and starts it from beat zero,
    /// replacing whatever was playing.
    func play(_ loop: Loop, tempo: Int, transpose: Int) async throws {
        generation += 1
        let myGeneration = generation
        try activateSession()
        let settings = RenderSettings(tempo: tempo, sampleRate: outputSampleRate, transpose: transpose)
        let rendered = await Task.detached(priority: .userInitiated) {
            Renderer.render(loop, settings: settings)
        }.value
        guard myGeneration == generation else { return }  // superseded meanwhile
        try start(rendered)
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
        guard isPlaying, let current,
              let nodeTime = melodyNode.lastRenderTime,
              let playerTime = melodyNode.playerTime(forNodeTime: nodeTime)
        else { return nil }
        let latency = AVAudioSession.sharedInstance().outputLatency * playerTime.sampleRate
        let frame = Int(playerTime.sampleTime) - Int(latency)
        return frame < 0 ? nil : current.position(atFrame: frame)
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
