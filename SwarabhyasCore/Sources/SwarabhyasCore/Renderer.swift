import Foundation

/// Maps ticks to sample frames at a tempo. Every boundary is computed from
/// its absolute tick, never by accumulating rounded durations, so rounding
/// error never exceeds half a frame.
public struct Timing: Hashable, Sendable {
    public var tempo: Int
    public var sampleRate: Int

    public init(tempo: Int, sampleRate: Int) {
        precondition(tempo > 0 && sampleRate > 0)
        self.tempo = tempo
        self.sampleRate = sampleRate
    }

    /// round(tick * 60 * sampleRate / (tempo * ticksPerBeat)), exactly.
    public func frame(atTick tick: Int) -> Int {
        let num = Int64(tick) * 60 * Int64(sampleRate)
        let den = Int64(tempo) * Int64(ticksPerBeat)
        return Int((2 * num + den) / (2 * den))
    }

    /// The tick sounding at a frame, rounded down.
    public func tick(atFrame frame: Int) -> Int {
        Int(Int64(frame) * Int64(tempo) * Int64(ticksPerBeat) / (60 * Int64(sampleRate)))
    }
}

public struct RenderSettings: Hashable, Sendable {
    public var tempo: Int
    public var sampleRate: Int
    /// Semitones added to every written pitch.
    public var transpose: Int
    public var a4: Double
    /// Also click, more quietly, on each subdivision of the beat that the
    /// exercise uses: halfway for two notes per beat, thirds for triplets.
    public var subdivisionClicks: Bool
    /// No clicks in response intervals, so that the answer needn't start on
    /// the beat (for scoring with relative timing).
    public var silentResponses: Bool

    public init(tempo: Int, sampleRate: Int, transpose: Int = 0, a4: Double = 440,
                subdivisionClicks: Bool = false, silentResponses: Bool = false) {
        self.tempo = tempo
        self.sampleRate = sampleRate
        self.transpose = transpose
        self.a4 = a4
        self.subdivisionClicks = subdivisionClicks
        self.silentResponses = silentResponses
    }
}

/// One loop rendered to mono PCM. `melody` and `click` have the same length,
/// so two players started together stay in sync for every repetition.
public struct RenderedLoop: Sendable {
    public let loop: Loop
    public let settings: RenderSettings
    public let timing: Timing
    public let melody: [Float]
    public let click: [Float]

    public var frameCount: Int { melody.count }

    /// Position in the loop for a frame count since playback started (any
    /// non-negative value; it wraps around).
    public func position(atFrame frame: Int) -> Loop.Position {
        let f = ((frame % frameCount) + frameCount) % frameCount
        return loop.position(atTick: min(timing.tick(atFrame: f), loop.ticks - 1))
    }
}

public enum Renderer {
    public static let melodyPeak: Float = 0.5
    public static let clickPeak: Float = 0.5
    public static let accentClickGain: Float = 1
    public static let clickGain: Float = 0.6
    public static let subdivisionClickGain: Float = 0.25

    /// Relative amplitudes of the harmonics of the melody tone.
    static let harmonics: [Float] = [1, 0.18, 0.06]
    static let attackSeconds = 0.010
    static let releaseSeconds = 0.030
    static let clickSeconds = 0.025
    static let clickFrequency = 2000.0
    static let accentClickFrequency = 2800.0
    static let subdivisionClickFrequency = 1500.0

    public static func render(_ loop: Loop, settings: RenderSettings) -> RenderedLoop {
        let timing = Timing(tempo: settings.tempo, sampleRate: settings.sampleRate)
        let frameCount = timing.frame(atTick: loop.ticks)
        var melody = [Float](repeating: 0, count: frameCount)
        var click = [Float](repeating: 0, count: frameCount)
        let sr = Double(settings.sampleRate)

        melody.withUnsafeMutableBufferPointer { out in
            for note in loop.notes {
                let start = timing.frame(atTick: note.startTick)
                let length = timing.frame(atTick: note.endTick) - start
                let freq = Pitch.frequency(midi: note.pitch + settings.transpose, a4: settings.a4)
                // Keep attack and release within the note so that every note,
                // and therefore each loop boundary, starts and ends at silence.
                let attack = min(Int(attackSeconds * sr), length / 4)
                let release = min(Int(releaseSeconds * sr), length / 2)
                let step = 2 * Double.pi * freq / sr
                for n in 0..<length {
                    var env: Float = 1
                    if n < attack {
                        env = 0.5 - 0.5 * Float(cos(Double.pi * Double(n) / Double(attack)))
                    } else if n >= length - release {
                        env = 0.5 - 0.5 * Float(cos(Double.pi * Double(length - n) / Double(release)))
                    }
                    let phase = step * Double(n)
                    var s: Float = 0
                    for (h, amp) in harmonics.enumerated() {
                        s += amp * Float(sin(phase * Double(h + 1)))
                    }
                    out[start + n] = env * s
                }
            }
        }
        normalize(&melody, peak: melodyPeak)

        // A short decaying ping on every beat; the first beat of each phrase
        // and of each response interval is accented. Optionally a softer,
        // lower ping on each subdivision. Optionally none in response intervals.
        let segmentStarts = Set(loop.segments.map(\.startTick))
        let silent = settings.silentResponses ? loop.segments.filter { $0.kind == .response } : []
        let clickLength = Int(clickSeconds * sr)
        let subdivisions = settings.subdivisionClicks ? loop.exercise.subdivision : 1
        click.withUnsafeMutableBufferPointer { out in
            for k in 0..<loop.beats * subdivisions {
                let tick = k * ticksPerBeat / subdivisions
                if silent.contains(where: { $0.startTick <= tick && tick < $0.endTick }) { continue }
                let (frequency, relativeGain) =
                    k % subdivisions != 0 ? (subdivisionClickFrequency, subdivisionClickGain)
                    : segmentStarts.contains(tick) ? (accentClickFrequency, accentClickGain)
                    : (clickFrequency, clickGain)
                let start = timing.frame(atTick: tick)
                let step = 2 * Double.pi * frequency / sr
                let gain = clickPeak * relativeGain
                for n in 0..<min(clickLength, frameCount - start) {
                    let decay = exp(-Double(n) / (Double(clickLength) / 5))
                    let fadeOut = 1 - Double(n) / Double(clickLength)
                    out[start + n] = gain * Float(sin(step * Double(n)) * decay * fadeOut)
                }
            }
        }

        return RenderedLoop(loop: loop, settings: settings, timing: timing, melody: melody, click: click)
    }

    static func normalize(_ samples: inout [Float], peak: Float) {
        let max = samples.reduce(0) { Swift.max($0, abs($1)) }
        guard max > 0 else { return }
        let gain = peak / max
        for i in samples.indices { samples[i] *= gain }
    }
}
