import Testing
@testable import SwarabhyasCore

struct RagaTests {
    func raga(_ id: String) -> Raga { Raga.all.first { $0.id == id }! }

    /// Sargam of every note, phrase by phrase, e.g. "S R G m".
    func sargam(_ e: Exercise) -> [String] {
        e.phrases.map { $0.events.compactMap(\.pitch).map { Pitch.sargam(midi: $0) }.joined(separator: " ") }
    }

    @Test func bilawalPlainMatchesTheOriginalScale() {
        let e = Exercise.palta(.plain, raga: raga("bilawal"))
        #expect(e.phrases == Exercise.builtIn[0].phrases)
        #expect(e.id == "bilawal-plain")
    }

    @Test func bilawalThreesMatchTheOriginalTriplets() {
        let e = Exercise.palta(.threes, raga: raga("bilawal"))
        #expect(e.phrases.flatMap(\.events) == Exercise.builtIn[1].phrases.flatMap(\.events))
        #expect(e.phrases.allSatisfy { $0.ticks <= 4 * ticksPerBeat })
    }

    @Test func turnBackMatchesChangingDirection() {
        let e = Exercise.palta(.turn, raga: raga("bilawal"))
        #expect(sargam(e)[0] == "S R G R R G m G")
        #expect(sargam(e).last == "m G R G G R S R")
    }

    @Test func pentatonicRagasUseTheirOwnNotes() {
        #expect(sargam(Exercise.palta(.threes, raga: raga("bhupali")))[0]
                == "S R G R G P G P D P D S\u{0307}")
        #expect(sargam(Exercise.palta(.pairs, raga: raga("malkauns")))[0] == "S g g m m d d n")
    }

    @Test func khamajGoesUpWithShuddhaNiAndComesDownWithKomalNi() {
        let notes = sargam(Exercise.palta(.plain, raga: raga("khamaj")))
        #expect(notes == ["S G m P D N S\u{0307}", "S\u{0307} n D P m G R S"])
        // Seven notes up: the top Sa is held to finish the fourth beat.
        let up = Exercise.palta(.plain, raga: raga("khamaj")).phrases[0]
        #expect(up.ticks == 4 * ticksPerBeat)
        #expect(up.events.last?.ticks == ticksPerBeat)
    }

    @Test func summariesUseTheRagasNotes() {
        #expect(Exercise.palta(.threes, raga: raga("yaman")).summary == "SRG RGM GMP… in triplets")
        #expect(Exercise.palta(.pairs, raga: raga("bhairavi"), lowest: 55).summary == "P\u{0323}d\u{0323} d\u{0323}n\u{0323} n\u{0323}S…")
        #expect(Exercise.palta(.plain, raga: raga("bhupali")).summary == "S to S\u{0307} and back")
    }

    @Test func mandraNotesDownToTheLowestAllowed() {
        // With the lowest note at mandra Pa, Yaman starts there.
        let low = Exercise.palta(.plain, raga: raga("yaman"), lowest: 55)
        #expect(sargam(low).first?.hasPrefix("P\u{0323} D\u{0323} N\u{0323} S R") == true)
        // Never below mandra Pa, even if the instrument goes lower.
        #expect(Exercise.palta(.plain, raga: raga("yaman"), lowest: 40).phrases.flatMap(\.events).compactMap(\.pitch).min() == 55)
        // Malkauns has no Pa: it starts on mandra komal Dha.
        #expect(Exercise.palta(.plain, raga: raga("malkauns"), lowest: 50).phrases[0].events[0].pitch == 56)
        // A lowest note of mandra Ni allows only that.
        #expect(Exercise.palta(.plain, raga: raga("bilawal"), lowest: 59).phrases[0].events[0].pitch == 59)
    }

    @Test func readsSargam() throws {
        let phrases = try Sargam.phrases("S r:2 G. M' -:2 n | P:3")
        #expect(phrases.count == 2)
        #expect(phrases[0].events.map(\.pitch) == [60, 61, 52, 78, nil, 70])
        #expect(phrases[0].events.map(\.ticks) == [240, 480, 240, 240, 480, 240])
        // A phrase ending partway through a beat is filled out.
        #expect(phrases[1].events == [NoteEvent(pitch: 67, ticks: 960)])
        #expect(throws: Sargam.ParseError.invalidToken("X")) { try Sargam.phrases("S X") }
        #expect(throws: Sargam.ParseError.invalidToken("S:0")) { try Sargam.phrases("S:0") }
    }

    @Test func everyRagaHasAValidPakad() {
        for raga in Raga.all {
            for lowest in [55, 60] {
                let e = Exercise.pakad(raga, lowest: lowest)
                let pitches = e.phrases.flatMap(\.events).compactMap(\.pitch)
                #expect(e.phrases.allSatisfy { $0.ticks % ticksPerBeat == 0 })
                #expect(pitches.allSatisfy { $0 >= lowest }, "\(raga.id)")
                let svaras = Set(raga.aaroh + raga.avroh)
                #expect(pitches.allSatisfy { svaras.contains(($0 % 12 + 12) % 12) }, "\(raga.id) uses a note outside the raga")
            }
        }
    }

    @Test func pakadMovesUpAnOctaveIfTooLow() {
        let yaman = raga("yaman")
        #expect(Exercise.pakad(yaman, lowest: 55).phrases[0].events[0].pitch == 59)  // mandra Ni
        #expect(Exercise.pakad(yaman, lowest: 60).phrases[0].events[0].pitch == 71)  // Ni, an octave up
    }

    @Test func everyPaltaOnEveryRagaIsValid() {
        for raga in Raga.all {
            for palta in Palta.allCases {
                for lowest in [55, 58, 60] {
                    let e = Exercise.palta(palta, raga: raga, lowest: lowest)
                    let pitches = e.phrases.flatMap(\.events).compactMap(\.pitch)
                    #expect(!e.phrases.isEmpty)
                    #expect(e.phrases.allSatisfy { $0.ticks % ticksPerBeat == 0 && $0.ticks <= 4 * ticksPerBeat },
                            "\(raga.id) \(palta)")
                    #expect(pitches.allSatisfy { $0 >= max(55, lowest) && $0 <= 72 })
                    #expect(pitches.allSatisfy { raga.aaroh.contains(($0 % 12 + 12) % 12) || raga.avroh.contains(($0 % 12 + 12) % 12) })
                    // Ends at the bottom (turning back ends G R S R), so the loop joins up.
                    #expect(pitches.suffix(2).contains(pitches.min()!), "\(raga.id) \(palta)")
                    #expect(e.subdivision == (palta == .threes ? 3 : 2))
                }
            }
        }
    }
}
