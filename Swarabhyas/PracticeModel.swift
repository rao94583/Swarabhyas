import Foundation
import Observation
import SwarabhyasCore
import UIKit

/// How the current note is named on the practice screen.
enum NotationDisplay: String, CaseIterable {
    case sargam, western
}

/// A beat indicator on the playing screen, for when the clicks are hard to
/// hear over the instrument.
enum VisualMetronome: String, CaseIterable {
    case off
    /// A dot under the note that pulses on each beat.
    case dot
    /// The note itself swells on each beat.
    case note
}

/// What is shown after stopping a session in which MIDI notes were scored:
/// the last exercise and tempo played.
struct SessionSummary: Identifiable {
    let id = UUID()
    let stats: SessionStats
    let title: String
    let tempo: Int
    let mode: PracticeMode
    let duration: TimeInterval
    /// The whole session, from Play to Stop, for the progress history.
    let record: PracticeRecord
    /// Whether it was added to the history when it stopped.
    let tracked: Bool
}

/// The app's state: what to practice and how. Settings are saved in
/// UserDefaults as they change. Changing anything that affects the audio
/// while playing restarts the loop from beat zero.
@Observable
final class PracticeModel {
    static let tempoRange = 30...180
    static let tempoPresets = [60, 90, 120]
    static let transposeRange = -11...11
    static let octaveRange = -2...1
    static let starterID = "starter"
    static let lowestNoteRange = 36...72
    static let defaultInputDelayMs = 15
    static let inputDelayRange = -50...150

    /// The exercise set shown: "starter" for the original exercises, or a raga's id.
    var ragaID: String { didSet { save(ragaID, .raga); selectRagaChanged(from: oldValue) } }
    var selectedID: String { didSet { save(selectedID, .exercise); restartIfPlaying() } }
    /// The lowest note the instrument can play (sounding MIDI pitch). Paltas
    /// reach down to mandra Pa, but not below this.
    var lowestNote: Int { didSet { save(lowestNote, .lowestNote); restartIfPlaying() } }
    var tempo: Int { didSet { save(tempo, .tempo); restartIfPlaying() } }
    var mode: PracticeMode { didSet { save(mode.rawValue, .mode); restartIfPlaying() } }
    var transposeSemitones: Int { didSet { save(transposeSemitones, .semitones); restartIfPlaying() } }
    var transposeOctaves: Int { didSet { save(transposeOctaves, .octaves); restartIfPlaying() } }
    var melodyVolume: Double { didSet { save(melodyVolume, .melodyVolume); player.melodyVolume = Float(melodyVolume) } }
    var clickVolume: Double { didSet { save(clickVolume, .clickVolume); player.clickVolume = Float(clickVolume) } }
    var notation: NotationDisplay { didSet { save(notation.rawValue, .notation) } }
    var visualMetronome: VisualMetronome { didSet { save(visualMetronome.rawValue, .visualMetronome) } }
    /// Whether a session goes into the progress history when it stops. Can be
    /// switched while playing; off is for just messing around.
    var trackProgress: Bool { didSet { save(trackProgress, .trackProgress) } }
    var instrument: Instrument { didSet { save(instrument.rawValue, .instrument); restartIfPlaying() } }
    var subdivisionClicks: Bool { didSet { save(subdivisionClicks, .subdivisionClicks); restartIfPlaying() } }
    /// In call and response, no clicks while you answer, and the answer is
    /// scored for steady timing rather than for being on the beat.
    var relativeEcho: Bool { didSet { save(relativeEcho, .relativeEcho); restartIfPlaying() } }
    var keepScreenOn: Bool { didSet { save(keepScreenOn, .keepScreenOn); updateIdleTimer() } }
    /// Go on reading MIDI in the background while another app plays; see BackgroundKeeper.
    var listenInBackground: Bool { didSet { save(listenInBackground, .listenInBackground); updateBackgroundKeeper() } }
    /// Set by the app as it moves to and from the background.
    @ObservationIgnored var isInBackground = false { didSet { updateBackgroundKeeper() } }
    /// How long after you play a note it reaches the app. Bluetooth MIDI on
    /// iOS sends every 11.25-15 ms, so 15 ms is a typical figure.
    var inputDelayMs: Int { didSet { save(inputDelayMs, .inputDelayMs) } }

    private(set) var isPlaying = false { didSet { updateIdleTimer(); updateBackgroundKeeper() } }
    private(set) var errorMessage: String?
    /// The most recently scored phrase, for the strip on the practice screen.
    private(set) var lastResult: SegmentResult?
    /// Set when a scored session stops; the summary sheet clears it.
    var summary: SessionSummary?
    var showingSettings = false
    /// Demo video only: score a simulated performance instead of MIDI input.
    @ObservationIgnored var simulatedPlaying = false

    let midi = MIDIInput()
    let delayMeasurer = DelayMeasurer()
    let history: PracticeHistory
    var showingDashboard = false

    @ObservationIgnored private let player = LoopPlayer()
    @ObservationIgnored private let backgroundKeeper = BackgroundKeeper()
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var tracker: PerformanceTracker?
    @ObservationIgnored private var session = SessionStats()
    @ObservationIgnored private var scoringTask: Task<Void, Never>?
    /// The session from Play to Stop; each exercise, tempo or mode played in
    /// it is a part.
    @ObservationIgnored private var record: PracticeRecord?
    @ObservationIgnored private var part: PartInfo?
    @ObservationIgnored private var partStart = Date()

    /// Shorter sessions with nothing scored aren't kept: probably a stray tap.
    static let minimumTrackedSeconds = 15.0

    private struct PartInfo {
        var exerciseID: String
        var title: String
        var tempo: Int
        var mode: PracticeMode
        var relativeTiming: Bool
        var transpose: Int
    }

    init(defaults: UserDefaults = .standard, history: PracticeHistory = PracticeHistory()) {
        self.defaults = defaults
        self.history = history
        ragaID = defaults.string(forKey: Key.raga.rawValue).flatMap { id in
            id == Self.starterID || Raga.all.contains { $0.id == id } ? id : nil
        } ?? Self.starterID
        selectedID = defaults.string(forKey: Key.exercise.rawValue) ?? ""
        lowestNote = (defaults.object(forKey: Key.lowestNote.rawValue) as? Int)
            .map { $0.clamped(to: Self.lowestNoteRange) } ?? 60
        tempo = (defaults.object(forKey: Key.tempo.rawValue) as? Int)
            .map { $0.clamped(to: Self.tempoRange) } ?? 60
        mode = defaults.string(forKey: Key.mode.rawValue).flatMap(PracticeMode.init) ?? .playAlong
        transposeSemitones = (defaults.object(forKey: Key.semitones.rawValue) as? Int)
            .map { $0.clamped(to: Self.transposeRange) } ?? 0
        transposeOctaves = (defaults.object(forKey: Key.octaves.rawValue) as? Int)
            .map { $0.clamped(to: Self.octaveRange) } ?? 0
        melodyVolume = defaults.object(forKey: Key.melodyVolume.rawValue) as? Double ?? 0.8
        clickVolume = defaults.object(forKey: Key.clickVolume.rawValue) as? Double ?? 0.6
        notation = defaults.string(forKey: Key.notation.rawValue).flatMap(NotationDisplay.init) ?? .sargam
        visualMetronome = defaults.string(forKey: Key.visualMetronome.rawValue).flatMap(VisualMetronome.init) ?? .off
        trackProgress = defaults.object(forKey: Key.trackProgress.rawValue) as? Bool ?? true
        keepScreenOn = defaults.object(forKey: Key.keepScreenOn.rawValue) as? Bool ?? true
        listenInBackground = defaults.object(forKey: Key.listenInBackground.rawValue) as? Bool ?? true
        subdivisionClicks = defaults.object(forKey: Key.subdivisionClicks.rawValue) as? Bool ?? true
        relativeEcho = defaults.bool(forKey: Key.relativeEcho.rawValue)
        instrument = defaults.string(forKey: Key.instrument.rawValue).flatMap(Instrument.init) ?? .flute
        inputDelayMs = (defaults.object(forKey: Key.inputDelayMs.rawValue) as? Int)
            .map { $0.clamped(to: Self.inputDelayRange) } ?? Self.defaultInputDelayMs
        defaults.removeObject(forKey: "latencyOffsetMs")  // from the old play-along calibration

        player.melodyVolume = Float(melodyVolume)
        player.clickVolume = Float(clickVolume)
        player.onEvent = { [weak self] event in self?.handle(event) }
        midi.onNoteOn = { [weak self] pitch, hostTime in self?.noteOn(pitch, hostTime: hostTime) }
        // For development: `-autoplay YES` on the launch command line.
        if defaults.bool(forKey: "autoplay") { play() }
    }

    var raga: Raga? { Raga.all.first { $0.id == ragaID } }

    /// The exercises of the chosen set. Paltas depend on Sa and the
    /// instrument's lowest note, which decide how far into mandra they go.
    var exercises: [Exercise] {
        guard let raga else { return Exercise.builtIn }
        let lowest = lowestNote - transpose
        var list = Palta.allCases.map { Exercise.palta($0, raga: raga, lowest: lowest) }
        list.insert(Exercise.pakad(raga, lowest: lowest), at: 1)  // after the aaroh and avroh
        return list
    }

    var selected: Exercise { exercises.first { $0.id == selectedID } ?? exercises[0] }

    /// E.g. "Yaman · Groups of three".
    var selectedTitle: String { raga.map { "\($0.name) · \(selected.title)" } ?? selected.title }

    /// Total transposition in semitones; 0 means Sa = C4.
    var transpose: Int { transposeSemitones + 12 * transposeOctaves }

    /// The MIDI pitch of Sa as heard.
    var saPitch: Int { 60 + transpose }

    // MARK: - Actions

    /// Tapping a row: start it, or switch to it if something else is playing.
    func tap(_ exercise: Exercise) {
        if selectedID == exercise.id {
            if !isPlaying { play() }
        } else {
            selectedID = exercise.id  // restarts if playing
            if !isPlaying { play() }
        }
    }

    func togglePlay() {
        isPlaying ? stop() : play()
    }

    /// Starts a session, or with one playing, a new part of it.
    func play() {
        if isPlaying { endPart() } else { beginSession() }
        isPlaying = true
        errorMessage = nil
        beginPart()
        let loop = Loop(exercise: selected, mode: mode)
        Task {
            do {
                guard let rendered = try await player.play(loop, tempo: tempo, transpose: transpose,
                                                                   subdivisionClicks: subdivisionClicks,
                                                                   silentResponses: relativeEcho,
                                                                   instrument: instrument) else { return }
                tracker = PerformanceTracker(rendered, relativeTiming: relativeEcho)
                if simulatedPlaying {
                    for note in DemoDirector.performance(for: rendered) {
                        tracker!.noteOn(pitch: note.pitch, frame: note.frame)
                    }
                }
            } catch {
                isPlaying = false
                errorMessage = "Could not start audio: \(error.localizedDescription)"
            }
        }
    }

    func stop() {
        player.stop()
        isPlaying = false
        endSession()
    }

    /// Back to the start of the exercise. The session's scores so far are
    /// kept; a phrase cut short is not scored.
    func restart() {
        do {
            guard let rendered = try player.restart() else { return }
            scoreCompletedPhrases()
            tracker = PerformanceTracker(rendered, relativeTiming: relativeEcho)
        } catch {
            stop()
            errorMessage = "Could not restart audio: \(error.localizedDescription)"
        }
    }

    func adjustTempo(by delta: Int) {
        tempo = (tempo + delta).clamped(to: Self.tempoRange)
    }

    func position() -> Loop.Position? { player.position() }

    /// Demo video only: the loop playing and the frame being heard.
    var playback: (rendered: RenderedLoop, frame: Int)? {
        guard let rendered = player.current, let frame = player.heardFrame(atHostTime: mach_absolute_time())
        else { return nil }
        return (rendered, frame)
    }

    /// Demo video only.
    var outputSampleRate: Int { player.outputSampleRate }

    /// Demo video only.
    func recordOutput(_ deliver: @escaping @Sendable ([Float], Double) -> Void) {
        player.recordOutput(deliver)
    }

    // MARK: - Scoring

    private func beginSession() {
        record = PracticeRecord(start: .now)
    }

    private func beginPart() {
        scoringTask?.cancel()
        tracker = nil
        session = SessionStats()
        partStart = .now
        part = PartInfo(exerciseID: selected.id, title: selectedTitle, tempo: tempo, mode: mode,
                        relativeTiming: mode == .callAndResponse && relativeEcho, transpose: transpose)
        lastResult = nil
        scoringTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                self?.scoreCompletedPhrases()
            }
        }
    }

    /// Adds the part just played to the session. Its settings are the ones it
    /// started with: when a setting changes while playing, the model already
    /// holds the new value.
    private func endPart() {
        scoringTask?.cancel()
        scoringTask = nil
        scoreCompletedPhrases()
        tracker = nil
        guard let part else { return }
        self.part = nil
        let seconds = Date.now.timeIntervalSince(partStart)
        guard seconds >= 1 || session.notes > 0 else { return }
        record?.parts.append(PracticeRecord.Part(
            exerciseID: part.exerciseID, title: part.title, tempo: part.tempo, mode: part.mode,
            relativeTiming: part.relativeTiming, seconds: seconds,
            score: PracticeRecord.Score(session, transpose: part.transpose)))
    }

    private func endSession() {
        let info = part
        let seconds = Date.now.timeIntervalSince(partStart)
        endPart()
        guard let record else { return }
        self.record = nil
        let tracked = trackProgress && !record.parts.isEmpty
            && (record.seconds >= Self.minimumTrackedSeconds || record.totals.notes > 0)
        if tracked { history.add(record) }
        if session.notes > 0, let info {
            summary = SessionSummary(stats: session, title: info.title, tempo: info.tempo, mode: info.mode,
                                     duration: seconds, record: record, tracked: tracked)
        }
        session = SessionStats()
    }

    private func scoreCompletedPhrases() {
        guard tracker != nil, let frame = player.heardFrame(atHostTime: mach_absolute_time()) else { return }
        for result in tracker!.advance(toFrame: frame) {
            session.add(result)
            lastResult = result
        }
    }

    private func noteOn(_ pitch: Int, hostTime: UInt64) {
        delayMeasurer.noteOn(hostTime: hostTime)
        guard tracker != nil, let frame = player.heardFrame(atHostTime: hostTime) else { return }
        let delay = inputDelayMs * player.outputSampleRate / 1000
        tracker!.noteOn(pitch: pitch, frame: frame - delay)
    }

    // MARK: - Private

    /// Keeps the same palta when switching ragas, e.g. Yaman's groups of
    /// three after Bilawal's.
    private func selectRagaChanged(from old: String) {
        let palta = selectedID.hasPrefix(old + "-") ? String(selectedID.dropFirst(old.count + 1)) : nil
        if let palta, let match = exercises.first(where: { $0.id == "\(ragaID)-\(palta)" }) {
            selectedID = match.id
        } else if !exercises.contains(where: { $0.id == selectedID }) {
            selectedID = exercises[0].id
        }
    }

    private func restartIfPlaying() {
        if isPlaying { play() }
    }

    private func handle(_ event: LoopPlayer.Event) {
        switch event {
        case .stopped:
            isPlaying = false
            endSession()
        case .resumeSuggested, .needsRestart:
            play()
        }
    }

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = isPlaying && keepScreenOn
    }

    /// While the app's own loop plays it stays awake anyway, and that loop's
    /// audio session doesn't mix with other apps.
    private func updateBackgroundKeeper() {
        if isInBackground && !isPlaying && listenInBackground && midi.isConnected {
            backgroundKeeper.start()
        } else {
            backgroundKeeper.stop()
        }
    }

    private enum Key: String {
        case exercise, tempo, mode, semitones, octaves, melodyVolume, clickVolume, notation, keepScreenOn
        case inputDelayMs, subdivisionClicks, raga, lowestNote, instrument, relativeEcho, listenInBackground
        case visualMetronome, trackProgress
    }

    private func save(_ value: Any?, _ key: Key) {
        defaults.set(value, forKey: key.rawValue)
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
