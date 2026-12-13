import SwiftUI

/// Measures the delay between hearing a click and the app receiving your
/// MIDI note, so that scoring isn't biased early or late.
struct CalibrationView: View {
    @Environment(PracticeModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer()
                switch model.calibration {
                case .idle:
                    Text("You'll hear four clicks to count in, then keep going. Play any note exactly on each click until the app has heard \(PracticeModel.calibrationHits).")
                        .multilineTextAlignment(.center)
                    if !model.midi.isConnected {
                        Label("Connect your instrument first.", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                    Button("Start") { model.startCalibration() }
                        .buttonStyle(.borderedProminent)
                        .disabled(!model.midi.isConnected)
                case .listening(let hits):
                    Text("Play on every click")
                        .font(.title2.weight(.semibold))
                    ProgressView(value: Double(hits), total: Double(PracticeModel.calibrationHits))
                        .frame(maxWidth: 240)
                    Text("\(hits) of \(PracticeModel.calibrationHits)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                case .done(let offset):
                    Text("Measured delay")
                        .foregroundStyle(.secondary)
                    Text("\(Int(offset.rounded())) ms")
                        .font(.system(size: 56, weight: .semibold, design: .rounded))
                    HStack {
                        Button("Try again") { model.startCalibration() }
                            .buttonStyle(.bordered)
                        Button("Save") {
                            model.saveCalibration()
                            dismiss()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                case .failed:
                    Text("Too few notes were close to the clicks. Try again, playing right on each click.")
                        .multilineTextAlignment(.center)
                    Button("Try again") { model.startCalibration() }
                        .buttonStyle(.borderedProminent)
                }
                Spacer()
            }
            .padding()
            .navigationTitle("Calibrate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        model.cancelCalibration()
                        dismiss()
                    }
                }
            }
        }
        .interactiveDismissDisabled()
    }
}
