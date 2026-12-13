import SwarabhyasCore
import SwiftUI

/// Measures the input delay with the microphone: the time from the
/// instrument's sound to its MIDI note-on.
struct MeasureDelayView: View {
    @Environment(PracticeModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    private var measurer: DelayMeasurer { model.delayMeasurer }

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer()
                switch measurer.state {
                case .idle:
                    Text("Turn on the instrument's speaker and hold the phone near it. Then play \(DelayMeasurer.targetNotes) short notes, any pitch, with a gap of about a second between them.")
                        .multilineTextAlignment(.center)
                    if !model.midi.isConnected {
                        Label("Connect your instrument first.", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                    Button("Start") {
                        model.stop()
                        Task { await measurer.start() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.midi.isConnected)
                case .recording(let notes):
                    Label("Listening", systemImage: "mic.fill")
                        .font(.title2.weight(.semibold))
                    ProgressView(value: Double(notes), total: Double(DelayMeasurer.targetNotes))
                        .frame(maxWidth: 240)
                    Text("\(notes) of \(DelayMeasurer.targetNotes) notes")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                case .done(let m):
                    Text("MIDI arrives after the sound by")
                        .foregroundStyle(.secondary)
                    Text("\(Int(m.delayMs.rounded())) ms")
                        .font(.system(size: 56, weight: .semibold, design: .rounded))
                    Text("from \(m.notes) notes, varying by about ± \(Int(m.spreadMs.rounded())) ms")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    HStack {
                        Button("Measure again") { Task { await measurer.start() } }
                            .buttonStyle(.bordered)
                        Button("Use \(Int(m.delayMs.rounded())) ms") {
                            model.inputDelayMs = Int(m.delayMs.rounded()).clamped(to: PracticeModel.inputDelayRange)
                            measurer.reset()
                            dismiss()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                case .failed(let message):
                    Text(message)
                        .multilineTextAlignment(.center)
                    Button("Try again") { Task { await measurer.start() } }
                        .buttonStyle(.borderedProminent)
                }
                Spacer()
            }
            .padding()
            .navigationTitle("Measure delay")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        measurer.cancel()
                        dismiss()
                    }
                }
            }
        }
        .interactiveDismissDisabled()
    }
}
