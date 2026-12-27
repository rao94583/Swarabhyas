import SwarabhyasCore
import SwiftUI

struct SettingsView: View {
    @Environment(PracticeModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var showingMeasure = false

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section("Sound") {
                    Picker("Melody", selection: $model.instrument) {
                        ForEach(Instrument.allCases) { Text($0.title).tag($0) }
                    }
                }

                Section {
                    Stepper(value: $model.transposeSemitones, in: PracticeModel.transposeRange) {
                        LabeledContent("Semitones", value: signed(model.transposeSemitones))
                    }
                    Stepper(value: $model.transposeOctaves, in: PracticeModel.octaveRange) {
                        LabeledContent("Octaves", value: signed(model.transposeOctaves))
                    }
                    LabeledContent("Sa sounds as", value: Pitch.name(midi: model.saPitch))
                    Stepper(value: $model.lowestNote, in: PracticeModel.lowestNoteRange) {
                        LabeledContent("Instrument's lowest note", value: Pitch.name(midi: model.lowestNote))
                    }
                    if model.transpose != 0 {
                        Button("Reset to C4") {
                            model.transposeSemitones = 0
                            model.transposeOctaves = 0
                        }
                    }
                } header: {
                    Text("Transpose")
                } footer: {
                    Text("Concert pitch, A4 = 440 Hz. Set the Brisa to the same sounding pitch. Paltas go down to mandra Pa, but not below the instrument's lowest note: with Sa at C4 and a lowest note of C4 they start on Sa; raise Sa to F4 to reach mandra Pa.")
                }

                Section("Display") {
                    Picker("Note names", selection: $model.notation) {
                        Text("Sargam").tag(NotationDisplay.sargam)
                        Text("Western").tag(NotationDisplay.western)
                    }
                    Toggle("Keep screen on while playing", isOn: $model.keepScreenOn)
                }

                Section {
                    LabeledContent("Instrument", value: model.midi.sourceNames.first ?? "Not connected")
                    if let note = model.midi.lastNote {
                        LabeledContent("Last note received", value: "\(model.noteText(note)) · \(Notation.western(note).name)\(Notation.western(note).octave) · MIDI \(note)")
                    }
                    Stepper(value: $model.inputDelayMs, in: PracticeModel.inputDelayRange, step: 5) {
                        LabeledContent("Input delay", value: "\(model.inputDelayMs) ms")
                    }
                    Button("Measure with microphone…") { showingMeasure = true }
                    if model.inputDelayMs != PracticeModel.defaultInputDelayMs {
                        Button("Reset to \(PracticeModel.defaultInputDelayMs) ms") {
                            model.inputDelayMs = PracticeModel.defaultInputDelayMs
                        }
                    }
                } header: {
                    Text("Scoring")
                } footer: {
                    Text("With a MIDI instrument connected, your notes are checked against the exercise. Input delay is how long a note takes to reach the app after the instrument sounds: 15 ms is typical for Bluetooth MIDI on iPhone, or measure it with the microphone.")
                }

                Section {
                    Toggle("Listen in the background", isOn: $model.listenInBackground)
                } header: {
                    Text("Instrument")
                } footer: {
                    Text("Keeps reading the instrument's MIDI while another app plays, such as a backing track on YouTube. A Brisa connected by USB hangs after about 30 seconds of playing when nothing reads its MIDI.")
                }

                Section {
                    Toggle("Relative timing", isOn: $model.relativeEcho)
                } header: {
                    Text("Call and response")
                } footer: {
                    Text("No metronome while you answer, and you needn't come in on the beat: your notes are timed against each other, so what counts is playing them evenly at the call's tempo. The strip shows how early or late you came in.")
                }

                Section {
                    Toggle("Subdivision clicks", isOn: $model.subdivisionClicks)
                    Picker("Visual metronome", selection: $model.visualMetronome) {
                        Text("Off").tag(VisualMetronome.off)
                        Text("Pulsing dot").tag(VisualMetronome.dot)
                        Text("Pulsing note").tag(VisualMetronome.note)
                    }
                } header: {
                    Text("Metronome")
                } footer: {
                    Text("Subdivision clicks: a softer click between the beats, on every note of the exercise: halfway for two notes per beat, in thirds for triplets. Helps keep a steady pulse at slow tempos. The visual metronome pulses on every beat, more strongly at the start of each phrase, and rests with the clicks during relative-timing answers.")
                }

                Section("Volume") {
                    LabeledContent("Melody") { Slider(value: $model.melodyVolume, in: 0...1) }
                    LabeledContent("Metronome") { Slider(value: $model.clickVolume, in: 0...1) }
                }
            }
            .sheet(isPresented: $showingMeasure) {
                MeasureDelayView()
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func signed(_ n: Int) -> String { n > 0 ? "+\(n)" : "\(n)" }
}
