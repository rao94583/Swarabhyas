/// Scoring of what the player played (MIDI note-ons) against what the loop
/// expects. Times are in frames of the rendered loop, counted from the start
/// of playback and corrected so that frame f is when sample f was heard.

/// How one expected note was played.
public struct NoteResult: Hashable, Sendable {
    public enum Outcome: Hashable, Sendable {
        case onTime, early, late
        case wrongNote(played: Int)
        case missed
    }

    /// Expected sounding pitch.
    public var expected: Int
    public var outcome: Outcome
    /// Played minus expected onset, in milliseconds; nil when missed.
    public var timingErrorMs: Double?
    /// The largest error that still counts as on time, for this note.
    public var toleranceMs: Double

    public var isCorrectPitch: Bool {
        switch outcome {
        case .onTime, .early, .late: true
        case .wrongNote, .missed: false
        }
    }
}

/// The result of one scored phrase: a response interval in call-and-response
/// mode, or a phrase in play-along mode.
public struct SegmentResult: Hashable, Sendable {
    public var phraseIndex: Int
    public var notes: [NoteResult]
    /// Notes played within the segment that matched nothing.
    public var extraNotes: Int
}

public struct PerformanceTracker: Sendable {
    /// On time means within this many milliseconds...
    public static let onTimeMs = 40.0
    /// ...or this fraction of the note's length, whichever is smaller.
    public static let onTimeFraction = 0.25

    private struct Expected {
        var pitch: Int
        var onset: Int   // frame within the loop
        var length: Int  // frames
    }

    private struct Scored {
        var phraseIndex: Int
        var notes: [Expected]
    }

    private let scored: [Scored]
    private let frameCount: Int
    private let sampleRate: Double
    private var occurrence = 0
    private var pending: [(pitch: Int, frame: Int)] = []

    public init(_ rendered: RenderedLoop) {
        let loop = rendered.loop
        let timing = rendered.timing
        var scored: [Scored] = []
        for segment in loop.segments where segment.kind != .call {
            // A response interval echoes its call, one phrase length later.
            let shift = segment.kind == .response ? segment.endTick - segment.startTick : 0
            let notes = loop.notes.filter { $0.phraseIndex == segment.phraseIndex }.map { note in
                let onset = timing.frame(atTick: note.startTick + shift)
                return Expected(pitch: note.pitch + rendered.settings.transpose, onset: onset,
                                length: timing.frame(atTick: note.endTick + shift) - onset)
            }
            if !notes.isEmpty {
                scored.append(Scored(phraseIndex: segment.phraseIndex, notes: notes))
            }
        }
        self.scored = scored
        self.frameCount = rendered.frameCount
        self.sampleRate = Double(rendered.settings.sampleRate)
    }

    /// Records a note-on heard at `frame`.
    public mutating func noteOn(pitch: Int, frame: Int) {
        pending.append((pitch, frame))
    }

    /// Scores every segment that is complete by `frame`, in order.
    public mutating func advance(toFrame frame: Int) -> [SegmentResult] {
        var results: [SegmentResult] = []
        while !scored.isEmpty {
            let segment = scored[occurrence % scored.count]
            let base = (occurrence / scored.count) * frameCount
            let last = segment.notes[segment.notes.count - 1]
            let closes = base + last.onset + last.length / 2
            guard frame >= closes else { break }
            results.append(score(segment, base: base, closes: closes))
            pending.removeAll { $0.frame < closes }
            occurrence += 1
        }
        return results
    }

    private func score(_ segment: Scored, base: Int, closes: Int) -> SegmentResult {
        var used = Set<Int>()
        var notes: [NoteResult] = []
        for note in segment.notes {
            let onset = base + note.onset
            let window = note.length / 2
            let candidates = pending.indices.filter {
                !used.contains($0) && abs(pending[$0].frame - onset) <= window
            }
            let nearest = { (indices: [Int]) in indices.min { abs(pending[$0].frame - onset) < abs(pending[$1].frame - onset) } }
            let noteMs = Double(note.length) / sampleRate * 1000
            let tolerance = min(Self.onTimeMs, Self.onTimeFraction * noteMs)
            if let i = nearest(candidates.filter { pending[$0].pitch == note.pitch }) ?? nearest(candidates) {
                used.insert(i)
                let error = Double(pending[i].frame - onset) / sampleRate * 1000
                let outcome: NoteResult.Outcome =
                    pending[i].pitch != note.pitch ? .wrongNote(played: pending[i].pitch)
                    : abs(error) <= tolerance ? .onTime
                    : error < 0 ? .early : .late
                notes.append(NoteResult(expected: note.pitch, outcome: outcome, timingErrorMs: error, toleranceMs: tolerance))
            } else {
                notes.append(NoteResult(expected: note.pitch, outcome: .missed, timingErrorMs: nil, toleranceMs: tolerance))
            }
        }
        // Unmatched notes count as extra only within this phrase's windows:
        // earlier ones belong to the call, later ones to the next phrase.
        let first = segment.notes[0]
        let opens = base + first.onset - first.length / 2
        let extras = pending.indices.filter {
            !used.contains($0) && pending[$0].frame >= opens && pending[$0].frame < closes
        }.count
        return SegmentResult(phraseIndex: segment.phraseIndex, notes: notes, extraNotes: extras)
    }
}

/// Totals for a practice session, for the summary shown after stopping.
public struct SessionStats: Hashable, Sendable {
    /// Moving from one expected note to the next within a phrase.
    public struct Transition: Hashable, Sendable {
        public var from: Int
        public var to: Int
    }

    public struct TransitionStats: Hashable, Sendable {
        public var attempts = 0
        public var early = 0
        public var late = 0
        public var missed = 0
        /// Wrong notes played instead, by pitch.
        public var wrong: [Int: Int] = [:]

        public var problems: Int { early + late + missed + wrong.values.reduce(0, +) }
    }

    public private(set) var notes = 0
    public private(set) var correctPitch = 0
    public private(set) var onTime = 0
    public private(set) var extraNotes = 0
    public private(set) var timingErrorsMs: [Double] = []
    public private(set) var transitions: [Transition: TransitionStats] = [:]
    /// Wrong notes by how far off they were (played minus expected, in semitones).
    public private(set) var wrongIntervals: [Int: Int] = [:]

    public init() {}

    public mutating func add(_ result: SegmentResult) {
        extraNotes += result.extraNotes
        for (i, note) in result.notes.enumerated() {
            notes += 1
            if note.isCorrectPitch {
                correctPitch += 1
                if let error = note.timingErrorMs { timingErrorsMs.append(error) }
            }
            if note.outcome == .onTime { onTime += 1 }
            if case .wrongNote(let played) = note.outcome { wrongIntervals[played - note.expected, default: 0] += 1 }
            guard i > 0 else { continue }
            let transition = Transition(from: result.notes[i - 1].expected, to: note.expected)
            var stats = transitions[transition, default: TransitionStats()]
            stats.attempts += 1
            switch note.outcome {
            case .onTime: break
            case .early: stats.early += 1
            case .late: stats.late += 1
            case .missed: stats.missed += 1
            case .wrongNote(let played): stats.wrong[played, default: 0] += 1
            }
            transitions[transition] = stats
        }
    }

    /// Mean timing error of correctly pitched notes; positive means late.
    public var meanTimingMs: Double? {
        timingErrorsMs.isEmpty ? nil : timingErrorsMs.reduce(0, +) / Double(timingErrorsMs.count)
    }

    /// Standard deviation of the timing error: how consistent the timing is.
    public var timingSpreadMs: Double? {
        guard let mean = meanTimingMs, timingErrorsMs.count > 1 else { return nil }
        let variance = timingErrorsMs.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(timingErrorsMs.count - 1)
        return variance.squareRoot()
    }

    /// The transitions that most often went wrong, worst first.
    public func troubleSpots(minAttempts: Int = 3, limit: Int = 3) -> [(Transition, TransitionStats)] {
        transitions
            .filter { $0.value.attempts >= minAttempts && $0.value.problems > 0 }
            .sorted {
                let a = Double($0.value.problems) / Double($0.value.attempts)
                let b = Double($1.value.problems) / Double($1.value.attempts)
                return a != b ? a > b : $0.value.problems > $1.value.problems
            }
            .prefix(limit)
            .map { ($0.key, $0.value) }
    }

    /// If most notes were wrong by the same interval, that interval: the
    /// instrument is probably set to a different octave or transposition.
    public var consistentPitchOffset: Int? {
        guard let (interval, count) = wrongIntervals.max(by: { $0.value < $1.value }),
              count >= 4, 2 * count >= notes
        else { return nil }
        return interval
    }

    /// True when the session was clean enough to suggest a faster tempo.
    public var readyForFasterTempo: Bool {
        notes >= 20 && Double(correctPitch) >= 0.95 * Double(notes) && Double(onTime) >= 0.85 * Double(notes)
    }
}

public enum Calibration {
    /// Beats played before the player is expected to join in.
    public static let countInBeats = 4
    public static let minimumHits = 8

    /// The median offset, in milliseconds, of note-ons from the nearest beat
    /// of a click track that starts at frame 0. Notes during the count-in or
    /// more than 40% of a beat from any click are ignored. Returns nil until
    /// there are enough notes.
    public static func offsetMs(noteOnFrames: [Int], tempo: Int, sampleRate: Int) -> Double? {
        let framesPerBeat = 60 * Double(sampleRate) / Double(tempo)
        let offsets = noteOnFrames.compactMap { frame -> Double? in
            let beat = (Double(frame) / framesPerBeat).rounded()
            let offset = Double(frame) - beat * framesPerBeat
            guard beat >= Double(countInBeats), abs(offset) <= 0.4 * framesPerBeat else { return nil }
            return offset / Double(sampleRate) * 1000
        }.sorted()
        guard offsets.count >= minimumHits else { return nil }
        let mid = offsets.count / 2
        return offsets.count % 2 == 1 ? offsets[mid] : (offsets[mid - 1] + offsets[mid]) / 2
    }

    /// A click-only loop to play along with while calibrating.
    public static let clickTrack: Exercise = {
        do {
            return try Exercise(id: "calibration", title: "Calibration", summary: "",
                                notesPerBeat: 1, phrases: ["- - - -"])
        } catch {
            fatalError("Invalid calibration track: \(error)")
        }
    }()
}
