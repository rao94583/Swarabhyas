import AVFoundation

/// The sound of the melody: the built-in synthesized tone, or an instrument
/// from the bundled SoundFont (a subset of FluidR3 GM, MIT licensed).
public enum Instrument: String, CaseIterable, Identifiable, Sendable {
    case synth, flute, shakuhachi, panFlute, clarinet, shenai, reedOrgan, sitar

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .synth: "Simple tone"
        case .flute: "Flute"
        case .shakuhachi: "Shakuhachi"
        case .panFlute: "Pan flute"
        case .clarinet: "Clarinet"
        case .shenai: "Shehnai"
        case .reedOrgan: "Reed organ (harmonium)"
        case .sitar: "Sitar"
        }
    }

    /// General MIDI program number in the SoundFont, bank 0.
    public var program: UInt8? {
        switch self {
        case .synth: nil
        case .flute: 73
        case .shakuhachi: 77
        case .panFlute: 75
        case .clarinet: 71
        case .shenai: 111
        case .reedOrgan: 20
        case .sitar: 104
        }
    }
}

extension RenderedLoop {
    /// The same loop with a different melody track of the same length.
    public func replacingMelody(_ melody: [Float]) -> RenderedLoop {
        precondition(melody.count == frameCount)
        return RenderedLoop(loop: loop, settings: settings, timing: timing, melody: melody, click: click)
    }
}

public enum SampledMelody {
    /// How long a note may ring on after the loop ends; that tail is added
    /// to the start, as it would sound when the loop repeats.
    static let tailSeconds = 1.0
    static let velocity: UInt8 = 90

    /// Renders the melody of `rendered` with a SoundFont instrument, offline
    /// and sample-accurately: notes start and stop exactly on the frames the
    /// synthesized melody uses. Returns a mono track of the same length,
    /// normalized like the synthesized one.
    public static func render(_ rendered: RenderedLoop, soundFont: URL, program: UInt8) throws -> [Float] {
        let sampleRate = Double(rendered.settings.sampleRate)
        let frameCount = rendered.frameCount
        let total = frameCount + Int(tailSeconds * sampleRate)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else {
            throw SampledMelodyError.format
        }

        let engine = AVAudioEngine()
        let sampler = AVAudioUnitSampler()
        engine.attach(sampler)
        engine.connect(sampler, to: engine.mainMixerNode, format: nil)
        let maximumFrames: AVAudioFrameCount = 4096
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: maximumFrames)
        try sampler.loadSoundBankInstrument(at: soundFont, program: program,
                                            bankMSB: UInt8(kAUSampler_DefaultMelodicBankMSB),
                                            bankLSB: UInt8(kAUSampler_DefaultBankLSB))
        try engine.start()
        defer { engine.stop() }

        // Note-offs sort before note-ons at the same frame, so repeated
        // notes are re-attacked.
        let transpose = rendered.settings.transpose
        let events = rendered.loop.notes.flatMap { note -> [(frame: Int, on: Bool, pitch: UInt8)] in
            let pitch = UInt8(clamping: note.pitch + transpose)
            return [(rendered.timing.frame(atTick: note.startTick), true, pitch),
                    (rendered.timing.frame(atTick: note.endTick), false, pitch)]
        }.sorted { ($0.frame, $0.on ? 1 : 0) < ($1.frame, $1.on ? 1 : 0) }

        guard let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: maximumFrames) else {
            throw SampledMelodyError.format
        }
        var out = [Float](repeating: 0, count: total)
        var position = 0
        var next = 0
        while position < total {
            // Events take effect at the start of the next render call, so
            // render exactly up to each event.
            while next < events.count && events[next].frame <= position {
                let e = events[next]
                if e.on { sampler.startNote(e.pitch, withVelocity: velocity, onChannel: 0) }
                else { sampler.stopNote(e.pitch, onChannel: 0) }
                next += 1
            }
            let until = next < events.count ? events[next].frame : total
            let frames = min(Int(maximumFrames), until - position, total - position)
            guard try engine.renderOffline(AVAudioFrameCount(frames), to: buffer) == .success,
                  let channels = buffer.floatChannelData
            else { throw SampledMelodyError.render }
            let count = Int(buffer.frameLength)
            let channelCount = Int(buffer.format.channelCount)
            for i in 0..<count {
                var sum: Float = 0
                for c in 0..<channelCount { sum += channels[c][i] }
                out[position + i] = sum / Float(channelCount)
            }
            position += count
        }

        // Fold the tail into the start, where it sounds when the loop repeats.
        for i in frameCount..<total { out[i - frameCount] += out[i] }
        var melody = Array(out[0..<frameCount])
        Renderer.normalize(&melody, peak: Renderer.melodyPeak)
        return melody
    }

    public enum SampledMelodyError: Error {
        case format, render
    }
}
