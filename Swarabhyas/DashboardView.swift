import Charts
import SwarabhyasCore
import SwiftUI

/// Progress over the tracked sessions: practice time, accuracy, each
/// exercise's fastest clean tempo, recurring trouble spots, and the session
/// list, where a session can be discarded.
struct DashboardView: View {
    @Environment(PracticeModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var period = Period.twoWeeks

    enum Period: Int, CaseIterable, Identifiable {
        case twoWeeks = 14, month = 30, quarter = 90
        var id: Int { rawValue }
        var title: String {
            switch self {
            case .twoWeeks: "2 weeks"
            case .month: "Month"
            case .quarter: "3 months"
            }
        }
    }

    private var log: PracticeLog { model.history.log }

    var body: some View {
        NavigationStack {
            Group {
                if log.records.isEmpty {
                    ContentUnavailableView {
                        Label("No practice tracked yet", systemImage: "chart.bar")
                    } description: {
                        Text("Sessions played with tracking on appear here: practice time, and with an instrument connected, how many notes were right and on time.")
                    }
                } else {
                    content
                }
            }
            .navigationTitle("Progress")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var content: some View {
        let now = Date.now
        let days = log.days(period.rawValue, endingAt: now)
        let start = days.first?.date ?? now
        return List {
            Section {
                HStack(spacing: 0) {
                    StatTile(value: "\(log.streak(at: now))", label: "day streak")
                    Divider()
                    StatTile(value: practiceDuration(log.seconds(since: days.suffix(7).first?.date ?? now)), label: "last 7 days")
                    Divider()
                    StatTile(value: practiceDuration(log.records.reduce(0) { $0 + $1.seconds }), label: "in all")
                }
                .padding(.vertical, 4)
            }

            Section {
                Picker("Period", selection: $period) {
                    ForEach(Period.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                PracticeTimeChart(days: days)
            } header: {
                Text("Practice time")
            }

            Section {
                AccuracyChart(days: days)
            } header: {
                Text("Accuracy")
            } footer: {
                Text("Of the notes scored each day. Scoring needs a MIDI instrument.")
            }

            let exercises = log.exercises()
            Section("Exercises") {
                ForEach(exercises) { ExerciseProgressRow(progress: $0) }
            }

            let trouble = log.troubleSpots(since: start)
            if !trouble.isEmpty {
                Section {
                    ForEach(trouble, id: \.self) { spot in
                        LabeledContent {
                            Text("\(spot.problems) of \(spot.attempts)")
                        } label: {
                            Text("\(model.noteText(spot.from + model.transpose)) → \(model.noteText(spot.to + model.transpose))")
                                .font(.headline)
                        }
                    }
                } header: {
                    Text("Trouble spots")
                } footer: {
                    Text("The moves between notes that most often went wrong in this period: early, late, missed or a wrong note.")
                }
            }

            Section {
                NavigationLink {
                    SessionList()
                } label: {
                    LabeledContent("Sessions", value: "\(log.records.count)")
                }
            } footer: {
                Text("Swipe a session to discard it.")
            }
        }
    }
}

/// "45 min", "2 h 5 min".
func practiceDuration(_ seconds: Double) -> String {
    let minutes = Int((seconds / 60).rounded())
    return minutes < 60 ? "\(minutes) min"
        : minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
}

private func percent(_ fraction: Double) -> String { "\(Int((100 * fraction).rounded()))%" }

private struct StatTile: View {
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(.title2, design: .rounded).weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Minutes per day, one bar each. Touch and drag to read a day's figure.
private struct PracticeTimeChart: View {
    let days: [PracticeLog.Day]
    @State private var selected: Date?

    var body: some View {
        let selectedDay = selected.flatMap { date in
            days.first { Calendar.current.isDate($0.date, inSameDayAs: date) }
        }
        Chart {
            ForEach(days, id: \.date) { day in
                BarMark(x: .value("Day", day.date, unit: .day), y: .value("Minutes", day.seconds / 60))
                    .foregroundStyle(Color.accentColor.opacity(selectedDay == nil || selectedDay == day ? 1 : 0.4))
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4))
            }
            if let selectedDay {
                RuleMark(x: .value("Day", selectedDay.date, unit: .day))
                    .foregroundStyle(.secondary.opacity(0.3))
                    .zIndex(-1)
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        Callout(title: selectedDay.date.formatted(.dateTime.weekday().day().month()),
                                lines: [practiceDuration(selectedDay.seconds)])
                    }
            }
        }
        .chartXSelection(value: $selected)
        .chartXAxis { dayAxis(count: days.count) }
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine().foregroundStyle(.secondary.opacity(0.2))
                AxisValueLabel { if let m = value.as(Double.self) { Text("\(Int(m)) min") } }
            }
        }
        .frame(height: 170)
        .padding(.top, 24)
        .accessibilityLabel("Practice minutes per day")
    }
}

/// Of each day's scored notes, the share that were right and on time.
private struct AccuracyChart: View {
    let days: [PracticeLog.Day]
    @State private var selected: Date?

    /// The first two slots of a colour-blind-safe categorical palette, each
    /// with its own step for dark mode.
    static let rightColor = Color(light: 0x257DE0, dark: 0x338CED)
    static let onTimeColor = Color(light: 0xF47230, dark: 0xE76624)

    var body: some View {
        let scored = days.filter { $0.totals.notes > 0 }
        if scored.isEmpty {
            Text("No notes scored in this period.")
                .foregroundStyle(.secondary)
        } else {
            chart(scored)
        }
    }

    private func chart(_ scored: [PracticeLog.Day]) -> some View {
        let series: [(String, KeyPath<PracticeRecord.Totals, Double?>)] = [
            ("Notes right", \.correctFraction), ("On time", \.onTimeFraction),
        ]
        let selectedDay = selected.flatMap { date in
            scored.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        }
        return Chart {
            ForEach(series, id: \.0) { name, value in
                ForEach(scored, id: \.date) { day in
                    LineMark(x: .value("Day", day.date, unit: .day), y: .value("Share", day.totals[keyPath: value] ?? 0))
                        .foregroundStyle(by: .value("Measure", name))
                        .lineStyle(StrokeStyle(lineWidth: 2))
                    PointMark(x: .value("Day", day.date, unit: .day), y: .value("Share", day.totals[keyPath: value] ?? 0))
                        .foregroundStyle(by: .value("Measure", name))
                        .symbolSize(40)
                }
            }
            if let selectedDay {
                RuleMark(x: .value("Day", selectedDay.date, unit: .day))
                    .foregroundStyle(.secondary.opacity(0.3))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        Callout(title: selectedDay.date.formatted(.dateTime.weekday().day().month()),
                                lines: ["\(percent(selectedDay.totals.correctFraction ?? 0)) right",
                                        "\(percent(selectedDay.totals.onTimeFraction ?? 0)) on time",
                                        "\(selectedDay.totals.notes) notes"])
                    }
            }
        }
        .chartForegroundStyleScale(["Notes right": Self.rightColor, "On time": Self.onTimeColor])
        .chartLegend(position: .bottom, alignment: .leading)
        .chartXSelection(value: $selected)
        .chartXScale(domain: (days.first?.date ?? .now)...(Calendar.current.date(byAdding: .day, value: 1, to: days.last?.date ?? .now) ?? .now))
        .chartXAxis { dayAxis(count: days.count) }
        .chartYScale(domain: 0...1)
        .chartYAxis {
            AxisMarks(values: [0, 0.25, 0.5, 0.75, 1]) { value in
                AxisGridLine().foregroundStyle(.secondary.opacity(0.2))
                AxisValueLabel { if let v = value.as(Double.self) { Text(percent(v)) } }
            }
        }
        .frame(height: 190)
        .padding(.top, 40)
        .accessibilityLabel("Share of notes right and on time per day")
    }
}

/// Date labels spaced for the period shown.
@AxisContentBuilder
private func dayAxis(count: Int) -> some AxisContent {
    AxisMarks(values: .stride(by: .day, count: count <= 14 ? 2 : count <= 30 ? 7 : 14)) { _ in
        AxisTick().foregroundStyle(.secondary.opacity(0.4))
        AxisValueLabel(format: .dateTime.day().month(.abbreviated), centered: true)
    }
}

/// The figures for one touched day, in text colours.
private struct Callout: View {
    let title: String
    let lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption.weight(.semibold))
            ForEach(lines, id: \.self) { Text($0).font(.caption) }
        }
        .padding(6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
    }
}

private struct ExerciseProgressRow: View {
    let progress: PracticeLog.ExerciseProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(progress.title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                if let tempo = progress.bestCleanTempo {
                    Label("\(tempo) BPM", systemImage: "checkmark.seal.fill")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Clean at \(tempo) BPM")
                }
            }
            Text(details)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var details: String {
        var parts = ["\(practiceDuration(progress.seconds))",
                     progress.sessions == 1 ? "1 session" : "\(progress.sessions) sessions",
                     progress.lastPractised.formatted(.relative(presentation: .named))]
        if let latest = progress.latest, let right = latest.correctFraction, let onTime = latest.onTimeFraction,
           let tempo = progress.latestTempo {
            parts.append("last \(percent(right)) right, \(percent(onTime)) on time at \(tempo)")
        }
        return parts.joined(separator: " · ")
    }
}

/// Every tracked session, newest first, grouped by day. Swipe to discard.
private struct SessionList: View {
    @Environment(PracticeModel.self) private var model

    var body: some View {
        let byDay = Dictionary(grouping: model.history.log.records) { Calendar.current.startOfDay(for: $0.start) }
        List {
            ForEach(byDay.keys.sorted(by: >), id: \.self) { day in
                Section(day.formatted(.dateTime.weekday(.wide).day().month(.wide).year())) {
                    ForEach(byDay[day]!.sorted { $0.start > $1.start }) { record in
                        SessionRow(record: record)
                            .swipeActions {
                                Button("Discard", systemImage: "trash", role: .destructive) {
                                    model.history.remove(id: record.id)
                                }
                            }
                    }
                }
            }
        }
        .navigationTitle("Sessions")
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if model.history.log.records.isEmpty {
                ContentUnavailableView("No sessions", systemImage: "clock")
            }
        }
    }
}

private struct SessionRow: View {
    let record: PracticeRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(record.start.formatted(date: .omitted, time: .shortened))
                    .font(.headline.monospacedDigit())
                Spacer()
                Text(practiceDuration(record.seconds))
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(record.parts.enumerated()), id: \.offset) { _, part in
                Text(line(part))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func line(_ part: PracticeRecord.Part) -> String {
        var text = "\(part.title) · \(part.tempo) BPM · \(part.mode.shortTitle)"
        if let score = part.score {
            let totals = PracticeRecord.Totals(notes: score.notes, correctPitch: score.correctPitch, onTime: score.onTime)
            text += " · \(percent(totals.correctFraction ?? 0)) right, \(percent(totals.onTimeFraction ?? 0)) on time"
        }
        return text
    }
}

extension Color {
    /// A colour with its own value in dark mode, both as 0xRRGGBB.
    init(light: UInt32, dark: UInt32) {
        func color(_ hex: UInt32) -> UIColor {
            UIColor(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
        self.init(UIColor { $0.userInterfaceStyle == .dark ? color(dark) : color(light) })
    }
}
