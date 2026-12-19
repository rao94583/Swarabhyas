import AVFoundation

/// Keeps the app running in the background, so that it goes on reading the
/// instrument's MIDI while another app (YouTube, Apple Music) plays a backing
/// track. A Brisa connected by USB hangs after about 30 seconds of playing
/// when nothing reads its MIDI output.
///
/// iOS suspends a background app that isn't playing audio, so this plays
/// silence, mixed with the other app's sound.
final class BackgroundKeeper {
    private let engine = AVAudioEngine()
    private var observers: [NSObjectProtocol] = []
    private var wanted = false

    init() {
        let silence = AVAudioSourceNode(renderBlock: Self.renderSilence())
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)
        engine.attach(silence)
        engine.connect(silence, to: engine.mainMixerNode, format: format)

        // A phone call or a change of output device stops the engine.
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(), queue: .main
        ) { [weak self] note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt)
                .flatMap(AVAudioSession.InterruptionType.init)
            if type == .ended { self?.resume() }
        })
        observers.append(center.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            self?.resume()
        })
    }

    func start() {
        wanted = true
        resume()
    }

    func stop() {
        wanted = false
        engine.stop()
    }

    /// Runs on the audio thread, so it must not be isolated to the main actor.
    private nonisolated static func renderSilence() -> AVAudioSourceNodeRenderBlock {
        { _, _, _, buffers in
            for buffer in UnsafeMutableAudioBufferListPointer(buffers) {
                if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
            }
            return noErr
        }
    }

    private func resume() {
        guard wanted, !engine.isRunning else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: .mixWithOthers)
            try session.setActive(true)
            try engine.start()
        } catch {
            print("BackgroundKeeper: \(error)")
        }
    }
}
