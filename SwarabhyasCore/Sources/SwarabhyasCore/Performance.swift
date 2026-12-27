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
    /// With relative timing, how far the whole answer was from the beat, in
    /// milliseconds (positive means late); the notes' timing errors are
    /// measured after removing it. Nil with absolute timing or no notes played.
    public var entryOffsetMs: Double? = nil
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
        /// Relative timing only: the answer counts from `opens` to `end`
        /// (frames within the loop), and closes after `silence` frames
        /// without a note.
        var relative = false
        var opens = 0
        var end = 0
        var silence = 0
    }

    private let scored: [Scored]
    private let frameCount: Int
    private let sampleRate: Double
    private var occurrence = 0
    private var pending: [(pitch: Int, frame: Int)] = []

    /// With `relativeTiming`, a response interval is scored for timing
    /// relative to when the answer started rather than to the beat: notes
    /// are compared after removing the answer's median offset from the beat,
    /// so coming in early or late costs nothing, but unsteady notes or a
    /// different tempo still do. The answer starts with the first note after
    /// the call (or within half a note before its end) and is scored once
    /// its last note is due, after a pause longer than any in the phrase, or
    /// when the next call starts, whichever comes first.
    public init(_ rendered: RenderedLoop, relativeTiming: Bool = false) {
        let loop = rendered.loop
        let timing = rendered.timing
        let halfBeat = timing.frame(atTick: ticksPerBeat) / 2
        var scored: [Scored] = []
        for segment in loop.segments where segment.kind != .call {
            // A response interval echoes its call, one phrase length later.
            let shift = segment.kind == .response ? segment.endTick - segment.startTick : 0
            let notes = loop.notes.filter { $0.phraseIndex == segment.phraseIndex }.map { note in
                let onset = timing.frame(atTick: note.startTick + shift)
                return Expected(pitch: note.pitch + rendered.settings.transpose, onset: onset,
                                length: timing.frame(atTick: note.endTick + shift) - onset)
            }
            guard !notes.isEmpty else { continue }
            var s = Scored(phraseIndex: segment.phraseIndex, notes: notes)
            if relativeTiming && segment.kind == .response {
                let gaps = zip(notes, notes.dropFirst()).map { $1.onset - $0.onset }
                s.relative = true
                s.opens = timing.frame(atTick: segment.startTick) - notes[0].length / 2
                s.end = timing.frame(atTick: segment.endTick)
                s.silence = (gaps.max() ?? 0) + halfBeat
            }
            scored.append(s)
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
            let closes: Int
            if segment.relative {
                guard let (result, end) = scoreRelative(segment, base: base, now: frame) else { break }
                results.append(result)
                closes = end
            } else {
                let last = segment.notes[segment.notes.count - 1]
                closes = base + last.onset + last.length / 2
                guard frame >= closes else { break }
                results.append(score(segment, base: base, closes: closes))
            }
            pending.removeAll { $0.frame < closes }
            occurrence += 1
        }
        return results
    }

    private func score(_ segment: Scored, base: Int, closes: Int) -> SegmentResult {
        let matches = match(segment.notes, at: base, among: Array(pending.indices))
        // Unmatched notes count as extra only within this phrase's windows:
        // earlier ones belong to the call, later ones to the next phrase.
        let first = segment.notes[0]
        let opens = base + first.onset - first.length / 2
        let used = Set(matches.compactMap { $0 })
        let extras = pending.indices.filter {
            !used.contains($0) && pending[$0].frame >= opens && pending[$0].frame < closes
        }.count
        return SegmentResult(phraseIndex: segment.phraseIndex,
                             notes: results(segment.notes, at: base, matches), extraNotes: extras)
    }

    /// The result of a response scored with relative timing and the frame at
    /// which it closed, or nil if it is still open at `now`.
    private func scoreRelative(_ segment: Scored, base: Int, now: Int) -> (SegmentResult, Int)? {
        let opens = base + segment.opens
        let end = base + segment.end
        let answer = { (before: Int) in
            self.pending.indices.filter { self.pending[$0].frame >= opens && self.pending[$0].frame < min(before, end) }
        }
        var closes = end
        if let latest = answer(now).map({ pending[$0].frame }).max() {
            let last = segment.notes[segment.notes.count - 1]
            let offset = bestOffset(segment.notes, base: base, among: answer(now))
            closes = min(end, latest + segment.silence, base + offset + last.onset + last.length / 2)
        }
        guard now >= closes else { return nil }
        let played = answer(closes)
        let offset = played.isEmpty ? 0 : bestOffset(segment.notes, base: base, among: played)
        let matches = match(segment.notes, at: base + offset, among: played)
        let result = SegmentResult(phraseIndex: segment.phraseIndex,
                                   notes: results(segment.notes, at: base + offset, matches),
                                   extraNotes: played.count - matches.compactMap { $0 }.count,
                                   entryOffsetMs: played.isEmpty ? nil : Double(offset) / sampleRate * 1000)
        return (result, closes)
    }

    /// How far, in frames, the played notes (not empty) are from the beat.
    /// Tries lining up the first note played with the first note expected,
    /// and each of the first few notes played with an early expected note of
    /// the same pitch, in case the answer began with a stray or a missed
    /// note; keeps the one that matches the most right notes, then moves it
    /// to their median timing error.
    private func bestOffset(_ notes: [Expected], base: Int, among indices: [Int]) -> Int {
        let played = indices.sorted { pending[$0].frame < pending[$1].frame }
        var candidates = [pending[played[0]].frame - base - notes[0].onset]
        for i in played.prefix(3) {
            for note in notes.prefix(3) where note.pitch == pending[i].pitch {
                candidates.append(pending[i].frame - base - note.onset)
            }
        }
        // Timing errors of the right notes at an offset.
        let errors = { (offset: Int) in
            zip(notes, self.match(notes, at: base + offset, among: indices)).compactMap { note, i in
                i.flatMap { self.pending[$0].pitch == note.pitch ? self.pending[$0].frame - base - offset - note.onset : nil }
            }
        }
        let scoredCandidates = candidates.map { offset in
            let e = errors(offset)
            return (offset: offset, right: e.count, spread: e.reduce(0) { $0 + abs($1) })
        }
        let best = scoredCandidates.max {
            $0.right != $1.right ? $0.right < $1.right : $0.spread > $1.spread
        }!
        let e = errors(best.offset).sorted()
        guard !e.isEmpty else { return best.offset }
        let median = e.count % 2 == 1 ? e[e.count / 2] : (e[e.count / 2 - 1] + e[e.count / 2]) / 2
        return best.offset + median
    }

    /// For each expected note, with onsets counted from `base`, the index of
    /// the nearest unused played note within half the note's length,
    /// preferring the right pitch.
    private func match(_ notes: [Expected], at base: Int, among indices: [Int]) -> [Int?] {
        var used = Set<Int>()
        return notes.map { note in
            let onset = base + note.onset
            let candidates = indices.filter {
                !used.contains($0) && abs(pending[$0].frame - onset) <= note.length / 2
            }
            let nearest = { (indices: [Int]) in indices.min { abs(pending[$0].frame - onset) < abs(pending[$1].frame - onset) } }
            let i = nearest(candidates.filter { pending[$0].pitch == note.pitch }) ?? nearest(candidates)
            if let i { used.insert(i) }
            return i
        }
    }

    private func results(_ notes: [Expected], at base: Int, _ matches: [Int?]) -> [NoteResult] {
        zip(notes, matches).map { note, i in
            let noteMs = Double(note.length) / sampleRate * 1000
            let tolerance = min(Self.onTimeMs, Self.onTimeFraction * noteMs)
            guard let i else {
                return NoteResult(expected: note.pitch, outcome: .missed, timingErrorMs: nil, toleranceMs: tolerance)
            }
            let error = Double(pending[i].frame - base - note.onset) / sampleRate * 1000
            let outcome: NoteResult.Outcome =
                pending[i].pitch != note.pitch ? .wrongNote(played: pending[i].pitch)
                : abs(error) <= tolerance ? .onTime
                : error < 0 ? .early : .late
            return NoteResult(expected: note.pitch, outcome: outcome, timingErrorMs: error, toleranceMs: tolerance)
        }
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
    /// With relative timing, how far each answer was from the beat.
    public private(set) var entryOffsetsMs: [Double] = []
    public private(set) var transitions: [Transition: TransitionStats] = [:]
    /// Wrong notes by how far off they were (played minus expected, in semitones).
    public private(set) var wrongIntervals: [Int: Int] = [:]

    public init() {}

    public mutating func add(_ result: SegmentResult) {
        extraNotes += result.extraNotes
        if let offset = result.entryOffsetMs { entryOffsetsMs.append(offset) }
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

    /// Mean offset of the answers from the beat, with relative timing; positive means late.
    public var meanEntryMs: Double? {
        entryOffsetsMs.isEmpty ? nil : entryOffsetsMs.reduce(0, +) / Double(entryOffsetsMs.count)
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
        Self.isClean(notes: notes, correctPitch: correctPitch, onTime: onTime)
    }

    /// At least 20 notes, 95% of them right and 85% on time.
    public static func isClean(notes: Int, correctPitch: Int, onTime: Int) -> Bool {
        notes >= 20 && Double(correctPitch) >= 0.95 * Double(notes) && Double(onTime) >= 0.85 * Double(notes)
    }
}
