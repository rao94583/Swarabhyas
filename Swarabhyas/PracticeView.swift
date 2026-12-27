import SwarabhyasCore
import SwiftUI

/// The main screen: the exercise list, with the transport and the most-used
/// controls pinned below it, or with an iPhone Duo open, below the fold.
struct PracticeView: View {
    @Environment(PracticeModel.self) private var model
    @State private var showingBluetooth = false

    var body: some View {
        if model.isPlaying {
            PlayingView()
        } else {
            FoldReader { fold in
                if let fold {
                    FoldPanes(fold: fold) {
                        exerciseList(compact: true)
                    } bottom: {
                        ControlPanel(compact: false)
                            .frame(maxHeight: .infinity)
                            .background(.bar)
                    }
                } else {
                    // Short screens, such as the closed iPhone Duo's, get a
                    // small title and tighter controls to leave room for the list.
                    GeometryReader { geometry in
                        let compact = geometry.size.height < 700
                        exerciseList(compact: compact)
                            .safeAreaInset(edge: .bottom, spacing: 0) {
                                ControlPanel(compact: compact)
                                    .background(.bar)
                            }
                    }
                }
            }
        }
    }

    private func exerciseList(compact: Bool) -> some View {
        @Bindable var model = model
        return NavigationStack {
            List {
                Section {
                    ForEach(model.exercises) { exercise in
                        ExerciseRow(exercise: exercise, summary: model.summary(of: exercise),
                                    isSelected: exercise.id == model.selectedID,
                                    isPlaying: model.isPlaying && exercise.id == model.selectedID)
                            .contentShape(Rectangle())
                            .onTapGesture { model.tap(exercise) }
                    }
                } header: {
                    RagaPicker()
                }
            }
            .listStyle(.plain)
            .navigationTitle("Swarabhyas")
            .navigationBarTitleDisplayMode(compact ? .inline : .automatic)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showingBluetooth = true
                    } label: {
                        // A green dot shows that an instrument is connected.
                        Image(systemName: "pianokeys")
                            .overlay(alignment: .topTrailing) {
                                if model.midi.isConnected {
                                    Circle().fill(.green).frame(width: 8, height: 8).offset(x: 5, y: -5)
                                }
                            }
                    }
                    .accessibilityLabel(model.midi.sourceNames.first.map { "Instrument: \($0)" } ?? "Connect instrument")
                    .accessibilityHint("Connect a Bluetooth MIDI instrument to score your playing")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Progress", systemImage: "chart.bar.xaxis") { model.showingDashboard = true }
                    Button("Settings", systemImage: "slider.horizontal.3") { model.showingSettings = true }
                }
            }
            .sheet(isPresented: $showingBluetooth) {
                BluetoothMIDIPanel()
            }
            .sheet(item: $model.summary) { summary in
                SummaryView(summary: summary)
            }
            .sheet(isPresented: $model.showingDashboard) {
                DashboardView()
            }
            .sheet(isPresented: $model.showingSettings) {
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

/// Chooses the exercise set: a raga's paltas, or the starter exercises.
private struct RagaPicker: View {
    @Environment(PracticeModel.self) private var model

    var body: some View {
        @Bindable var model = model
        HStack(alignment: .firstTextBaseline) {
            Picker("Raga", selection: $model.ragaID) {
                Text("Starter exercises").tag(PracticeModel.starterID)
                Divider()
                ForEach(Raga.all) { raga in Text(raga.name).tag(raga.id) }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .font(.headline)
            .fixedSize()
            Spacer()
            if let raga = model.raga {
                Text(model.svaraLine(raga))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .textCase(nil)
    }
}

private struct ExerciseRow: View {
    let exercise: Exercise
    let summary: String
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
                Text("\(summary) · \(exercise.phrases.count) phrases")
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
    let compact: Bool

    var body: some View {
        @Bindable var model = model
        VStack(spacing: compact ? 8 : 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.selectedTitle)
                        .font(.headline)
                        .lineLimit(1)
                    Text("\(model.tempo) BPM · \(model.mode.title)\(transposeLabel)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                TrackingToggle(compact: compact)
                Button(action: model.togglePlay) {
                    Image(systemName: model.isPlaying ? "stop.fill" : "play.fill")
                        .font(.title)
                        .frame(width: 64, height: 64)
                        .background(Circle().fill(Color.accentColor))
                        .foregroundStyle(Color(.systemBackground))
                }
                .accessibilityLabel(model.isPlaying ? "Stop" : "Play")
            }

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

            // Short screens leave the volumes to Settings.
            if !compact {
                HStack(spacing: 16) {
                    VolumeSlider(icon: "music.note", label: "Melody volume", value: $model.melodyVolume)
                    VolumeSlider(icon: "metronome", label: "Metronome volume", value: $model.clickVolume)
                }
            }
        }
        .padding(compact ? 12 : 16)
    }

    private var transposeLabel: String {
        model.transpose == 0 ? "" : " · Sa \(Pitch.name(midi: model.saPitch))"
    }
}

/// Whether the next session counts towards progress. Off is for just
/// messing around.
struct TrackingToggle: View {
    @Environment(PracticeModel.self) private var model
    let compact: Bool

    var body: some View {
        Button {
            model.trackProgress.toggle()
        } label: {
            VStack(spacing: 2) {
                Image(systemName: model.trackProgress ? "chart.line.uptrend.xyaxis" : "chart.line.flattrend.xyaxis")
                    .font(.title3)
                Text(model.trackProgress ? "Tracking" : "Not tracking")
                    .font(.caption2)
                    .fixedSize()
            }
            .frame(minWidth: 64, minHeight: compact ? 44 : 52)
        }
        .buttonStyle(.bordered)
        .tint(model.trackProgress ? .accentColor : .secondary)
        .accessibilityLabel("Track progress")
        .accessibilityValue(model.trackProgress ? "On" : "Off")
        .accessibilityHint("Whether this session counts in the progress dashboard")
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
