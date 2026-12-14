/// Ragas understood as scales to drill, not as full raga grammar: the svaras
/// used going up (aaroh) and coming down (avroh), as semitones above Sa.
public struct Raga: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var aaroh: [Int]
    public var avroh: [Int]

    public init(id: String, name: String, aaroh: [Int], avroh: [Int]? = nil) {
        self.id = id
        self.name = name
        self.aaroh = aaroh
        self.avroh = avroh ?? aaroh
    }

    // Semitones above Sa.
    private static let S = 0, r = 1, R = 2, g = 3, G = 4, m = 5, M = 6, P = 7, d = 8, D = 9, n = 10, N = 11

    public static let all: [Raga] = [
        Raga(id: "bilawal", name: "Bilawal", aaroh: [S, R, G, m, P, D, N]),
        Raga(id: "yaman", name: "Yaman", aaroh: [S, R, G, M, P, D, N]),
        Raga(id: "kafi", name: "Kafi", aaroh: [S, R, g, m, P, D, n]),
        Raga(id: "bhairav", name: "Bhairav", aaroh: [S, r, G, m, P, d, N]),
        Raga(id: "bhairavi", name: "Bhairavi", aaroh: [S, r, g, m, P, d, n]),
        // Shuddha Ni going up, komal Ni coming down; Re is left out going up.
        Raga(id: "khamaj", name: "Khamaj", aaroh: [S, G, m, P, D, N], avroh: [S, R, G, m, P, D, n]),
        Raga(id: "bhupali", name: "Bhupali", aaroh: [S, R, G, P, D]),
        Raga(id: "shivranjani", name: "Shivranjani", aaroh: [S, R, g, P, D]),
        Raga(id: "malkauns", name: "Malkauns", aaroh: [S, g, m, d, n]),
    ]
}

/// A practice pattern applied to a raga's svaras, from as low as allowed
/// (down to mandra Pa) up to taar Sa and back.
public enum Palta: String, CaseIterable, Identifiable, Sendable {
    case plain, pairs, threes, fours, skip, turn, doubled

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .plain: "Aaroh and avroh"
        case .pairs: "Pairs"
        case .threes: "Groups of three"
        case .fours: "Groups of four"
        case .skip: "Skipping notes"
        case .turn: "Turning back"
        case .doubled: "Repeated notes"
        }
    }

    /// Triplets for groups of three; otherwise two notes per beat.
    var notesPerBeat: Int { self == .threes ? 3 : 2 }

    /// The groups of a pattern over an ascending list of pitches; coming down
    /// is the same applied to the descending list.
    func groups(_ line: [Int]) -> [[Int]] {
        let n = line.count
        switch self {
        case .plain: return [line]
        case .pairs: return n < 2 ? [] : (0..<n - 1).map { [line[$0], line[$0 + 1]] }
        case .threes: return n < 3 ? [] : (0..<n - 2).map { Array(line[$0...$0 + 2]) }
        case .fours: return n < 4 ? [] : (0..<n - 3).map { Array(line[$0...$0 + 3]) }
        case .skip: return n < 3 ? [] : (0..<n - 2).map { [line[$0], line[$0 + 2]] }
        case .turn: return n < 3 ? [] : (0..<n - 2).map { [line[$0], line[$0 + 1], line[$0 + 2], line[$0 + 1]] }
        case .doubled: return line.map { [$0, $0] }
        }
    }
}

extension Exercise {
    /// Longest phrase, so that each can be echoed in call-and-response mode.
    static let maximumPhraseBeats = 4

    /// A palta on a raga, written with Sa = C4 (MIDI 60), using svaras from
    /// mandra Pa up to taar Sa but none below `lowest` (written pitch).
    public static func palta(_ palta: Palta, raga: Raga, lowest: Int = 60) -> Exercise {
        let sa = 60
        let up = line(raga.aaroh, from: max(sa - 5, lowest), to: sa + 12)
        let down = Array(line(raga.avroh, from: max(sa - 5, lowest), to: sa + 12).reversed())
        let unit = ticksPerBeat / palta.notesPerBeat
        let phrases = phrases(palta.groups(up), unit: unit, palta: palta)
            + phrases(palta.groups(down), unit: unit, palta: palta)
        do {
            return try Exercise(id: "\(raga.id)-\(palta.rawValue)", title: palta.title,
                                summary: summary(palta, up: up), phrases: phrases)
        } catch {
            fatalError("Invalid palta \(palta) on \(raga.id): \(error)")
        }
    }

    /// What a palta's list entry shows: its first few groups, and the range
    /// of the aaroh (written pitches).
    public static func paltaPreview(_ palta: Palta, raga: Raga, lowest: Int = 60)
        -> (groups: [[Int]], low: Int, high: Int) {
        let up = line(raga.aaroh, from: max(55, lowest), to: 72)
        return (Array(palta.groups(up).prefix(3)), up.first ?? 60, up.last ?? 72)
    }

    /// How the palta begins, in sargam, e.g. "SRG RGM GMP… in triplets".
    static func summary(_ palta: Palta, up: [Int]) -> String {
        let name = { (pitch: Int) in Pitch.sargam(midi: pitch) }
        guard palta != .plain else {
            return "\(up.first.map(name) ?? "") to \(up.last.map(name) ?? "") and back"
        }
        let start = palta.groups(up).prefix(3).map { $0.map(name).joined() }.joined(separator: " ")
        return start + "…" + (palta == .threes ? " in triplets" : "")
    }

    /// The raga's pitches between two written pitches, ascending.
    static func line(_ svaras: [Int], from low: Int, to high: Int) -> [Int] {
        (-1...1).flatMap { octave in svaras.map { 60 + 12 * octave + $0 } }
            .filter { $0 >= low && $0 <= high }
            .sorted()
    }

    /// Packs groups into phrases of at most `maximumPhraseBeats`, each a
    /// whole number of beats. A plain scale is split into phrases of
    /// `maximumPhraseBeats` and, if needed, its last note held to complete
    /// the beat.
    static func phrases(_ groups: [[Int]], unit: Int, palta: Palta) -> [Phrase] {
        let notes = palta == .plain
            ? stride(from: 0, to: groups.first?.count ?? 0, by: maximumPhraseBeats * ticksPerBeat / unit)
                .map { Array(groups[0][$0..<min($0 + maximumPhraseBeats * ticksPerBeat / unit, groups[0].count)]) }
            : pack(groups, unit: unit)
        return notes.map { pitches in
            var events = pitches.map { NoteEvent(pitch: $0, ticks: unit) }
            let remainder = (pitches.count * unit) % ticksPerBeat
            if remainder != 0 { events[events.count - 1].ticks += ticksPerBeat - remainder }
            return Phrase(events: events)
        }
    }

    /// Whole groups per phrase, as many as fit in the maximum.
    private static func pack(_ groups: [[Int]], unit: Int) -> [[Int]] {
        var result: [[Int]] = []
        var current: [Int] = []
        for group in groups {
            if !current.isEmpty && (current.count + group.count) * unit > maximumPhraseBeats * ticksPerBeat {
                result.append(current)
                current = []
            }
            current += group
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}
