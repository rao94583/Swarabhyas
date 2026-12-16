import Foundation
import Testing
@testable import SwarabhyasCore

struct RendererTests {
    let scale = Exercise.builtIn[0]

    @Test(arguments: [60, 90, 120, 73, 30, 180], [44100, 48000])
    func loopFrameCounts(tempo: Int, sampleRate: Int) {
        for exercise in Exercise.builtIn {
            for mode in PracticeMode.allCases {
                let loop = Loop(exercise: exercise, mode: mode)
                let rendered = Renderer.render(loop, settings: RenderSettings(tempo: tempo, sampleRate: sampleRate))
                let exact = Double(loop.beats) * 60 / Double(tempo) * Double(sampleRate)
                #expect(abs(Double(rendered.frameCount) - exact) <= 0.5)
                #expect(rendered.click.count == rendered.frameCount)
            }
        }
    }

    @Test func exactFrameCounts() {
        let loop = Loop(exercise: scale, mode: .playAlong)  // 8 beats
        let frames = { (tempo: Int) in Renderer.render(loop, settings: RenderSettings(tempo: tempo, sampleRate: 48000)).frameCount }
        #expect(frames(60) == 384_000)
        #expect(frames(90) == 256_000)
        #expect(frames(120) == 192_000)
        #expect(frames(73) == 315_616)  // 315616.44 rounded
    }

    @Test func boundariesComeFromAbsoluteTicks() {
        // At 73 BPM a half beat is 19726.03 frames; accumulating rounded
        // durations would drift, absolute rounding never errs by more than 0.5.
        let timing = Timing(tempo: 73, sampleRate: 48000)
        for tick in stride(from: 0, through: 100 * ticksPerBeat, by: ticksPerBeat / 2) {
            let exact = Double(tick) / Double(ticksPerBeat) * 60 / 73 * 48000
            #expect(abs(Double(timing.frame(atTick: tick)) - exact) <= 0.5)
        }
    }

    @Test func clicksOnEveryBeat() {
        let loop = Loop(exercise: Exercise.builtIn[1], mode: .callAndResponse)
        let r = Renderer.render(loop, settings: RenderSettings(tempo: 73, sampleRate: 48000))
        let onsets = Self.onsets(r.click)
        #expect(onsets == (0..<loop.beats).map { r.timing.frame(atTick: $0 * ticksPerBeat) })
        // Accents (louder) at the start of each call and response.
        let accented = onsets.filter { r.click[$0..<$0 + 200].map(abs).max()! > 0.4 }
        #expect(accented == loop.segments.map { r.timing.frame(atTick: $0.startTick) })
    }

    @Test(arguments: [("scale", 2), ("groups-of-three", 3)])
    func subdivisionClicks(id: String, subdivision: Int) throws {
        let exercise = try #require(Exercise.builtIn.first { $0.id == id })
        #expect(exercise.subdivision == subdivision)
        let loop = Loop(exercise: exercise, mode: .callAndResponse)
        var settings = RenderSettings(tempo: 73, sampleRate: 48000)
        let plain = Renderer.render(loop, settings: settings)
        settings.subdivisionClicks = true
        let r = Renderer.render(loop, settings: settings)
        let expected = (0..<loop.beats * subdivision).map { r.timing.frame(atTick: $0 * ticksPerBeat / subdivision) }
        #expect(Self.onsets(r.click) == expected)
        // Subdivision clicks are softer than beat clicks, and the beats are unchanged.
        for (k, onset) in expected.enumerated() {
            let peak = r.click[onset..<onset + 200].map(abs).max()!
            if k % subdivision == 0 {
                #expect(Array(r.click[onset..<onset + 1200]) == Array(plain.click[onset..<onset + 1200]))
            } else {
                #expect(peak < 0.5 * Renderer.clickPeak * Renderer.clickGain)
            }
        }
        #expect(r.melody == plain.melody)
    }

    @Test func melodyNotesStartOnTheirFrames() {
        let loop = Loop(exercise: scale, mode: .playAlong)
        let r = Renderer.render(loop, settings: RenderSettings(tempo: 73, sampleRate: 48000))
        for note in loop.notes {
            let start = r.timing.frame(atTick: note.startTick)
            #expect(abs(r.melody[start]) < 1e-6, "every note starts from silence")
            #expect(r.melody[start + 1..<start + 100].contains { abs($0) > 1e-4 }, "and sounds right away")
        }
    }

    @Test func melodyIsSilentInResponseIntervals() {
        for exercise in Exercise.builtIn {
            let loop = Loop(exercise: exercise, mode: .callAndResponse)
            let r = Renderer.render(loop, settings: RenderSettings(tempo: 90, sampleRate: 44100))
            for segment in loop.segments where segment.kind == .response {
                let range = r.timing.frame(atTick: segment.startTick)..<r.timing.frame(atTick: segment.endTick)
                #expect(r.melody[range].allSatisfy { $0 == 0 })
                #expect(r.click[range].contains { $0 != 0 }, "metronome continues")
            }
        }
    }

    @Test func silentResponses() {
        let loop = Loop(exercise: scale, mode: .callAndResponse)
        let r = Renderer.render(loop, settings: RenderSettings(tempo: 90, sampleRate: 44100, subdivisionClicks: true,
                                                               silentResponses: true))
        for segment in loop.segments {
            let range = r.timing.frame(atTick: segment.startTick)..<r.timing.frame(atTick: segment.endTick)
            if segment.kind == .response {
                #expect(r.click[range].allSatisfy { $0 == 0 })
            } else {
                #expect(Self.onsets(Array(r.click[range])).count == segment.beats * scale.subdivision)
            }
        }
    }

    @Test func loopEdgesAreQuiet() {
        for exercise in Exercise.builtIn {
            for mode in PracticeMode.allCases {
                let r = Renderer.render(Loop(exercise: exercise, mode: mode),
                                        settings: RenderSettings(tempo: 180, sampleRate: 48000))
                #expect(abs(r.melody.first!) < 1e-6)
                #expect(abs(r.melody.last!) < 1e-3)
                #expect(abs(r.click.last!) < 1e-6)
            }
        }
    }

    @Test func noDiscontinuitiesAcrossTheLoopBoundary() {
        // Play the loop twice in a row and look for jumps larger than the
        // steepest slope of the tone itself.
        let r = Renderer.render(Loop(exercise: scale, mode: .playAlong),
                                settings: RenderSettings(tempo: 120, sampleRate: 48000))
        let twice = r.melody + r.melody
        let maxStep = zip(twice, twice.dropFirst()).map { abs($1 - $0) }.max()!
        let highest = Pitch.frequency(midi: 72)
        let toneSlope = Float(2 * Double.pi * highest * 1.6 / 48000) * Renderer.melodyPeak
        #expect(maxStep < toneSlope)
    }

    @Test func peakLevels() {
        let r = Renderer.render(Loop(exercise: scale, mode: .playAlong), settings: RenderSettings(tempo: 60, sampleRate: 48000))
        #expect(abs(r.melody.map(abs).max()! - Renderer.melodyPeak) < 1e-6)
        #expect(r.click.map(abs).max()! <= Renderer.clickPeak)
    }

    @Test func transposition() {
        let loop = Loop(exercise: scale, mode: .playAlong)
        let settings = RenderSettings(tempo: 60, sampleRate: 48000)
        var up = settings
        up.transpose = 2
        var octave = settings
        octave.transpose = -12
        // First note (C4, half a second) measured by zero crossings.
        #expect(abs(Self.frequency(Renderer.render(loop, settings: settings), noteIndex: 0) - 261.63) < 1)
        #expect(abs(Self.frequency(Renderer.render(loop, settings: up), noteIndex: 0) - 293.66) < 1)
        #expect(abs(Self.frequency(Renderer.render(loop, settings: octave), noteIndex: 0) - 130.81) < 1)
        // Transposition changes pitch, never timing.
        #expect(Renderer.render(loop, settings: up).frameCount == Renderer.render(loop, settings: settings).frameCount)
    }

    @Test func positionsFromFrames() {
        let loop = Loop(exercise: scale, mode: .callAndResponse)
        let r = Renderer.render(loop, settings: RenderSettings(tempo: 60, sampleRate: 48000))
        #expect(r.position(atFrame: 0).note?.pitch == 60)
        #expect(r.position(atFrame: 4 * 48000).segment.kind == .response)
        #expect(r.position(atFrame: r.frameCount + 24000).note?.pitch == 62, "wraps around")
        #expect(r.position(atFrame: r.frameCount - 1).segment.phraseIndex == 1)
    }

    /// Frames where a click starts: nonzero after at least 1000 silent frames.
    static func onsets(_ samples: [Float]) -> [Int] {
        var result: [Int] = []
        var silence = 1000
        for (i, s) in samples.enumerated() {
            if s != 0 {
                if silence >= 1000 { result.append(i == 0 ? 0 : i - 1) }
                silence = 0
            } else {
                silence += 1
            }
        }
        return result
    }

    /// Estimates the fundamental of a note from its upward zero crossings.
    static func frequency(_ r: RenderedLoop, noteIndex: Int) -> Double {
        let note = r.loop.notes[noteIndex]
        let start = r.timing.frame(atTick: note.startTick) + 2000
        let end = r.timing.frame(atTick: note.endTick) - 2000
        var crossings: [Int] = []
        for i in start..<end where r.melody[i - 1] < 0 && r.melody[i] >= 0 {
            crossings.append(i)
        }
        let periods = Double(crossings.last! - crossings.first!) / Double(crossings.count - 1)
        return Double(r.settings.sampleRate) / periods
    }
}
