import Foundation
import Testing
@testable import SwarabhyasCore

struct PracticeLogTests {
    var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    /// Noon UTC on a day of December 2026.
    func day(_ d: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: d, hour: hour))!
    }

    func part(_ id: String = "scale", tempo: Int = 60, minutes: Double = 5,
              notes: Int = 0, right: Int = 0, onTime: Int = 0,
              transitions: [PracticeRecord.TransitionCount] = []) -> PracticeRecord.Part {
        PracticeRecord.Part(exerciseID: id, title: id, tempo: tempo, mode: .playAlong, seconds: minutes * 60,
                            score: notes == 0 ? nil : .init(notes: notes, correctPitch: right, onTime: onTime,
                                                            transitions: transitions))
    }

    @Test func addKeepsOrderAndRemoveDiscards() {
        var log = PracticeLog()
        let late = PracticeRecord(start: day(20), parts: [part()])
        let early = PracticeRecord(start: day(10), parts: [part()])
        log.add(late)
        log.add(early)
        #expect(log.records.map(\.id) == [early.id, late.id])
        log.remove(id: early.id)
        #expect(log.records.map(\.id) == [late.id])
    }

    @Test func codableRoundTrip() throws {
        let log = PracticeLog(records: [PracticeRecord(start: day(3), parts: [
            part(notes: 40, right: 38, onTime: 30, transitions: [.init(from: 60, to: 62, attempts: 4, problems: 1)]),
            part("chromatic", tempo: 90),
        ])])
        let data = try JSONEncoder().encode(log)
        #expect(try JSONDecoder().decode(PracticeLog.self, from: data) == log)
    }

    @Test func daysAddUpTimeAndScores() {
        let log = PracticeLog(records: [
            PracticeRecord(start: day(24), parts: [part(minutes: 10, notes: 10, right: 9, onTime: 5)]),
            PracticeRecord(start: day(26, hour: 8), parts: [part(minutes: 3, notes: 10, right: 10, onTime: 10),
                                                             part(minutes: 2)]),
            PracticeRecord(start: day(26, hour: 20), parts: [part(minutes: 5, notes: 20, right: 10, onTime: 10)]),
            PracticeRecord(start: day(1), parts: [part(minutes: 60)]),  // too old
        ])
        let days = log.days(3, endingAt: day(26, hour: 23), calendar: calendar)
        #expect(days.map(\.date) == [day(24, hour: 0), day(25, hour: 0), day(26, hour: 0)])
        #expect(days.map { $0.seconds / 60 } == [10, 0, 10])
        #expect(days[2].totals == .init(notes: 30, correctPitch: 20, onTime: 20))
        #expect(days[1].totals.correctFraction == nil)
        #expect(log.seconds(since: day(25)) == 600)
    }

    @Test func streakCountsBackFromTodayOrYesterday() {
        let log = PracticeLog(records: [day(20), day(22), day(23), day(24)].map {
            PracticeRecord(start: $0, parts: [part()])
        })
        #expect(log.streak(at: day(24, hour: 23), calendar: calendar) == 3)
        #expect(log.streak(at: day(25), calendar: calendar) == 3)  // not yet today
        #expect(log.streak(at: day(26), calendar: calendar) == 0)
    }

    @Test func exerciseProgress() {
        let log = PracticeLog(records: [
            PracticeRecord(start: day(1), parts: [part(tempo: 80, notes: 40, right: 40, onTime: 40),
                                                  part(tempo: 85, notes: 40, right: 40, onTime: 40)]),
            PracticeRecord(start: day(2), parts: [part(tempo: 100, notes: 40, right: 30, onTime: 20),
                                                  part("chromatic", minutes: 1)]),
            PracticeRecord(start: day(3), parts: [part(tempo: 90, minutes: 2)]),
        ])
        let progress = log.exercises()
        #expect(progress.map(\.exerciseID) == ["scale", "chromatic"])
        let scale = progress[0]
        #expect(scale.sessions == 3)
        #expect(scale.seconds == 17 * 60)
        #expect(scale.bestCleanTempo == 85)  // 100 BPM wasn't clean
        #expect(scale.latestTempo == 100)    // the last scored part
        #expect(scale.latest == .init(notes: 40, correctPitch: 30, onTime: 20))
        #expect(scale.lastPractised == day(3))
        #expect(progress[1].latest == nil && progress[1].bestCleanTempo == nil)
    }

    @Test func troubleSpotsAddUpAcrossSessions() {
        let t = { (from: Int, to: Int, attempts: Int, problems: Int) in
            PracticeRecord.TransitionCount(from: from, to: to, attempts: attempts, problems: problems)
        }
        let log = PracticeLog(records: [
            PracticeRecord(start: day(1), parts: [part(notes: 1, transitions: [t(60, 62, 50, 50)])]),  // too old
            PracticeRecord(start: day(10), parts: [part(notes: 1, transitions: [t(60, 62, 3, 1), t(64, 65, 4, 0)])]),
            PracticeRecord(start: day(11), parts: [part(notes: 1, transitions: [t(60, 62, 3, 2), t(65, 67, 4, 3),
                                                                               t(67, 69, 10, 1)])]),
        ])
        let spots = log.troubleSpots(since: day(5), minAttempts: 5)
        #expect(spots == [t(60, 62, 6, 3), t(67, 69, 10, 1)])  // 65→67 had too few attempts
    }

    @Test func scoreFromSessionStatsIsAtWrittenPitch() {
        let scale = Exercise.builtIn[0]
        let rendered = Renderer.render(Loop(exercise: scale, mode: .playAlong),
                                       settings: RenderSettings(tempo: 60, sampleRate: 48000, transpose: 5))
        var tracker = PerformanceTracker(rendered)
        for note in rendered.loop.notes {
            tracker.noteOn(pitch: note.pitch + 5, frame: rendered.timing.frame(atTick: note.startTick))
        }
        var stats = SessionStats()
        for result in tracker.advance(toFrame: rendered.frameCount) { stats.add(result) }
        let score = PracticeRecord.Score(stats, transpose: 5)!
        #expect(score.notes == 16 && score.correctPitch == 16 && score.onTime == 16)
        #expect(score.transitions.first == .init(from: 60, to: 62, attempts: 1, problems: 0))
        #expect(PracticeRecord.Score(SessionStats(), transpose: 0) == nil)
    }
}
