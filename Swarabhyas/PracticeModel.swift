import Foundation
import Observation
import SwarabhyasCore
import UIKit

/// How the current note is named on the practice screen.
enum NotationDisplay: String, CaseIterable {
    case sargam, western
}

/// What is shown after stopping a session in which MIDI notes were scored.
struct SessionSummary: Identifiable {
    let id = UUID()
    let stats: SessionStats
    let title: String
    let tempo: Int
    let mode: PracticeMode
    let duration: TimeInterval
}

enum CalibrationState: Equatable {
    case idle
    /// Clicks are playing; `hits` notes have been counted so far.
    case listening(hits: Int)
    case done(offsetMs: Double)
    case failed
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

    let exercises = Exercise.builtIn

    var selectedID: String { didSet { save(selectedID, .exercise); restartIfPlaying() } }
    var tempo: Int { didSet { save(tempo, .tempo); restartIfPlaying() } }
    var mode: PracticeMode { didSet { save(mode.rawValue, .mode); restartIfPlaying() } }
    var transposeSemitones: Int { didSet { save(transposeSemitones, .semitones); restartIfPlaying() } }
    var transposeOctaves: Int { didSet { save(transposeOctaves, .octaves); restartIfPlaying() } }
    var melodyVolume: Double { didSet { save(melodyVolume, .melodyVolume); player.melodyVolume = Float(melodyVolume) } }
    var clickVolume: Double { didSet { save(clickVolume, .clickVolume); player.clickVolume = Float(clickVolume) } }
    var notation: NotationDisplay { didSet { save(notation.rawValue, .notation) } }
    var keepScreenOn: Bool { didSet { save(keepScreenOn, .keepScreenOn); updateIdleTimer() } }
    /// Measured delay of MIDI input relative to the clicks you hear; nil until calibrated.
    var latencyOffsetMs: Double? { didSet { save(latencyOffsetMs, .latencyOffsetMs) } }

    private(set) var isPlaying = false { didSet { updateIdleTimer() } }
    private(set) var errorMessage: String?
    /// The most recently scored phrase, for the strip on the practice screen.
    private(set) var lastResult: SegmentResult?
    /// Set when a scored session stops; the summary sheet clears it.
    var summary: SessionSummary?
    private(set) var calibration = CalibrationState.idle

    let midi = MIDIInput()

    @ObservationIgnored private let player = LoopPlayer()
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var tracker: PerformanceTracker?
    @ObservationIgnored private var session = SessionStats()
    @ObservationIgnored private var sessionStart = Date()
    @ObservationIgnored private var scoringTask: Task<Void, Never>?
    @ObservationIgnored private var calibrationFrames: [Int] = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let exercises = Exercise.builtIn
        let savedID = defaults.string(forKey: Key.exercise.rawValue)
        selectedID = exercises.contains { $0.id == savedID } ? savedID! : exercises[0].id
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
        keepScreenOn = defaults.object(forKey: Key.keepScreenOn.rawValue) as? Bool ?? true
        latencyOffsetMs = defaults.object(forKey: Key.latencyOffsetMs.rawValue) as? Double

        player.melodyVolume = Float(melodyVolume)
        player.clickVolume = Float(clickVolume)
        player.onEvent = { [weak self] event in self?.handle(event) }
        midi.onNoteOn = { [weak self] pitch, hostTime in self?.noteOn(pitch, hostTime: hostTime) }
        // For development: `-autoplay YES` on the launch command line.
        if defaults.bool(forKey: "autoplay") { play() }
    }

    var selected: Exercise { exercises.first { $0.id == selectedID } ?? exercises[0] }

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

    func play() {
        cancelCalibration()
        isPlaying = true
        errorMessage = nil
        beginSession()
        let loop = Loop(exercise: selected, mode: mode)
        Task {
            do {
                guard let rendered = try await player.play(loop, tempo: tempo, transpose: transpose) else { return }
                tracker = PerformanceTracker(rendered)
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

    func adjustTempo(by delta: Int) {
        tempo = (tempo + delta).clamped(to: Self.tempoRange)
    }

    func position() -> Loop.Position? { player.position() }

    // MARK: - Calibration

    static let calibrationTempo = 90
    static let calibrationHits = 16

    /// Plays clicks; the player plays any note on each one.
    func startCalibration() {
        stop()
        calibrationFrames = []
        calibration = .listening(hits: 0)
        let loop = Loop(exercise: Calibration.clickTrack, mode: .playAlong)
        Task {
            do {
                try await player.play(loop, tempo: Self.calibrationTempo, transpose: 0)
            } catch {
                calibration = .failed
            }
        }
    }

    func cancelCalibration() {
        guard calibration != .idle else { return }
        if case .listening = calibration { player.stop() }
        calibration = .idle
    }

    func saveCalibration() {
        if case .done(let offset) = calibration { latencyOffsetMs = offset }
        calibration = .idle
    }

    private func calibrationNoteOn(hostTime: UInt64) {
        guard case .listening = calibration, let frame = player.heardFrame(atHostTime: hostTime) else { return }
        calibrationFrames.append(frame)
        let sampleRate = player.outputSampleRate
        let countIn = Double(Calibration.countInBeats) - 0.4
        let hits = calibrationFrames.filter {
            Double($0) >= countIn * 60 * Double(sampleRate) / Double(Self.calibrationTempo)
        }.count
        calibration = .listening(hits: hits)
        guard hits >= Self.calibrationHits else { return }
        player.stop()
        if let offset = Calibration.offsetMs(noteOnFrames: calibrationFrames,
                                             tempo: Self.calibrationTempo, sampleRate: sampleRate) {
            calibration = .done(offsetMs: offset)
        } else {
            calibration = .failed
        }
    }

    // MARK: - Scoring

    private func beginSession() {
        scoringTask?.cancel()
        tracker = nil
        session = SessionStats()
        sessionStart = .now
        lastResult = nil
        scoringTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                self?.scoreCompletedPhrases()
            }
        }
    }

    private func endSession() {
        scoringTask?.cancel()
        scoringTask = nil
        scoreCompletedPhrases()
        tracker = nil
        if session.notes > 0 {
            summary = SessionSummary(stats: session, title: selected.title, tempo: tempo, mode: mode,
                                     duration: Date.now.timeIntervalSince(sessionStart))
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
        if case .listening = calibration {
            calibrationNoteOn(hostTime: hostTime)
        } else if tracker != nil, let frame = player.heardFrame(atHostTime: hostTime) {
            let offset = Int((latencyOffsetMs ?? 0) * Double(player.outputSampleRate) / 1000)
            tracker!.noteOn(pitch: pitch, frame: frame - offset)
        }
    }

    // MARK: - Private

    private func restartIfPlaying() {
        if isPlaying { play() }
    }

    private func handle(_ event: LoopPlayer.Event) {
        switch event {
        case _ where calibration != .idle:
            cancelCalibration()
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

    private enum Key: String {
        case exercise, tempo, mode, semitones, octaves, melodyVolume, clickVolume, notation, keepScreenOn
        case latencyOffsetMs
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
