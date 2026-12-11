import Foundation
import Observation
import SwarabhyasCore
import UIKit

enum NotationDisplay: String, CaseIterable {
    case hidden, sargam, western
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

    private(set) var isPlaying = false { didSet { updateIdleTimer() } }
    private(set) var errorMessage: String?

    @ObservationIgnored private let player = LoopPlayer()
    @ObservationIgnored private let defaults: UserDefaults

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
        notation = defaults.string(forKey: Key.notation.rawValue).flatMap(NotationDisplay.init) ?? .hidden
        keepScreenOn = defaults.object(forKey: Key.keepScreenOn.rawValue) as? Bool ?? true

        player.melodyVolume = Float(melodyVolume)
        player.clickVolume = Float(clickVolume)
        player.onEvent = { [weak self] event in self?.handle(event) }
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
        isPlaying = true
        errorMessage = nil
        let loop = Loop(exercise: selected, mode: mode)
        Task {
            do {
                try await player.play(loop, tempo: tempo, transpose: transpose)
            } catch {
                isPlaying = false
                errorMessage = "Could not start audio: \(error.localizedDescription)"
            }
        }
    }

    func stop() {
        player.stop()
        isPlaying = false
    }

    func adjustTempo(by delta: Int) {
        tempo = (tempo + delta).clamped(to: Self.tempoRange)
    }

    func position() -> Loop.Position? { player.position() }

    /// How a note is labeled in the notation display, at sounding pitch.
    func label(for pitch: Int) -> String {
        switch notation {
        case .hidden: ""
        case .sargam: Pitch.sargam(midi: pitch)
        case .western: Pitch.name(midi: pitch + transpose)
        }
    }

    // MARK: - Private

    private func restartIfPlaying() {
        if isPlaying { play() }
    }

    private func handle(_ event: LoopPlayer.Event) {
        switch event {
        case .stopped:
            isPlaying = false
        case .resumeSuggested, .needsRestart:
            play()
        }
    }

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = isPlaying && keepScreenOn
    }

    private enum Key: String {
        case exercise, tempo, mode, semitones, octaves, melodyVolume, clickVolume, notation, keepScreenOn
    }

    private func save(_ value: Any, _ key: Key) {
        defaults.set(value, forKey: key.rawValue)
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
