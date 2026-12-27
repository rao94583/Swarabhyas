import Foundation

/// A tracked practice session, from Play to Stop, as kept in the history.
public struct PracticeRecord: Codable, Hashable, Sendable, Identifiable {
    /// Practice of one exercise at one tempo and mode. Changing any of them
    /// while playing starts a new part of the same session.
    public struct Part: Codable, Hashable, Sendable {
        public var exerciseID: String
        /// E.g. "Yaman · Groups of three".
        public var title: String
        public var tempo: Int
        public var mode: PracticeMode
        public var relativeTiming: Bool
        public var seconds: Double
        /// Nil when no notes were scored, e.g. with no instrument connected.
        public var score: Score?

        public init(exerciseID: String, title: String, tempo: Int, mode: PracticeMode,
                    relativeTiming: Bool = false, seconds: Double, score: Score? = nil) {
            self.exerciseID = exerciseID
            self.title = title
            self.tempo = tempo
            self.mode = mode
            self.relativeTiming = relativeTiming
            self.seconds = seconds
            self.score = score
        }
    }

    /// The scoring totals of a part, enough to chart progress.
    public struct Score: Codable, Hashable, Sendable {
        public var notes: Int
        public var correctPitch: Int
        public var onTime: Int
        public var extraNotes: Int
        public var meanTimingMs: Double?
        public var timingSpreadMs: Double?
        /// At written pitch (Sa = 60), so that they add up across transpositions.
        public var transitions: [TransitionCount]

        public init(notes: Int, correctPitch: Int, onTime: Int, extraNotes: Int = 0,
                    meanTimingMs: Double? = nil, timingSpreadMs: Double? = nil,
                    transitions: [TransitionCount] = []) {
            self.notes = notes
            self.correctPitch = correctPitch
            self.onTime = onTime
            self.extraNotes = extraNotes
            self.meanTimingMs = meanTimingMs
            self.timingSpreadMs = timingSpreadMs
            self.transitions = transitions
        }

        /// The totals of a session in which expected pitches sounded
        /// `transpose` semitones above written pitch; nil if nothing was scored.
        public init?(_ stats: SessionStats, transpose: Int) {
            guard stats.notes > 0 else { return nil }
            self.init(notes: stats.notes, correctPitch: stats.correctPitch, onTime: stats.onTime,
                      extraNotes: stats.extraNotes,
                      meanTimingMs: stats.meanEntryMs == nil ? stats.meanTimingMs : nil,
                      timingSpreadMs: stats.timingSpreadMs,
                      transitions: stats.transitions
                          .map { TransitionCount(from: $0.key.from - transpose, to: $0.key.to - transpose,
                                                 attempts: $0.value.attempts, problems: $0.value.problems) }
                          .sorted { ($0.from, $0.to) < ($1.from, $1.to) })
        }

        /// Clean enough to suggest a faster tempo: see SessionStats.readyForFasterTempo.
        public var isClean: Bool {
            SessionStats.isClean(notes: notes, correctPitch: correctPitch, onTime: onTime)
        }
    }

    /// Moving from one expected note to the next, and how often it went wrong.
    public struct TransitionCount: Codable, Hashable, Sendable {
        public var from: Int
        public var to: Int
        public var attempts: Int
        public var problems: Int

        public init(from: Int, to: Int, attempts: Int, problems: Int) {
            self.from = from
            self.to = to
            self.attempts = attempts
            self.problems = problems
        }
    }

    public var id: UUID
    public var start: Date
    public var parts: [Part]

    public init(id: UUID = UUID(), start: Date, parts: [Part] = []) {
        self.id = id
        self.start = start
        self.parts = parts
    }

    public var seconds: Double { parts.reduce(0) { $0 + $1.seconds } }

    /// Notes scored, right, and on time, over all parts.
    public var totals: Totals { parts.reduce(Totals()) { $0 + $1.score } }

    public struct Totals: Hashable, Sendable {
        public var notes = 0
        public var correctPitch = 0
        public var onTime = 0

        public init(notes: Int = 0, correctPitch: Int = 0, onTime: Int = 0) {
            self.notes = notes
            self.correctPitch = correctPitch
            self.onTime = onTime
        }

        /// Fractions 0...1, nil with nothing scored.
        public var correctFraction: Double? { notes > 0 ? Double(correctPitch) / Double(notes) : nil }
        public var onTimeFraction: Double? { notes > 0 ? Double(onTime) / Double(notes) : nil }

        static func + (a: Totals, b: Score?) -> Totals {
            guard let b else { return a }
            return Totals(notes: a.notes + b.notes, correctPitch: a.correctPitch + b.correctPitch,
                          onTime: a.onTime + b.onTime)
        }

        static func + (a: Totals, b: Totals) -> Totals {
            Totals(notes: a.notes + b.notes, correctPitch: a.correctPitch + b.correctPitch,
                   onTime: a.onTime + b.onTime)
        }
    }
}

/// Every tracked session, oldest first, and the progress figures drawn from them.
public struct PracticeLog: Codable, Hashable, Sendable {
    public private(set) var records: [PracticeRecord]

    public init(records: [PracticeRecord] = []) {
        self.records = records.sorted { $0.start < $1.start }
    }

    public mutating func add(_ record: PracticeRecord) {
        let i = records.firstIndex { $0.start > record.start } ?? records.endIndex
        records.insert(record, at: i)
    }

    public mutating func remove(id: UUID) {
        records.removeAll { $0.id == id }
    }

    // MARK: - Progress

    /// One calendar day's practice.
    public struct Day: Hashable, Sendable {
        /// Start of the day.
        public var date: Date
        public var seconds: Double
        public var totals: PracticeRecord.Totals
    }

    /// Each of the `count` days up to and including `now`'s, oldest first,
    /// with or without practice.
    public func days(_ count: Int, endingAt now: Date, calendar: Calendar = .current) -> [Day] {
        let today = calendar.startOfDay(for: now)
        var days = (0..<count).reversed().map { back in
            Day(date: calendar.date(byAdding: .day, value: -back, to: today)!, seconds: 0, totals: .init())
        }
        guard let first = days.first?.date else { return [] }
        for record in records where record.start >= first {
            let day = calendar.startOfDay(for: record.start)
            guard let i = days.firstIndex(where: { $0.date == day }) else { continue }
            days[i].seconds += record.seconds
            days[i].totals = days[i].totals + record.totals
        }
        return days
    }

    /// Consecutive days with practice, ending today, or yesterday if there
    /// has been none yet today.
    public func streak(at now: Date, calendar: Calendar = .current) -> Int {
        let practised = Set(records.map { calendar.startOfDay(for: $0.start) })
        var day = calendar.startOfDay(for: now)
        if !practised.contains(day) { day = calendar.date(byAdding: .day, value: -1, to: day)! }
        var count = 0
        while practised.contains(day) {
            count += 1
            day = calendar.date(byAdding: .day, value: -1, to: day)!
        }
        return count
    }

    /// Total practice time since a moment.
    public func seconds(since date: Date) -> Double {
        records.filter { $0.start >= date }.reduce(0) { $0 + $1.seconds }
    }

    /// How an exercise has been going, over all tracked sessions.
    public struct ExerciseProgress: Hashable, Sendable, Identifiable {
        public var exerciseID: String
        public var title: String
        public var lastPractised: Date
        public var seconds: Double
        /// Sessions in which it was practised.
        public var sessions: Int
        /// The fastest tempo at which a part was clean (see Score.isClean).
        public var bestCleanTempo: Int?
        /// The most recent scored session's totals for this exercise.
        public var latest: PracticeRecord.Totals?
        public var latestTempo: Int?

        public var id: String { exerciseID }
    }

    /// Every exercise practised, most recently practised first.
    public func exercises() -> [ExerciseProgress] {
        var byID: [String: ExerciseProgress] = [:]
        for record in records {
            var seen = Set<String>()
            for part in record.parts {
                var p = byID[part.exerciseID] ?? ExerciseProgress(
                    exerciseID: part.exerciseID, title: part.title, lastPractised: record.start,
                    seconds: 0, sessions: 0)
                p.title = part.title
                p.lastPractised = record.start
                p.seconds += part.seconds
                if seen.insert(part.exerciseID).inserted { p.sessions += 1 }
                if let score = part.score {
                    if score.isClean { p.bestCleanTempo = max(p.bestCleanTempo ?? 0, part.tempo) }
                    p.latest = PracticeRecord.Totals() + score
                    p.latestTempo = part.tempo
                }
                byID[part.exerciseID] = p
            }
        }
        return byID.values.sorted { $0.lastPractised > $1.lastPractised }
    }

    /// The transitions that most often went wrong since a moment, worst
    /// first, at written pitch.
    public func troubleSpots(since date: Date, minAttempts: Int = 5, limit: Int = 5)
        -> [PracticeRecord.TransitionCount] {
        var sums: [[Int]: PracticeRecord.TransitionCount] = [:]
        for record in records where record.start >= date {
            for t in record.parts.compactMap(\.score).flatMap(\.transitions) {
                var sum = sums[[t.from, t.to]] ?? .init(from: t.from, to: t.to, attempts: 0, problems: 0)
                sum.attempts += t.attempts
                sum.problems += t.problems
                sums[[t.from, t.to]] = sum
            }
        }
        return sums.values
            .filter { $0.attempts >= minAttempts && $0.problems > 0 }
            .sorted {
                let a = Double($0.problems) / Double($0.attempts)
                let b = Double($1.problems) / Double($1.attempts)
                return a != b ? a > b : ($0.problems, $1.from, $1.to) > ($1.problems, $0.from, $0.to)
            }
            .prefix(limit)
            .map { $0 }
    }
}
