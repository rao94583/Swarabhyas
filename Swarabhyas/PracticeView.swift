import SwarabhyasCore
import SwiftUI

/// The main screen: the exercise list, with the transport and the most-used
/// controls pinned below it.
struct PracticeView: View {
    @Environment(PracticeModel.self) private var model
    @State private var showingSettings = false

    var body: some View {
        NavigationStack {
            List(model.exercises) { exercise in
                ExerciseRow(exercise: exercise,
                            isSelected: exercise.id == model.selectedID,
                            isPlaying: model.isPlaying && exercise.id == model.selectedID)
                    .contentShape(Rectangle())
                    .onTapGesture { model.tap(exercise) }
            }
            .listStyle(.plain)
            .navigationTitle("Swarabhyas")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "slider.horizontal.3") { showingSettings = true }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                ControlPanel()
            }
            .sheet(isPresented: $showingSettings) {
                SettingsView()
                    .presentationDetents([.medium, .large])
            }
            .alert("Audio", isPresented: .constant(model.errorMessage != nil)) {
                Button("OK") {}
            } message: {
                Text(model.errorMessage ?? "")
            }
        }
    }
}

private struct ExerciseRow: View {
    let exercise: Exercise
    let isSelected: Bool
    let isPlaying: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isPlaying ? "speaker.wave.2.fill" : isSelected ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                .symbolEffect(.variableColor.iterative, isActive: isPlaying)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(exercise.title)
                    .font(.headline)
                Text("\(exercise.summary) · \(exercise.phrases.count) phrases")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
        .listRowBackground(isSelected ? Color.accentColor.opacity(0.12) : nil)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

private struct ControlPanel: View {
    @Environment(PracticeModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.selected.title)
                        .font(.headline)
                        .lineLimit(1)
                    Text("\(model.tempo) BPM · \(model.mode.title)\(transposeLabel)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: model.togglePlay) {
                    Image(systemName: model.isPlaying ? "stop.fill" : "play.fill")
                        .font(.title)
                        .frame(width: 64, height: 64)
                        .background(Circle().fill(Color.accentColor))
                        .foregroundStyle(Color(.systemBackground))
                }
                .accessibilityLabel(model.isPlaying ? "Stop" : "Play")
            }

            BeatIndicator()

            HStack(spacing: 8) {
                TempoButton(label: "−5") { model.adjustTempo(by: -5) }
                TempoButton(label: "−1") { model.adjustTempo(by: -1) }
                Text("\(model.tempo)")
                    .font(.system(.title, design: .rounded).monospacedDigit().weight(.semibold))
                    .frame(minWidth: 64)
                    .accessibilityLabel("\(model.tempo) beats per minute")
                TempoButton(label: "+1") { model.adjustTempo(by: 1) }
                TempoButton(label: "+5") { model.adjustTempo(by: 5) }
            }

            HStack {
                ForEach(PracticeModel.tempoPresets, id: \.self) { preset in
                    Button("\(preset)") { model.tempo = preset }
                        .buttonStyle(.bordered)
                        .tint(model.tempo == preset ? .accentColor : .secondary)
                }
                Spacer()
                Picker("Mode", selection: $model.mode) {
                    ForEach(PracticeMode.allCases, id: \.self) { Text($0.shortTitle).tag($0) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }

            HStack(spacing: 16) {
                VolumeSlider(icon: "music.note", label: "Melody volume", value: $model.melodyVolume)
                VolumeSlider(icon: "metronome", label: "Metronome volume", value: $model.clickVolume)
            }
        }
        .padding()
        .background(.bar)
    }

    private var transposeLabel: String {
        model.transpose == 0 ? "" : " · Sa \(Pitch.name(midi: model.saPitch))"
    }
}

private struct TempoButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.body.monospacedDigit())
                .frame(minWidth: 36, minHeight: 32)
        }
        .buttonStyle(.bordered)
        .buttonRepeatBehavior(.enabled)
    }
}

private struct VolumeSlider: View {
    let icon: String
    let label: String
    @Binding var value: Double

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .foregroundStyle(.secondary)
                .frame(width: 20)
            Slider(value: $value, in: 0...1)
                .accessibilityLabel(label)
        }
    }
}

/// Beat dots for the current phrase or response interval, plus the optional
/// note display. Polls the audio clock once per frame while playing; it only
/// reads the playback position and never affects timing.
private struct BeatIndicator: View {
    @Environment(PracticeModel.self) private var model

    var body: some View {
        TimelineView(.animation(paused: !model.isPlaying)) { _ in
            let position = model.isPlaying ? model.position() : nil
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    Text(caption(position))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(position?.segment.kind == .response ? Color.orange : Color.accentColor)
                        .frame(width: 90, alignment: .leading)
                    if let position {
                        HStack(spacing: 6) {
                            ForEach(0..<position.segment.beats, id: \.self) { beat in
                                Circle()
                                    .fill(beat == position.beatInSegment ? Color.accentColor : Color.secondary.opacity(0.3))
                                    .frame(width: 12, height: 12)
                            }
                        }
                    }
                    Spacer()
                }
                if model.notation != .hidden {
                    NoteStrip(position: position)
                }
            }
            .frame(minHeight: 20)
        }
    }

    private func caption(_ position: Loop.Position?) -> String {
        guard let position else { return model.isPlaying ? "…" : "Stopped" }
        let phrase = "\(position.segment.phraseIndex + 1)/\(model.selected.phrases.count)"
        switch position.segment.kind {
        case .play: return "Phrase \(phrase)"
        case .call: return "Listen \(phrase)"
        case .response: return "Your turn"
        }
    }
}

/// The notes of the current phrase, with the current one highlighted.
private struct NoteStrip: View {
    @Environment(PracticeModel.self) private var model
    let position: Loop.Position?

    var body: some View {
        let phraseIndex = position?.segment.phraseIndex ?? 0
        let pitches = model.selected.phrases[phraseIndex].events.compactMap(\.pitch)
        let current = position?.note?.indexInPhrase
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(Array(pitches.enumerated()), id: \.offset) { i, pitch in
                    Text(model.label(for: pitch))
                        .font(.system(.body, design: .rounded).weight(i == current ? .bold : .regular))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(i == current ? Color.accentColor.opacity(0.2) : .clear, in: .capsule)
                }
            }
        }
        .opacity(position?.segment.kind == .response ? 0.5 : 1)
    }
}

extension PracticeMode {
    var title: String {
        switch self {
        case .playAlong: "Play along"
        case .callAndResponse: "Call & response"
        }
    }

    var shortTitle: String {
        switch self {
        case .playAlong: "Along"
        case .callAndResponse: "Echo"
        }
    }
}

#Preview {
    PracticeView()
        .environment(PracticeModel())
}
