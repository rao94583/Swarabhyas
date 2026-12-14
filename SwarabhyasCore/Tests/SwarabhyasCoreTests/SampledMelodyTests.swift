import Foundation
import Testing
@testable import SwarabhyasCore

struct SampledMelodyTests {
    /// The SoundFont bundled with the app.
    static let soundFont = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Swarabhyas/Sounds/Instruments.sf2")

    let scale = Exercise.builtIn[0]

    @Test(arguments: Instrument.allCases.filter { $0 != .synth })
    func rendersEveryInstrument(instrument: Instrument) throws {
        let r = Renderer.render(Loop(exercise: scale, mode: .playAlong), settings: RenderSettings(tempo: 90, sampleRate: 48000))
        let melody = try SampledMelody.render(r, soundFont: Self.soundFont, program: instrument.program!)
        #expect(melody.count == r.frameCount)
        #expect(abs(melody.map(abs).max()! - Renderer.melodyPeak) < 1e-5)
    }

    @Test func notesStartOnTheirFrames() throws {
        // In echo mode each phrase is followed by silence, so each call's
        // first note is a clear onset.
        let loop = Loop(exercise: scale, mode: .callAndResponse)
        let r = Renderer.render(loop, settings: RenderSettings(tempo: 60, sampleRate: 48000))
        let melody = try SampledMelody.render(r, soundFont: Self.soundFont, program: Instrument.clarinet.program!)
        let onsets = OnsetDetector.onsets(melody, sampleRate: 48000)
        let calls = loop.segments.filter { $0.kind == .call }.map { r.timing.frame(atTick: $0.startTick) }
        // Sampled instruments have natural attacks: the sound reaches the
        // detector's level 1-17 ms after the note starts, depending on the
        // instrument and pitch.
        for call in calls {
            #expect(onsets.contains { $0 >= call && $0 - call <= 48 * 25 }, "no onset within 25 ms of \(call); onsets \(onsets)")
        }
    }

    @Test func soundsAtTheRightPitch() throws {
        // A single long C5 on the flute: measure the fundamental from the
        // autocorrelation of the steady part.
        let e = try Exercise(id: "x", title: "", summary: "", notesPerBeat: 1, phrases: ["C5 C5 C5 C5"])
        let r = Renderer.render(Loop(exercise: e, mode: .playAlong),
                                settings: RenderSettings(tempo: 30, sampleRate: 48000, transpose: -3))  // A4
        let melody = try SampledMelody.render(r, soundFont: Self.soundFont, program: Instrument.flute.program!)
        let window = Array(melody[48000..<48000 + 4800])
        let lag = (60...400).max { a, b in
            zip(window, window.dropFirst(a)).reduce(0) { $0 + $1.0 * $1.1 }
                < zip(window, window.dropFirst(b)).reduce(0) { $0 + $1.0 * $1.1 }
        }!
        #expect(abs(48000 / Double(lag) - 440) < 6)
    }

    @Test func responseIntervalsFallSilent() throws {
        let loop = Loop(exercise: scale, mode: .callAndResponse)
        let r = Renderer.render(loop, settings: RenderSettings(tempo: 60, sampleRate: 48000))
        let melody = try SampledMelody.render(r, soundFont: Self.soundFont, program: Instrument.flute.program!)
        for segment in loop.segments where segment.kind == .response {
            // Allow half a second for the last note's release.
            let start = r.timing.frame(atTick: segment.startTick) + 24000
            let end = r.timing.frame(atTick: segment.endTick)
            #expect(melody[start..<end].map(abs).max()! < 0.01)
        }
    }
}
