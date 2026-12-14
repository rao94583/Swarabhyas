import Foundation
import SwarabhyasCore

/// Drives the app through a scripted tour for the demo video, started with
/// `-demo YES` on the launch command line (see Tools/demo/make-demo.sh).
/// It records the app's audio output and the caption timeline, with
/// wall-clock times, into the app's Documents folder for the video tools.
/// Scoring is shown with a simulated performance, not real MIDI input.
final class DemoDirector {
    static var isRequested: Bool { UserDefaults.standard.bool(forKey: "demo") }

    /// A model with default settings, separate from the user's own.
    static func makeModel() -> PracticeModel {
        let defaults = UserDefaults(suiteName: "demo")!
        defaults.removePersistentDomain(forName: "demo")
        return PracticeModel(defaults: defaults)
    }

    private let model: PracticeModel
    private var captions: [(time: Double, text: String)] = []
    private var audio: [Float] = []
    private var audioChunks: [(time: Double, frames: Int)] = []

    init(model: PracticeModel) { self.model = model }

    func run() async {
        model.recordOutput { [weak self] samples, time in
            DispatchQueue.main.async { self?.audioChunks.append((time, samples.count)); self?.audio += samples }
        }
        model.midi.simulateConnection(name: "AE-BRISA")
        model.simulatedPlaying = true
        mark("start")

        // The video tools show a title card over the first few seconds.
        await wait(4)
        await caption("Pick an exercise, and it loops until you stop it.", for: 3.5)
        model.ragaID = "yaman"
        await caption("Paltas and the pakad for ten ragas.", for: 3.5)
        model.selectedID = "yaman-pakad"
        model.mode = .callAndResponse
        model.tempo = 72
        await caption("Echo mode: the app plays a phrase, then it's your turn.", for: 3.5)

        model.play()
        await caption("While playing, the screen shows only the note: in sargam, or Western names.", for: 7)
        await caption("Your turn, in gold: play the phrase back.", for: 7)
        await caption("With a Bluetooth MIDI instrument, every note is scored. (Simulated playing here.)", for: 8)
        model.stop()
        await caption("After each session: a summary of how you did.", for: 6)
        model.summary = nil
        model.simulatedPlaying = false

        await wait(0.8)
        model.showingSettings = true
        await caption("Settings: sounds, transposition, metronome and scoring.", for: 3.5)
        model.instrument = .shakuhachi
        await caption("Sampled instruments: flute, shakuhachi, shehnai, harmonium and more.", for: 3.5)
        model.showingSettings = false
        await wait(0.8)

        model.ragaID = "bhairavi"
        model.selectedID = "bhairavi-threes"
        model.mode = .playAlong
        model.tempo = 90
        await caption("Play along: groups of three in Bhairavi, on the shakuhachi.", for: 3)
        model.play()
        await caption("Seamless loops, timed to the sample.", for: 11)
        model.stop()
        model.summary = nil
        captions.append((now, ""))

        // The end card covers the last few seconds.
        mark("end")
        await wait(4)
        save()
    }

    // MARK: - Timeline

    private var now: Double { Date().timeIntervalSince1970 }

    private func caption(_ text: String, for seconds: Double) async {
        captions.append((now, text))
        await wait(seconds)
    }

    private var marks: [String: Double] = [:]
    private func mark(_ name: String) { marks[name] = now }

    private func wait(_ seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    /// Writes demo-audio.f32 (mono float32 samples), demo.json (sample
    /// rate, audio chunk times, captions, marks) and demo-done.
    private func save() {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let rate = Double(model.outputSampleRate)
        let json: [String: Any] = [
            "sampleRate": rate,
            "audioChunks": audioChunks.map { ["time": $0.time, "frames": $0.frames] },
            "captions": captions.map { ["time": $0.time, "text": $0.text] },
            "marks": marks,
        ]
        audio.withUnsafeBytes { try? Data($0).write(to: folder.appendingPathComponent("demo-audio.f32")) }
        try? JSONSerialization.data(withJSONObject: json, options: .prettyPrinted)
            .write(to: folder.appendingPathComponent("demo.json"))
        try? Data().write(to: folder.appendingPathComponent("demo-done"))
    }

    // MARK: - Simulated playing

    /// A plausible performance of a loop's scored phrases for ten
    /// repetitions: mostly on time, sometimes early, an occasional wrong or
    /// missed note. Deterministic, so every recording looks the same.
    static func performance(for rendered: RenderedLoop) -> [(pitch: Int, frame: Int)] {
        var seed: UInt64 = 42
        func random() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 11) / Double(1 << 53)
        }
        let ms = Double(rendered.settings.sampleRate) / 1000
        let loop = rendered.loop
        var notes: [(Int, Int)] = []
        for iteration in 0..<10 {
            for segment in loop.segments where segment.kind != .call {
                let shift = segment.kind == .response ? segment.endTick - segment.startTick : 0
                for note in loop.notes where note.phraseIndex == segment.phraseIndex {
                    let r = random()
                    if r < 0.03 { continue }  // missed
                    let error = r < 0.15 ? -45 - 30 * random() : (random() - 0.55) * 50
                    let pitch = note.pitch + rendered.settings.transpose + (r > 0.96 ? 1 : 0)
                    let frame = iteration * rendered.frameCount
                        + rendered.timing.frame(atTick: note.startTick + shift) + Int(error * ms)
                    notes.append((pitch, frame))
                }
            }
        }
        return notes
    }
}
