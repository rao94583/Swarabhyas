/// Musical time is measured in integer ticks so that note boundaries are
/// exact, whatever the subdivision.
public let ticksPerBeat = 480

/// A note (MIDI pitch) or a rest (`pitch == nil`) lasting `ticks`.
public struct NoteEvent: Hashable, Sendable, Codable {
    public var pitch: Int?
    public var ticks: Int

    public init(pitch: Int?, ticks: Int) {
        self.pitch = pitch
        self.ticks = ticks
    }
}

public struct Phrase: Hashable, Sendable, Codable {
    public var events: [NoteEvent]

    public init(events: [NoteEvent]) { self.events = events }

    public var ticks: Int { events.reduce(0) { $0 + $1.ticks } }
}

public struct Exercise: Identifiable, Hashable, Sendable, Codable {
    public enum DefinitionError: Error, Equatable {
        case emptyPhrase(exercise: String, phrase: Int)
        case partialBeat(exercise: String, phrase: Int)
    }

    /// Stable identifier, used to persist the selection. Never change it.
    public var id: String
    public var title: String
    public var summary: String
    public var phrases: [Phrase]
    public var defaultTempo: Int

    public init(id: String, title: String, summary: String, phrases: [Phrase], defaultTempo: Int = 60) throws {
        for (i, phrase) in phrases.enumerated() {
            guard phrase.ticks > 0 else { throw DefinitionError.emptyPhrase(exercise: id, phrase: i) }
            guard phrase.ticks % ticksPerBeat == 0 else { throw DefinitionError.partialBeat(exercise: id, phrase: i) }
        }
        self.id = id
        self.title = title
        self.summary = summary
        self.phrases = phrases
        self.defaultTempo = defaultTempo
    }

    /// Builds an exercise from note names, one string per phrase, with every
    /// note lasting 1/notesPerBeat of a beat. "-" is a rest.
    /// Example: `["C4 D4 E4 F4", "G4 - G4 -"]`.
    public init(id: String, title: String, summary: String, notesPerBeat: Int = 2,
                defaultTempo: Int = 60, phrases: [String]) throws {
        let ticks = ticksPerBeat / notesPerBeat
        let parsed = try phrases.map { text in
            Phrase(events: try text.split(separator: " ").map { token in
                NoteEvent(pitch: token == "-" ? nil : try Pitch.midi(String(token)), ticks: ticks)
            })
        }
        try self.init(id: id, title: title, summary: summary, phrases: parsed, defaultTempo: defaultTempo)
    }

    public var ticks: Int { phrases.reduce(0) { $0 + $1.ticks } }

    /// How many equal parts the beat divides into so that every note starts
    /// on one: 2 for two notes per beat, 3 for triplets.
    public var subdivision: Int {
        func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : gcd(b, a % b) }
        let unit = phrases.flatMap(\.events).reduce(ticksPerBeat) { gcd($0, $1.ticks) }
        return ticksPerBeat / unit
    }
}

public enum PracticeMode: String, CaseIterable, Sendable, Codable {
    /// The whole exercise repeats continuously.
    case playAlong
    /// Each phrase is followed by silence of equal length for the player to echo it.
    case callAndResponse
}
