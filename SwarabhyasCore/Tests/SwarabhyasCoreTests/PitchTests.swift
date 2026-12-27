import Testing
@testable import SwarabhyasCore

struct PitchTests {
    @Test func frequencies() {
        #expect(Pitch.frequency(midi: 69) == 440)
        #expect(Pitch.frequency(midi: 81) == 880)
        #expect(abs(Pitch.frequency(midi: 60) - 261.6256) < 0.0001)
        #expect(abs(Pitch.frequency(midi: 60, a4: 432) - 256.8687) < 0.0001)
    }

    @Test func parsesNoteNames() throws {
        #expect(try Pitch.midi("C4") == 60)
        #expect(try Pitch.midi("C5") == 72)
        #expect(try Pitch.midi("A4") == 69)
        #expect(try Pitch.midi("F#4") == 66)
        #expect(try Pitch.midi("Bb4") == 70)
        #expect(try Pitch.midi("Eb4") == 63)
        #expect(try Pitch.midi("B3") == 59)
        #expect(try Pitch.midi("C-1") == 0)
    }

    @Test(arguments: ["", "H4", "C", "C#", "4C", "Cx4"])
    func rejectsBadNoteNames(name: String) {
        #expect(throws: Pitch.ParseError.invalidNoteName(name)) { try Pitch.midi(name) }
    }

    @Test func namesNotes() {
        #expect(Pitch.name(midi: 60) == "C4")
        #expect(Pitch.name(midi: 61) == "C#4")
        #expect(Pitch.name(midi: 59) == "B3")
        #expect(Pitch.name(midi: 0) == "C-1")
    }

    @Test func sargam() {
        #expect(Pitch.sargam(midi: 60) == "S")
        #expect(Pitch.sargam(midi: 63) == "g")
        #expect(Pitch.sargam(midi: 66) == "M")
        #expect(Pitch.sargam(midi: 67) == "P")
        #expect(Pitch.sargam(midi: 72) == "S\u{0307}")
        #expect(Pitch.sargam(midi: 59) == "N\u{0323}")
        #expect(Pitch.sargam(midi: 62, sa: 62) == "S")
    }

    @Test func devanagari() {
        #expect(Pitch.devanagari(midi: 60) == "सा")
        #expect(Pitch.devanagari(midi: 61) == "रे\u{0952}")
        #expect(Pitch.devanagari(midi: 63) == "ग\u{0952}")
        #expect(Pitch.devanagari(midi: 66) == "म\u{0951}")
        #expect(Pitch.devanagari(midi: 70) == "नि\u{0952}")
        #expect(Pitch.devanagari(midi: 72) == "सा\u{0902}")
        #expect(Pitch.devanagari(midi: 55) == "प\u{093C}")
        #expect(Pitch.devanagari(midi: 59) == "न\u{093C}ि")
        #expect(Pitch.svara(midi: 70).devanagari == "नि")
        // Taar komal and tivra: the dot comes before the line.
        #expect(Pitch.devanagari(midi: 75) == "ग\u{0902}\u{0952}")
        #expect(Pitch.devanagari(midi: 78) == "म\u{0902}\u{0951}")
        #expect(Pitch.devanagari(midi: 82) == "नि\u{0902}\u{0952}")
        #expect(Pitch.devanagari(midi: 56) == "ध\u{093C}\u{0952}")
    }

    /// Pakads moved up an octave for the instrument's range still fit
    /// within one dot either way, which is all the inline names can show.
    @Test func pakadsStayWithinOneOctaveMark() {
        for raga in Raga.all {
            let pitches = Exercise.pakad(raga).phrases.flatMap(\.events).compactMap(\.pitch)
            #expect(pitches.allSatisfy { (48..<84).contains($0) }, "\(raga.id)")
        }
    }

    @Test func svaras() {
        let s = { (midi: Int) in Pitch.svara(midi: midi) }
        #expect(s(60) == .init(syllable: "Sa", isKomal: false, isTivra: false, octave: 0))
        #expect(s(63) == .init(syllable: "Ga", isKomal: true, isTivra: false, octave: 0))
        #expect(s(66) == .init(syllable: "Ma", isKomal: false, isTivra: true, octave: 0))
        #expect(s(68) == .init(syllable: "Dha", isKomal: true, isTivra: false, octave: 0))
        #expect(s(70) == .init(syllable: "Ni", isKomal: true, isTivra: false, octave: 0))
        #expect(s(72) == .init(syllable: "Sa", isKomal: false, isTivra: false, octave: 1))
        #expect(s(59) == .init(syllable: "Ni", isKomal: false, isTivra: false, octave: -1))
    }
}
