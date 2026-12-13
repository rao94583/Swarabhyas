import SwarabhyasCore
import SwiftUI

struct SettingsView: View {
    @Environment(PracticeModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var showingCalibration = false

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section {
                    Stepper(value: $model.transposeSemitones, in: PracticeModel.transposeRange) {
                        LabeledContent("Semitones", value: signed(model.transposeSemitones))
                    }
                    Stepper(value: $model.transposeOctaves, in: PracticeModel.octaveRange) {
                        LabeledContent("Octaves", value: signed(model.transposeOctaves))
                    }
                    LabeledContent("Sa sounds as", value: Pitch.name(midi: model.saPitch))
                    if model.transpose != 0 {
                        Button("Reset to C4") {
                            model.transposeSemitones = 0
                            model.transposeOctaves = 0
                        }
                    }
                } header: {
                    Text("Transpose")
                } footer: {
                    Text("Concert pitch, A4 = 440 Hz. Set the Brisa to the same sounding pitch.")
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
                    LabeledContent("Latency", value: model.latencyOffsetMs.map { "\(Int($0.rounded())) ms" } ?? "Not calibrated")
                    Button("Calibrate…") { showingCalibration = true }
                } header: {
                    Text("Scoring")
                } footer: {
                    Text("With a MIDI instrument connected, your notes are checked against the exercise. Calibrate once by playing along with clicks, so that timing isn't judged early or late.")
                }

                Section("Volume") {
                    LabeledContent("Melody") { Slider(value: $model.melodyVolume, in: 0...1) }
                    LabeledContent("Metronome") { Slider(value: $model.clickVolume, in: 0...1) }
                }
            }
            .sheet(isPresented: $showingCalibration) {
                CalibrationView()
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
