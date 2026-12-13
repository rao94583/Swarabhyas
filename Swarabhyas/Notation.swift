import SwarabhyasCore

enum Notation {
    /// Western note names, spelled as the exercises write them.
    static let westernNames = ["C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "G♯", "A", "B♭", "B"]

    static func western(_ midi: Int) -> (name: String, octave: Int) {
        (westernNames[((midi % 12) + 12) % 12], Int((Double(midi) / 12).rounded(.down)) - 1)
    }
}

extension PracticeModel {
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
