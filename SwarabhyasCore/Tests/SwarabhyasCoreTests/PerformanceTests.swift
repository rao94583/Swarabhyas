import Testing
@testable import SwarabhyasCore

struct PerformanceTests {
    let scale = Exercise.builtIn[0]  // two 4-beat phrases, two notes per beat
    let sampleRate = 48000

    func render(_ mode: PracticeMode, tempo: Int = 60, transpose: Int = 0) -> RenderedLoop {
        Renderer.render(Loop(exercise: scale, mode: mode),
                        settings: RenderSettings(tempo: tempo, sampleRate: sampleRate, transpose: transpose))
    }

    func ms(_ ms: Double) -> Int { Int(ms * Double(sampleRate) / 1000) }

    /// Plays the expected notes of `segment` exactly, with optional changes.
    func perform(_ tracker: inout PerformanceTracker, _ r: RenderedLoop, segment: Loop.Segment,
                 loopIteration: Int = 0, transpose: Int = 0,
                 change: (Int, inout Int, inout Int) -> Bool = { _, _, _ in true }) {
        let shift = segment.kind == .response ? segment.endTick - segment.startTick : 0
        let notes = r.loop.notes.filter { $0.phraseIndex == segment.phraseIndex }
        for (i, note) in notes.enumerated() {
            var pitch = note.pitch + transpose
            var frame = loopIteration * r.frameCount + r.timing.frame(atTick: note.startTick + shift)
            if change(i, &pitch, &frame) { tracker.noteOn(pitch: pitch, frame: frame) }
        }
    }

    @Test func perfectEcho() {
        let r = render(.callAndResponse)
        var tracker = PerformanceTracker(r)
        let responses = r.loop.segments.filter { $0.kind == .response }
        for segment in responses { perform(&tracker, r, segment: segment) }
        let results = tracker.advance(toFrame: r.frameCount)
        #expect(results.count == 2)
        #expect(results.map(\.phraseIndex) == [0, 1])
        #expect(results.allSatisfy { $0.notes.count == 8 && $0.extraNotes == 0 })
        #expect(results.flatMap(\.notes).allSatisfy { $0.outcome == .onTime && $0.timingErrorMs == 0 })
    }

    @Test func notesPlayedDuringTheCallAreIgnored() {
        let r = render(.callAndResponse)
        var tracker = PerformanceTracker(r)
        let call = r.loop.segments[0]
        perform(&tracker, r, segment: call)  // playing along with the call
        let results = tracker.advance(toFrame: r.timing.frame(atTick: r.loop.segments[1].endTick))
        #expect(results.count == 1)
        #expect(results[0].notes.allSatisfy { $0.outcome == .missed })
        #expect(results[0].extraNotes == 0)
    }

    @Test func earlyLateWrongMissedExtra() {
        let r = render(.callAndResponse)  // 60 BPM: notes are 500 ms, on time is within 40 ms
        var tracker = PerformanceTracker(r)
        let response = r.loop.segments[1]
        perform(&tracker, r, segment: response) { i, pitch, frame in
            switch i {
            case 1: frame -= ms(30)          // early but within tolerance
            case 2: frame -= ms(100)         // early
            case 3: frame += ms(120)         // late
            case 4: pitch += 1               // wrong note
            case 5: return false             // missed
            default: break
            }
            return true
        }
        let extraFrame = r.timing.frame(atTick: response.startTick) + ms(1700)  // between notes 3 and 4
        tracker.noteOn(pitch: 50, frame: extraFrame)
        let result = tracker.advance(toFrame: r.timing.frame(atTick: response.endTick))[0]
        let outcomes = result.notes.map(\.outcome)
        #expect(outcomes == [.onTime, .onTime, .early, .late, .wrongNote(played: 68), .missed, .onTime, .onTime])
        #expect(abs(result.notes[2].timingErrorMs! + 100) < 0.1)
        #expect(abs(result.notes[3].timingErrorMs! - 120) < 0.1)
        #expect(result.notes[5].timingErrorMs == nil)
        #expect(result.extraNotes == 1)
    }

    @Test func toleranceShrinksForShortNotes() {
        // At 180 BPM in triplets a note lasts 111 ms; on time is within 27.8 ms.
        let exercise = Exercise.builtIn[1]
        let r = Renderer.render(Loop(exercise: exercise, mode: .playAlong),
                                settings: RenderSettings(tempo: 180, sampleRate: sampleRate))
        var tracker = PerformanceTracker(r)
        perform(&tracker, r, segment: r.loop.segments[0]) { i, _, frame in
            if i == 1 { frame += ms(35) }
            return true
        }
        let result = tracker.advance(toFrame: r.timing.frame(atTick: r.loop.segments[0].endTick) + ms(100))[0]
        #expect(abs(result.notes[0].toleranceMs - 27.78) < 0.01)
        #expect(result.notes[1].outcome == .late)
    }

    @Test func playAlongScoresEveryPhraseAcrossLoops() {
        let r = render(.playAlong)
        var tracker = PerformanceTracker(r)
        for iteration in 0..<3 {
            for segment in r.loop.segments { perform(&tracker, r, segment: segment, loopIteration: iteration) }
        }
        // Nothing is scored before a phrase's last note has had its chance.
        #expect(tracker.advance(toFrame: r.timing.frame(atTick: r.loop.segments[0].endTick) - ms(300)).isEmpty)
        let results = tracker.advance(toFrame: 3 * r.frameCount)
        #expect(results.map(\.phraseIndex) == [0, 1, 0, 1, 0, 1])
        #expect(results.flatMap(\.notes).allSatisfy { $0.outcome == .onTime })
        #expect(results.allSatisfy { $0.extraNotes == 0 })
    }

    @Test func earlyNoteOfTheNextPhraseIsNotExtra() {
        let r = render(.playAlong)
        var tracker = PerformanceTracker(r)
        perform(&tracker, r, segment: r.loop.segments[0])
        perform(&tracker, r, segment: r.loop.segments[1]) { i, _, frame in
            if i == 0 { frame -= ms(60) }  // rushing into phrase 2
            return true
        }
        let results = tracker.advance(toFrame: r.frameCount)
        #expect(results.map(\.extraNotes) == [0, 0])
        #expect(results[1].notes[0].outcome == .early)
    }

    @Test func expectsSoundingPitch() {
        let r = render(.playAlong, transpose: 2)
        var tracker = PerformanceTracker(r)
        perform(&tracker, r, segment: r.loop.segments[0], transpose: 2)
        let result = tracker.advance(toFrame: r.timing.frame(atTick: r.loop.segments[0].endTick))[0]
        #expect(result.notes.first?.expected == 62)
        #expect(result.notes.allSatisfy { $0.outcome == .onTime })
    }

    @Test func sessionStats() {
        let r = render(.callAndResponse)
        var tracker = PerformanceTracker(r)
        var stats = SessionStats()
        let response = r.loop.segments[1]  // C D E F G A B C
        for iteration in 0..<4 {
            perform(&tracker, r, segment: response, loopIteration: iteration) { i, pitch, frame in
                if i == 3 { frame += ms(80) }            // E→F always late
                if i == 6 && iteration < 2 { pitch = 70 } // A→B wrong twice (B♭)
                return true
            }
        }
        for result in tracker.advance(toFrame: 4 * r.frameCount) { stats.add(result) }
        // Phrase 2 was never played: 4 × 8 notes missed.
        #expect(stats.notes == 64)
        #expect(stats.correctPitch == 30)
        #expect(stats.onTime == 26)
        #expect(abs(stats.meanTimingMs! - 80 * 4 / 30) < 0.1)
        // Seven always-missed transitions in phrase 2, E→F always late, A→B half wrong.
        let trouble = stats.troubleSpots(limit: 20)
        #expect(trouble.count == 9)
        #expect(stats.troubleSpots().count == 3)
        let ef = trouble.first { $0.0 == .init(from: 64, to: 65) }
        #expect(ef?.1.late == 4 && ef?.1.attempts == 4)
        #expect(trouble.last?.0 == .init(from: 69, to: 71))
        #expect(trouble.last?.1.wrong == [70: 2])
        #expect(!stats.readyForFasterTempo)
    }

    // MARK: Relative timing (echo mode). At 60 BPM the scale's notes are 500 ms.

    func relative() -> (RenderedLoop, PerformanceTracker, Loop.Segment) {
        let r = render(.callAndResponse)
        return (r, PerformanceTracker(r, relativeTiming: true), r.loop.segments[1])
    }

    func frame(_ r: RenderedLoop, _ tick: Int) -> Int { r.timing.frame(atTick: tick) }

    @Test(arguments: [-200.0, 0, 300, 450])
    func comingInEarlyOrLateCostsNothing(offsetMs: Double) {
        var (r, tracker, response) = relative()
        perform(&tracker, r, segment: response) { _, _, frame in frame += ms(offsetMs); return true }
        let result = tracker.advance(toFrame: r.frameCount)[0]
        #expect(result.notes.allSatisfy { $0.outcome == .onTime && abs($0.timingErrorMs!) < 0.1 })
        #expect(abs(result.entryOffsetMs! - offsetMs) < 0.1)
        #expect(result.extraNotes == 0)
    }

    @Test func absoluteTimingMisreadsALateAnswer() {
        let r = render(.callAndResponse)
        var tracker = PerformanceTracker(r)
        perform(&tracker, r, segment: r.loop.segments[1]) { _, _, frame in frame += ms(300); return true }
        let result = tracker.advance(toFrame: r.frameCount)[0]
        #expect(!result.notes.contains { $0.outcome == .onTime })
        #expect(result.entryOffsetMs == nil)
    }

    @Test func scoredAsSoonAsTheLastNoteIsDue() {
        var (r, tracker, response) = relative()
        perform(&tracker, r, segment: response) { _, _, frame in frame += ms(100); return true }
        // The last note is due 3.5 s into the response, 100 ms late; it has
        // half its length to arrive.
        let due = frame(r, response.startTick) + ms(3500 + 100 + 250)
        #expect(tracker.advance(toFrame: due - 1).isEmpty)
        #expect(tracker.advance(toFrame: due).count == 1)
    }

    @Test func aPauseEndsTheAnswer() {
        var (r, tracker, response) = relative()
        perform(&tracker, r, segment: response) { i, _, frame in frame += ms(100); return i < 3 }
        // Notes are 500 ms apart, so a pause of 500 ms + half a beat closes it.
        let lastNote = frame(r, response.startTick) + ms(1000 + 100)
        #expect(tracker.advance(toFrame: lastNote + ms(999)).isEmpty)
        let result = tracker.advance(toFrame: lastNote + ms(1000))[0]
        #expect(result.notes.map(\.outcome) == [.onTime, .onTime, .onTime] + Array(repeating: .missed, count: 5))
    }

    @Test func theNextCallEndsTheAnswer() {
        var (r, tracker, response) = relative()
        perform(&tracker, r, segment: response) { _, _, frame in frame += ms(600); return true }
        let end = frame(r, response.endTick)
        #expect(tracker.advance(toFrame: end - 1).isEmpty)
        let result = tracker.advance(toFrame: end)[0]
        #expect(result.notes.prefix(7).allSatisfy { $0.outcome == .onTime })
        #expect(result.notes[7].outcome == .missed)
    }

    @Test func nothingPlayed() {
        var (r, tracker, response) = relative()
        let result = tracker.advance(toFrame: frame(r, response.endTick))[0]
        #expect(result.notes.allSatisfy { $0.outcome == .missed })
        #expect(result.entryOffsetMs == nil)
    }

    @Test func aMissedFirstNoteOrAStrayDoesNotShiftTheAnswer() {
        var (r, tracker, response) = relative()
        perform(&tracker, r, segment: response) { i, _, frame in frame += ms(300); return i > 0 }
        tracker.noteOn(pitch: 50, frame: frame(r, response.startTick) - ms(200))  // a stray before it
        let result = tracker.advance(toFrame: r.frameCount)[0]
        #expect(result.notes[0].outcome == .missed)
        #expect(result.notes.dropFirst().allSatisfy { $0.outcome == .onTime })
        #expect(abs(result.entryOffsetMs! - 300) < 0.1)
        #expect(result.extraNotes == 1)
    }

    @Test func playingAlongWithTheCallIsNotTheAnswer() {
        var (r, tracker, response) = relative()
        perform(&tracker, r, segment: r.loop.segments[0])
        let result = tracker.advance(toFrame: frame(r, response.endTick))[0]
        #expect(result.notes.allSatisfy { $0.outcome == .missed })
        #expect(result.extraNotes == 0)
    }

    @Test func aDifferentTempoStillShows() {
        var (r, tracker, response) = relative()
        // Each note 50 ms later than the one before: slower than the call.
        // Relative to the median, the errors run from -175 to +175 ms.
        perform(&tracker, r, segment: response) { i, _, frame in frame += ms(50 * Double(i)); return true }
        let result = tracker.advance(toFrame: r.frameCount)[0]
        #expect(result.notes.map(\.outcome) == [.early, .early, .early, .onTime, .onTime, .late, .late, .late])
    }

    @Test func sessionStatsCollectEntryOffsets() {
        var (r, tracker, response) = relative()
        var stats = SessionStats()
        for (iteration, offset) in [100.0, 300].enumerated() {
            perform(&tracker, r, segment: response, loopIteration: iteration) { _, _, frame in
                frame += ms(offset); return true
            }
        }
        for result in tracker.advance(toFrame: 2 * r.frameCount) { stats.add(result) }
        #expect(abs(stats.meanEntryMs! - 200) < 0.1)
        #expect(stats.onTime == 16)
    }

    @Test func detectsAnOctaveMismatch() {
        let r = render(.playAlong)
        var tracker = PerformanceTracker(r)
        var stats = SessionStats()
        for segment in r.loop.segments {
            perform(&tracker, r, segment: segment) { _, pitch, _ in pitch += 12; return true }
        }
        for result in tracker.advance(toFrame: r.frameCount) { stats.add(result) }
        #expect(stats.correctPitch == 0)
        #expect(stats.wrongIntervals == [12: 16])
        #expect(stats.consistentPitchOffset == 12)
    }
}
