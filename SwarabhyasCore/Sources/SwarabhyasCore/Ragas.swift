/// Ragas understood as scales to drill, not as full raga grammar: the svaras
/// used going up (aaroh) and coming down (avroh), as semitones above Sa,
/// plus the pakad, the raga's characteristic phrase.
public struct Raga: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var aaroh: [Int]
    public var avroh: [Int]
    /// In the notation `Sargam.phrases` reads. Pakads vary between
    /// traditions; these are common forms, simplified to even rhythms.
    public var pakad: String

    public init(id: String, name: String, aaroh: [Int], avroh: [Int]? = nil, pakad: String) {
        self.id = id
        self.name = name
        self.aaroh = aaroh
        self.avroh = avroh ?? aaroh
        self.pakad = pakad
    }

    // Semitones above Sa.
    private static let S = 0, r = 1, R = 2, g = 3, G = 4, m = 5, M = 6, P = 7, d = 8, D = 9, n = 10, N = 11

    public static let all: [Raga] = [
        Raga(id: "bilawal", name: "Bilawal", aaroh: [S, R, G, m, P, D, N],
             pakad: "G:2 R:2 G P D N S':4"),
        Raga(id: "yaman", name: "Yaman", aaroh: [S, R, G, M, P, D, N],
             pakad: "N. R G:2 R:2 S:2 | P:2 R:2 N. R S:4"),
        Raga(id: "kafi", name: "Kafi", aaroh: [S, R, g, m, P, D, n],
             pakad: "S S R R g g m m P:4 | m g R:2 S:4"),
        Raga(id: "bhairav", name: "Bhairav", aaroh: [S, r, G, m, P, d, N],
             pakad: "G m d:2 d P:3 | G m r:2 r S:3"),
        Raga(id: "bhairavi", name: "Bhairavi", aaroh: [S, r, g, m, P, d, n],
             pakad: "m:2 g:2 S r S:2 | d.:2 n.:2 S:4"),
        // Shuddha Ni going up, komal Ni coming down; Re is left out going up.
        Raga(id: "khamaj", name: "Khamaj", aaroh: [S, G, m, P, D, N], avroh: [S, R, G, m, P, D, n],
             pakad: "n D:2 m P D:2 m G:4"),
        Raga(id: "bhupali", name: "Bhupali", aaroh: [S, R, G, P, D],
             pakad: "G:2 R S D.:2 S R G:2 | P G D P G:2 R:2 S:4"),
        Raga(id: "shivranjani", name: "Shivranjani", aaroh: [S, R, g, P, D],
             pakad: "g:2 R S D.:2 S R g:2 | R g R:2 S:4"),
        Raga(id: "malkauns", name: "Malkauns", aaroh: [S, g, m, d, n],
             pakad: "m g m d n d m:2 | g m g:2 S:4"),
        Raga(id: "puriya-dhanashree", name: "Puriya Dhanashree", aaroh: [S, r, G, M, P, d, N],
             pakad: "N. r G M P:2 d:2 P:2 | M G M r G:2 r:2 S:4"),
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

/// Reads phrases written in sargam: S r R g G m M P d D n N (lowercase is
/// komal, M is tivra Ma), "." after a svara for mandra and "'" for taar,
/// ":n" to hold it for n half-beats (default 1), "-" for a rest, and "|"
/// between phrases. A phrase that ends partway through a beat has its last
/// note held to the end of the beat. Pitches are written with Sa = C4.
public enum Sargam {
    public enum ParseError: Error, Equatable {
        case invalidToken(String)
    }

    public static func phrases(_ text: String) throws -> [Phrase] {
        let unit = ticksPerBeat / 2
        let offsets: [Character: Int] = ["S": 0, "r": 1, "R": 2, "g": 3, "G": 4, "m": 5, "M": 6,
                                         "P": 7, "d": 8, "D": 9, "n": 10, "N": 11]
        return try text.split(separator: "|").map { phraseText in
            var events = try phraseText.split(separator: " ").map { token -> NoteEvent in
                var chars = Substring(token)
                let parts = chars.split(separator: ":", maxSplits: 1)
                let units = parts.count == 2 ? Int(parts[1]) : 1
                chars = parts.first ?? ""
                guard let first = chars.popFirst(), let units, units > 0 else {
                    throw ParseError.invalidToken(String(token))
                }
                if first == "-" && chars.isEmpty { return NoteEvent(pitch: nil, ticks: units * unit) }
                guard let offset = offsets[first], chars.allSatisfy({ $0 == "." || $0 == "'" }) else {
                    throw ParseError.invalidToken(String(token))
                }
                let octave = chars.filter { $0 == "'" }.count - chars.filter { $0 == "." }.count
                return NoteEvent(pitch: 60 + offset + 12 * octave, ticks: units * unit)
            }
            let remainder = events.reduce(0) { $0 + $1.ticks } % ticksPerBeat
            if remainder != 0, !events.isEmpty { events[events.count - 1].ticks += ticksPerBeat - remainder }
            return Phrase(events: events)
        }
    }
}

extension Exercise {
    /// A raga's pakad. If it would go below `lowest` (written pitch), it is
    /// played an octave higher.
    public static func pakad(_ raga: Raga, lowest: Int = 60) -> Exercise {
        do {
            var phrases = try Sargam.phrases(raga.pakad)
            let pitches = phrases.flatMap(\.events).compactMap(\.pitch)
            if let min = pitches.min(), min < lowest {
                phrases = phrases.map { Phrase(events: $0.events.map { NoteEvent(pitch: $0.pitch.map { $0 + 12 }, ticks: $0.ticks) }) }
            }
            return try Exercise(id: "\(raga.id)-pakad", title: "Pakad", summary: raga.pakad, phrases: phrases)
        } catch {
            fatalError("Invalid pakad for \(raga.id): \(error)")
        }
    }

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
