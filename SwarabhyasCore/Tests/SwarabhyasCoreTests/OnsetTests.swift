import Foundation
import Testing
@testable import SwarabhyasCore

struct OnsetTests {
    let sampleRate = 48000

    /// A recording of separated wind-like notes: a tone with a short attack,
    /// sustain and release, over low background noise.
    func recording(onsets: [Int], seconds: Double = 6, attack: Double = 0.015,
                   noise: Float = 0.002, frequency: Double = 440) -> [Float] {
        var rng = SystemRandomNumberGenerator()
        var samples = (0..<Int(seconds * Double(sampleRate))).map { _ in Float.random(in: -noise...noise, using: &rng) }
        let attackFrames = Int(attack * Double(sampleRate))
        let length = Int(0.3 * Double(sampleRate))
        for onset in onsets {
            for n in 0..<length where onset + n < samples.count {
                let env = n < attackFrames ? Double(n) / Double(attackFrames)
                    : n > length - 2400 ? Double(length - n) / 2400 : 1
                samples[onset + n] += Float(0.3 * env * sin(2 * Double.pi * frequency * Double(n) / Double(sampleRate)))
            }
        }
        return samples
    }

    @Test func findsSeparatedNotes() {
        let truth = [12_000, 48_000, 80_000, 120_000, 150_000, 200_000, 250_000]
        let found = OnsetDetector.onsets(recording(onsets: truth), sampleRate: sampleRate)
        #expect(found.count == truth.count)
        for (f, t) in zip(found, truth) {
            // The onset lands early in the attack: within 3 ms of the start.
            #expect(f >= t && f - t <= 3 * 48, "found \(f), true onset \(t)")
        }
    }

    @Test func ignoresBackgroundNoiseAndSilence() {
        #expect(OnsetDetector.onsets(recording(onsets: []), sampleRate: sampleRate).isEmpty)
        #expect(OnsetDetector.onsets([Float](repeating: 0, count: 48000), sampleRate: sampleRate).isEmpty)
        #expect(OnsetDetector.onsets([], sampleRate: sampleRate).isEmpty)
    }

    @Test func oneOnsetPerNoteEvenWithASlowAttack() {
        let truth = [24_000, 96_000, 168_000]
        let found = OnsetDetector.onsets(recording(onsets: truth, attack: 0.06), sampleRate: sampleRate)
        #expect(found.count == 3)
        for (f, t) in zip(found, truth) { #expect(abs(f - t) <= 8 * 48) }
    }

    @Test func measuresDelay() throws {
        let onsets = [10_000, 60_000, 110_000, 160_000, 210_000, 260_000]
        // MIDI arrives 18 ms after each sound, give or take 2 ms; one stray note-on.
        let noteOns = onsets.enumerated().map { i, o in o + 864 + (i % 2 == 0 ? 96 : -96) } + [400_000]
        let m = try #require(InputDelay.measure(noteOnFrames: noteOns, onsetFrames: onsets, sampleRate: sampleRate))
        #expect(m.notes == 6)
        #expect(abs(m.delayMs - 18) < 0.01)
        #expect(abs(m.spreadMs - 2) < 0.01)
    }

    @Test func needsEnoughNotes() {
        #expect(InputDelay.measure(noteOnFrames: [1000, 50_000], onsetFrames: [100, 49_000], sampleRate: sampleRate) == nil)
    }

    @Test func endToEndFromARecording() throws {
        let truth = (0..<8).map { 20_000 + $0 * 30_000 }
        let found = OnsetDetector.onsets(recording(onsets: truth), sampleRate: sampleRate)
        let noteOns = truth.map { $0 + 1200 }  // 25 ms later
        let m = try #require(InputDelay.measure(noteOnFrames: noteOns, onsetFrames: found, sampleRate: sampleRate))
        #expect(m.notes == 8)
        #expect(m.delayMs > 22 && m.delayMs <= 25)
    }
}
