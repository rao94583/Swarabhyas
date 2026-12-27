import SwarabhyasCore
import SwiftUI

/// How a scored session went, shown after stopping.
struct SummaryView: View {
    @Environment(PracticeModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let summary: SessionSummary
    /// Whether the session is in the progress history: set when it stopped,
    /// changed by the buttons below.
    @State private var saved: Bool?

    private var stats: SessionStats { summary.stats }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Notes right", value: percent(stats.correctPitch))
                    LabeledContent("On time", value: percent(stats.onTime))
                    if let entry = stats.meanEntryMs {
                        // Timing is relative to each answer's start, so its mean is about zero.
                        LabeledContent("Average entry", value: timing(entry))
                    } else if let mean = stats.meanTimingMs {
                        LabeledContent("Average timing", value: timing(mean))
                    }
                    if let spread = stats.timingSpreadMs {
                        LabeledContent("Consistency", value: "± \(Int(spread.rounded())) ms")
                    }
                    if stats.extraNotes > 0 {
                        LabeledContent("Extra notes", value: "\(stats.extraNotes)")
                    }
                } header: {
                    Text("\(summary.tempo) BPM · \(summary.mode.title) · \(duration) · \(stats.notes) notes")
                }

                if let offset = stats.consistentPitchOffset {
                    Section {
                        Label(pitchOffsetAdvice(offset), systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }

                let trouble = stats.troubleSpots()
                if !trouble.isEmpty {
                    Section("Trouble spots") {
                        ForEach(trouble, id: \.0) { transition, counts in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(model.noteText(transition.from)) → \(model.noteText(transition.to))")
                                    .font(.headline)
                                Text(describe(counts))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                if stats.readyForFasterTempo, summary.tempo + 5 <= PracticeModel.tempoRange.upperBound {
                    Section {
                        Button("Try \(summary.tempo + 5) BPM") {
                            model.tempo = summary.tempo + 5
                            dismiss()
                            model.play()
                        }
                    } footer: {
                        Text("Clean enough to go a little faster.")
                    }
                }

                progressSection
            }
            .navigationTitle(summary.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    /// Keep the session in the progress history, or leave it out.
    private var progressSection: some View {
        let isSaved = saved ?? summary.tracked
        return Section {
            if isSaved {
                Button("Discard this session", systemImage: "trash", role: .destructive) {
                    model.history.remove(id: summary.record.id)
                    saved = false
                }
            } else {
                Button("Add to progress", systemImage: "chart.line.uptrend.xyaxis") {
                    model.history.add(summary.record)
                    saved = true
                }
            }
        } footer: {
            let length = summary.record.parts.count > 1
                ? "The session lasted \(minutes(summary.record.seconds)), over \(summary.record.parts.count) exercises or tempos. "
                : ""
            Text(length + (isSaved
                ? "Saved to your progress."
                : saved == false ? "Discarded: not counted in your progress." : "Not tracked: not counted in your progress."))
        }
    }

    private func minutes(_ seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        return minutes < 1 ? "under a minute" : "\(minutes) min"
    }

    private func pitchOffsetAdvice(_ semitones: Int) -> String {
        let size = abs(semitones) % 12 == 0
            ? (abs(semitones) == 12 ? "an octave" : "\(abs(semitones) / 12) octaves")
            : "\(abs(semitones)) semitones"
        return "Most notes arrived \(size) \(semitones > 0 ? "higher" : "lower") than expected. "
            + "Check the instrument's octave and transpose settings, or the app's transposition."
    }

    private func percent(_ count: Int) -> String {
        "\(Int((100 * Double(count) / Double(max(stats.notes, 1))).rounded()))%"
    }

    private func timing(_ ms: Double) -> String {
        let rounded = Int(ms.rounded())
        return rounded == 0 ? "exactly on the beat" : "\(abs(rounded)) ms \(rounded < 0 ? "early" : "late")"
    }

    private var duration: String { minutes(summary.duration) }

    private func describe(_ counts: SessionStats.TransitionStats) -> String {
        var parts: [String] = []
        if counts.late > 0 { parts.append("late \(counts.late)") }
        if counts.early > 0 { parts.append("early \(counts.early)") }
        if counts.missed > 0 { parts.append("missed \(counts.missed)") }
        for (played, n) in counts.wrong.sorted(by: { $0.value > $1.value }) {
            parts.append("played \(model.noteText(played)) \(n)×")
        }
        return parts.joined(separator: ", ") + " of \(counts.attempts)"
    }
}
