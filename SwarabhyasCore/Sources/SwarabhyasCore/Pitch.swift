import Foundation

/// MIDI pitch helpers. Middle C (C4) is MIDI 60; A4 is MIDI 69.
public enum Pitch {
    public enum ParseError: Error, Equatable {
        case invalidNoteName(String)
    }

    /// Equal-tempered frequency in Hz: a4 * 2^((midi - 69) / 12).
    public static func frequency(midi: Int, a4: Double = 440) -> Double {
        a4 * pow(2, Double(midi - 69) / 12)
    }

    /// Parses scientific pitch notation such as "C4", "F#4", "Bb3" or "C5".
    public static func midi(_ name: String) throws -> Int {
        var chars = Substring(name)
        guard let letter = chars.popFirst(),
              let pitchClass = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11][letter.uppercased()]
        else { throw ParseError.invalidNoteName(name) }
        var accidental = 0
        while let c = chars.first, c == "#" || c == "b" {
            accidental += c == "#" ? 1 : -1
            chars.removeFirst()
        }
        guard let octave = Int(chars) else { throw ParseError.invalidNoteName(name) }
        return (octave + 1) * 12 + pitchClass + accidental
    }

    /// Western note name using sharps, e.g. 61 -> "C#4".
    public static func name(midi: Int) -> String {
        let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
        let octave = Int((Double(midi) / 12).rounded(.down)) - 1
        return names[mod(midi, 12)] + String(octave)
    }

    /// Sargam syllable relative to Sa (MIDI `sa`). Komal svaras are
    /// lowercase, tivra Ma is "M". Octaves are marked with a dot above (taar)
    /// or below (mandra), e.g. 72 with sa 60 -> "Ṡ".
    public static func sargam(midi: Int, sa: Int = 60) -> String {
        let svaras = ["S", "r", "R", "g", "G", "m", "M", "P", "d", "D", "n", "N"]
        let offset = midi - sa
        let octave = Int((Double(offset) / 12).rounded(.down))
        let mark = octave > 0 ? "\u{0307}" : octave < 0 ? "\u{0323}" : ""
        return svaras[mod(offset, 12)] + String(repeating: mark, count: abs(octave))
    }

    /// A svara written out for display in Bhatkhande style: the syllable,
    /// komal (line below) or tivra (line above), and octave dots.
    public struct Svara: Hashable, Sendable {
        public var syllable: String
        public var isKomal: Bool
        public var isTivra: Bool
        /// 0 = madhya, 1 = taar (dot above), -1 = mandra (dot below), ...
        public var octave: Int

        /// The syllable in Devanagari, without marks: सा रे ग म प ध नि.
        public var devanagari: String {
            ["Sa": "सा", "Re": "रे", "Ga": "ग", "Ma": "म", "Pa": "प", "Dha": "ध", "Ni": "नि"][syllable]!
        }
    }

    public static func svara(midi: Int, sa: Int = 60) -> Svara {
        let svaras: [(String, Bool, Bool)] = [
            ("Sa", false, false), ("Re", true, false), ("Re", false, false), ("Ga", true, false),
            ("Ga", false, false), ("Ma", false, false), ("Ma", false, true), ("Pa", false, false),
            ("Dha", true, false), ("Dha", false, false), ("Ni", true, false), ("Ni", false, false),
        ]
        let offset = midi - sa
        let (syllable, komal, tivra) = svaras[mod(offset, 12)]
        return Svara(syllable: syllable, isKomal: komal, isTivra: tivra,
                     octave: Int((Double(offset) / 12).rounded(.down)))
    }

    /// A svara in Devanagari: सा रे ग म प ध नि, with komal marked by a line
    /// below (रे॒), tivra by a line above (म॑), taar by a dot above (सां) and
    /// mandra by a dot below (प़).
    public static func devanagari(midi: Int, sa: Int = 60) -> String {
        let svara = svara(midi: midi, sa: sa)
        // Consonant and vowel sign, so a mandra dot can go between them.
        let (consonant, vowel) = [
            "Sa": ("स", "ा"), "Re": ("र", "े"), "Ga": ("ग", ""), "Ma": ("म", ""),
            "Pa": ("प", ""), "Dha": ("ध", ""), "Ni": ("न", "ि"),
        ][svara.syllable]!
        // Marks in the order Devanagari shaping expects: nukta, vowel sign,
        // anusvara, then the stress signs. A stress sign before the anusvara
        // shows as a dotted circle (taar komal Ga, ग॒ं).
        return consonant
            + String(repeating: "\u{093C}", count: max(-svara.octave, 0))
            + vowel
            + String(repeating: "\u{0902}", count: max(svara.octave, 0))
            + (svara.isKomal ? "\u{0952}" : svara.isTivra ? "\u{0951}" : "")
    }

    private static func mod(_ a: Int, _ n: Int) -> Int { ((a % n) + n) % n }
}
