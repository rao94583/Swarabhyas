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
        model.instrument = .panFlute
        // A click on every note position, as when practising: otherwise
        // half-beat notes in a response interval fall between clicks.
        model.subdivisionClicks = true
        mark("start")

        // The video tools show a title card over the first few seconds.
        await wait(4)
        await caption("Swarabhyas loops melodic exercises, so you can practice by ear.", for: 4)

        model.ragaID = "bhairavi"
        await caption("Ten ragas, each with its pakad and seven paltas.", for: 2.2)
        model.ragaID = "malkauns"
        await wait(2.2)
        model.ragaID = "puriya-dhanashree"
        await wait(2.2)
        model.ragaID = "yaman"
        await caption("Each raga's svaras are shown in Devanagari, or as Western note names.", for: 3.5)

        model.selectedID = "yaman-pakad"
        model.mode = .callAndResponse
        model.tempo = 72
        await caption("Echo mode: the app plays Yaman's pakad, then it's your turn.", for: 3.5)

        model.play()
        await caption("While it plays, the screen shows only the note.", for: 5)
        await caption("Then it's your turn, in gold: play the phrase back.", for: 5.5)
        await caption("A Roland Aerophone Brisa sends each note over Bluetooth MIDI, and the app scores it. (Simulated playing in this video.)", for: 7)
        await caption("Each mark is one note of your last phrase: green on time, orange early or late, red wrong or missed.", for: 7)
        await caption("A mark left of its line was early, right of it late, by as much as you missed.", for: 1)
        await stopAtPhraseEnd(afterLoops: 2)
        await caption("When you stop: notes right, notes on time, and how steady your timing was…", for: 4.5)
        await caption("…and the trouble spots: the transitions that went wrong most often.", for: 5)
        model.summary = nil

        model.ragaID = "bhairavi"
        model.selectedID = "bhairavi-threes"
        model.mode = .playAlong
        model.tempo = 90
        await caption("Play along: Bhairavi in groups of three, looping without a gap.", for: 3)
        model.play()
        await wait(9)
        await stopAtPhraseEnd()
        model.summary = nil  // the summary was shown above
        await caption("Coming next: scoring through the microphone, for any instrument.", for: 4)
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

    /// Stops at the end of the phrase or response interval playing, or at
    /// the end of the given loop, fading out over the last moment so that
    /// no note is cut off.
    private func stopAtPhraseEnd(afterLoops loops: Int? = nil) async {
        while model.playback == nil { await wait(0.02) }
        let (rendered, frame) = model.playback!
        let ends = rendered.loop.segments.filter { $0.kind != .call }.map { rendered.timing.frame(atTick: $0.endTick) }
        let target = loops.map { $0 * rendered.frameCount }
            ?? (0...).lazy.flatMap { k in ends.map { k * rendered.frameCount + $0 } }.first { $0 > frame }!
        let fade = rendered.settings.sampleRate * 3 / 10
        while let p = model.playback, p.frame < target - fade { await wait(0.01) }
        let (melody, click) = (model.melodyVolume, model.clickVolume)
        for step in 1...15 {
            model.melodyVolume = melody * Double(15 - step) / 15
            model.clickVolume = click * Double(15 - step) / 15
            await wait(0.02)
        }
        model.stop()
        (model.melodyVolume, model.clickVolume) = (melody, click)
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
    /// missed note, and always late moving on from Ni, so that the summary
    /// has a trouble spot. Deterministic, so every recording looks the same.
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
                let phrase = loop.notes.filter { $0.phraseIndex == segment.phraseIndex }
                for (i, note) in phrase.enumerated() {
                    let r = random()
                    if r < 0.03 { continue }  // missed
                    let afterNi = i > 0 && phrase[i - 1].pitch % 12 == 11
                    let error = afterNi ? 65 + 25 * random() : r < 0.15 ? -45 - 30 * random() : (random() - 0.55) * 50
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
