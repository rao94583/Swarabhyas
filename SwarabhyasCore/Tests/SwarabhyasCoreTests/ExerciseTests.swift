import Testing
@testable import SwarabhyasCore

struct ExerciseTests {
    @Test func builtInExercisesAreValid() {
        let exercises = Exercise.builtIn
        #expect(exercises.count == 5)
        #expect(Set(exercises.map(\.id)).count == exercises.count, "ids must be unique")
        for exercise in exercises {
            let notesPerBeat = exercise.id == "groups-of-three" ? 3 : 2
            for phrase in exercise.phrases {
                #expect(phrase.ticks % ticksPerBeat == 0, "\(exercise.id) has a partial beat")
                #expect(phrase.events.allSatisfy { $0.ticks == ticksPerBeat / notesPerBeat })
            }
        }
    }

    @Test func groupsOfThreeAreTripletsUpAndDown() throws {
        let e = try #require(Exercise.builtIn.first { $0.id == "groups-of-three" })
        let names = e.phrases.flatMap(\.events).compactMap(\.pitch).map { Pitch.name(midi: $0) }
        let groups = stride(from: 0, to: names.count, by: 3).map { names[$0..<$0 + 3].joined(separator: " ") }
        #expect(groups == ["C4 D4 E4", "D4 E4 F4", "E4 F4 G4", "F4 G4 A4", "G4 A4 B4", "A4 B4 C5",
                           "C5 B4 A4", "B4 A4 G4", "A4 G4 F4", "G4 F4 E4", "F4 E4 D4", "E4 D4 C4"])
    }

    @Test func phraseDurations() throws {
        let byID = Dictionary(uniqueKeysWithValues: Exercise.builtIn.map { ($0.id, $0) })
        let beats = { (id: String) in try #require(byID[id]).phrases.map { $0.ticks / ticksPerBeat } }
        #expect(try beats("scale") == [4, 4])
        #expect(try beats("groups-of-three") == [4, 2, 4, 2])
        #expect(try beats("skipping-notes") == [4, 4, 4])
        #expect(try beats("changing-direction") == [4, 4, 4])
        #expect(try beats("chromatic") == [2, 2, 2, 2, 2, 2])
    }

    @Test func parsesRests() throws {
        let e = try Exercise(id: "x", title: "", summary: "", phrases: ["C4 - D4 -"])
        #expect(e.phrases[0].events.map(\.pitch) == [60, nil, 62, nil])
    }

    @Test func rejectsPartialBeats() {
        #expect(throws: Exercise.DefinitionError.partialBeat(exercise: "x", phrase: 1)) {
            try Exercise(id: "x", title: "", summary: "", phrases: ["C4 D4", "E4"])
        }
        #expect(throws: Exercise.DefinitionError.emptyPhrase(exercise: "x", phrase: 0)) {
            try Exercise(id: "x", title: "", summary: "", phrases: [""])
        }
    }
}

struct LoopTests {
    let scale = Exercise.builtIn[0]

    @Test func playAlongIsPhrasesBackToBack() {
        let loop = Loop(exercise: scale, mode: .playAlong)
        #expect(loop.beats == 8)
        #expect(loop.segments.map(\.kind) == [.play, .play])
        #expect(loop.notes.count == 16)
        #expect(loop.notes[8].startTick == 4 * ticksPerBeat)
    }

    @Test func callAndResponseAddsEqualSilence() {
        let exercise = Exercise.builtIn[1]  // groups of three: 4, 2, 4, 2 beats
        let loop = Loop(exercise: exercise, mode: .callAndResponse)
        #expect(loop.beats == 24)
        #expect(loop.segments.map(\.kind) == [.call, .response, .call, .response, .call, .response, .call, .response])
        #expect(loop.segments.map(\.beats) == [4, 4, 2, 2, 4, 4, 2, 2])
        // Second phrase starts after the first phrase and its response.
        #expect(loop.notes[12].startTick == 8 * ticksPerBeat)
    }

    @Test func positions() {
        let loop = Loop(exercise: scale, mode: .callAndResponse)
        let p0 = loop.position(atTick: 0)
        #expect(p0.segment.kind == .call && p0.beatInSegment == 0 && p0.note?.pitch == 60)
        // Beat 5 is in the first response interval: echoing the 3rd note (E4).
        let p5 = loop.position(atTick: 5 * ticksPerBeat)
        #expect(p5.segment.kind == .response && p5.beatInSegment == 1 && p5.note?.pitch == 64)
        #expect(p5.ticksIntoNote == 0)
        #expect(loop.position(atTick: 5 * ticksPerBeat + 100).ticksIntoNote == 100)
        let last = loop.position(atTick: loop.ticks - 1)
        #expect(last.segment.kind == .response && last.segment.phraseIndex == 1 && last.beatInSegment == 3)
    }
}
