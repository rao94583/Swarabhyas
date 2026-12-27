/// One full repetition of an exercise in a practice mode, laid out in ticks.
/// In play-along mode the phrases follow each other directly; in
/// call-and-response mode each phrase is followed by an equally long
/// response interval in which only the metronome sounds.
public struct Loop: Hashable, Sendable {
    public enum SegmentKind: Hashable, Sendable {
        case play, call, response
    }

    /// A phrase, or the response interval after one.
    public struct Segment: Hashable, Sendable {
        public var kind: SegmentKind
        public var phraseIndex: Int
        public var startTick: Int
        public var endTick: Int

        public var beats: Int { (endTick - startTick) / ticksPerBeat }
    }

    /// A sounding note at its written (untransposed) pitch.
    public struct Note: Hashable, Sendable {
        public var pitch: Int
        public var startTick: Int
        public var endTick: Int
        public var phraseIndex: Int
        /// Index among the sounding notes of its phrase.
        public var indexInPhrase: Int
    }

    public let exercise: Exercise
    public let mode: PracticeMode
    public let segments: [Segment]
    public let notes: [Note]
    public let ticks: Int

    public init(exercise: Exercise, mode: PracticeMode) {
        var segments: [Segment] = []
        var notes: [Note] = []
        var tick = 0
        for (p, phrase) in exercise.phrases.enumerated() {
            let start = tick
            var i = 0
            for event in phrase.events {
                if let pitch = event.pitch {
                    notes.append(Note(pitch: pitch, startTick: tick, endTick: tick + event.ticks,
                                      phraseIndex: p, indexInPhrase: i))
                    i += 1
                }
                tick += event.ticks
            }
            switch mode {
            case .playAlong:
                segments.append(Segment(kind: .play, phraseIndex: p, startTick: start, endTick: tick))
            case .callAndResponse:
                segments.append(Segment(kind: .call, phraseIndex: p, startTick: start, endTick: tick))
                segments.append(Segment(kind: .response, phraseIndex: p, startTick: tick, endTick: tick + phrase.ticks))
                tick += phrase.ticks
            }
        }
        self.exercise = exercise
        self.mode = mode
        self.segments = segments
        self.notes = notes
        self.ticks = tick
    }

    public var beats: Int { ticks / ticksPerBeat }

    /// Where a tick (0 ..< ticks) falls in the loop.
    public struct Position: Hashable, Sendable {
        public var segment: Segment
        /// The tick itself, within the loop.
        public var tick: Int
        /// Beat within the segment, from 0.
        public var beatInSegment: Int
        /// The note sounding (or, in a response interval, the note to echo)
        /// at this time, if any.
        public var note: Note?
        /// How far into `note` this time is.
        public var ticksIntoNote: Int?
    }

    public func position(atTick tick: Int) -> Position {
        let segment = segments.last { $0.startTick <= tick } ?? segments[0]
        let beat = (tick - segment.startTick) / ticksPerBeat
        // In a response interval, point at the corresponding note of the call.
        let noteTick = segment.kind == .response ? tick - (segment.endTick - segment.startTick) : tick
        let note = notes.first { $0.startTick <= noteTick && noteTick < $0.endTick }
        return Position(segment: segment, tick: tick, beatInSegment: beat, note: note,
                        ticksIntoNote: note.map { noteTick - $0.startTick })
    }
}
