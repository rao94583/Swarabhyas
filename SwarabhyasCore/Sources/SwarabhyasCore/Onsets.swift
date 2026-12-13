/// Finds where notes start in a recording: points where the sound rises
/// sharply out of relative quiet. Meant for separated notes, such as those
/// played to measure the input delay, not for continuous legato playing.
public enum OnsetDetector {
    /// Envelope resolution.
    static let blockSeconds = 0.001
    /// The sound must have been quiet this long before a new onset counts.
    static let quietSeconds = 0.05
    /// The onset is placed where the sound first reaches this fraction of
    /// the note's early peak.
    static let onsetFraction: Float = 0.1

    /// Frames at which notes start.
    public static func onsets(_ samples: [Float], sampleRate: Int) -> [Int] {
        let block = max(1, Int(blockSeconds * Double(sampleRate)))
        let envelope = stride(from: 0, to: samples.count, by: block).map { start in
            samples[start..<min(start + block, samples.count)].reduce(0) { max($0, abs($1)) }
        }
        guard !envelope.isEmpty else { return [] }
        // Background level: a low percentile, robust to the notes themselves.
        let noise = envelope.sorted()[envelope.count / 5]
        let high = max(8 * noise, 0.01)
        let low = max(3 * noise, 0.004)
        let quietBlocks = Int(quietSeconds / blockSeconds)
        let peakBlocks = Int(0.05 / blockSeconds)

        var result: [Int] = []
        // Armed after enough quiet; rising through `low` on the way to `high`
        // doesn't disarm it, only an onset does.
        var armed = true
        var quietFor = quietBlocks
        for b in envelope.indices {
            if envelope[b] < low {
                quietFor += 1
                if quietFor >= quietBlocks { armed = true }
            } else {
                quietFor = 0
            }
            if armed && envelope[b] >= high {
                let peak = envelope[b..<min(b + peakBlocks, envelope.count)].max()!
                let level = onsetFraction * peak
                // Walk back to where this rise began, then find the first
                // sample at the onset level.
                var first = b
                while first > 0 && envelope[first - 1] >= level && b - first < quietBlocks { first -= 1 }
                let start = first * block
                let onset = samples[start...].firstIndex { abs($0) >= level } ?? start
                result.append(onset)
                armed = false
            }
        }
        return result
    }
}

public enum InputDelay {
    public static let minimumNotes = 5
    /// A note-on is paired with a sound onset only if they are this close.
    static let maximumSeconds = 0.15

    public struct Measurement: Hashable, Sendable {
        /// Median of MIDI time minus sound onset; positive when MIDI arrives later.
        public var delayMs: Double
        /// Median absolute deviation, a robust measure of the spread.
        public var spreadMs: Double
        public var notes: Int
    }

    /// Pairs each note-on with the nearest sound onset (both in frames of
    /// the same recording) and summarizes the differences. Nil when fewer
    /// than `minimumNotes` pair up.
    public static func measure(noteOnFrames: [Int], onsetFrames: [Int], sampleRate: Int) -> Measurement? {
        let limit = Int(maximumSeconds * Double(sampleRate))
        let delays = noteOnFrames.compactMap { noteOn -> Double? in
            guard let onset = onsetFrames.min(by: { abs($0 - noteOn) < abs($1 - noteOn) }),
                  abs(noteOn - onset) <= limit
            else { return nil }
            return Double(noteOn - onset) / Double(sampleRate) * 1000
        }
        guard delays.count >= minimumNotes else { return nil }
        let delay = median(delays)
        return Measurement(delayMs: delay, spreadMs: median(delays.map { abs($0 - delay) }), notes: delays.count)
    }

    static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
    }
}
