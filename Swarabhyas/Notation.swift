import SwarabhyasCore

enum Notation {
    /// Western note names, spelled as the exercises write them.
    static let westernNames = ["C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "G♯", "A", "B♭", "B"]

    static func western(_ midi: Int) -> (name: String, octave: Int) {
        (westernNames[((midi % 12) + 12) % 12], Int((Double(midi) / 12).rounded(.down)) - 1)
    }
}

extension PracticeModel {
    /// A written pitch (Sa = C4) as a compact name for lists: Devanagari
    /// sargam (सा रे॒ म॑ सां…), or the Western name at sounding pitch,
    /// with the octave if asked.
    func compactName(_ written: Int, octave: Bool = false) -> String {
        switch notation {
        case .sargam:
            return Pitch.devanagari(midi: written)
        case .western:
            let (name, number) = Notation.western(written + transpose)
            return octave ? "\(name)\(number)" : name
        }
    }

    /// The svaras of a raga for the line beside the picker; the avroh is
    /// added when it differs.
    func svaraLine(_ raga: Raga) -> String {
        let names = { (svaras: [Int]) in svaras.map { self.compactName(60 + $0) }.joined(separator: " ") }
        return raga.avroh == raga.aaroh ? names(raga.aaroh)
            : names(raga.aaroh) + " / " + names(raga.avroh.reversed())
    }

    /// The description under an exercise in the list: for a palta, how it
    /// begins on this raga, in the chosen notation.
    func summary(of exercise: Exercise) -> String {
        guard let raga, exercise.id.hasPrefix(raga.id + "-"),
              let palta = Palta(rawValue: String(exercise.id.dropFirst(raga.id.count + 1)))
        else { return exercise.summary }
        let preview = Exercise.paltaPreview(palta, raga: raga, lowest: lowestNote - transpose)
        if palta == .plain {
            return "\(compactName(preview.low, octave: true)) to \(compactName(preview.high, octave: true)) and back"
        }
        let start = preview.groups.map { $0.map { compactName($0) }.joined() }.joined(separator: " ")
        return start + "…" + (palta == .threes ? " in triplets" : "")
    }

    /// A sounding pitch as inline text in the chosen notation, e.g.
    /// "komal Ni", "tivra Ma", "Ṡa" (taar Sa) or "B♭4".
    func noteText(_ soundingPitch: Int) -> String {
        switch notation {
        case .sargam:
            let svara = Pitch.svara(midi: soundingPitch, sa: saPitch)
            // A combining dot above (taar) or below (mandra) the first letter.
            let mark = svara.octave > 0 ? "\u{0307}" : svara.octave < 0 ? "\u{0323}" : ""
            let syllable = svara.syllable.prefix(1) + String(repeating: mark, count: abs(svara.octave))
                + svara.syllable.dropFirst()
            return (svara.isKomal ? "komal " : svara.isTivra ? "tivra " : "") + syllable
        case .western:
            let (name, octave) = Notation.western(soundingPitch)
            return "\(name)\(octave)"
        }
    }
}
