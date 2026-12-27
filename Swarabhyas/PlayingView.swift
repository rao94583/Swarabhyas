import SwarabhyasCore
import SwiftUI

/// Shown while an exercise plays: only the current note, large, and a stop
/// button. The note is the one sounding, or in a response interval the one
/// you should be playing, timed from the audio clock. Response intervals are
/// shown in gold on a darker background. With an iPhone Duo open, the note
/// is above the fold, larger, and the scoring and buttons are below it.
struct PlayingView: View {
    @Environment(PracticeModel.self) private var model

    var body: some View {
        FoldReader { fold in
            TimelineView(.animation) { _ in
                let position = model.position()
                let yourTurn = position?.segment.kind == .response
                let beat = beat(position)
                let color = yourTurn ? Color.brandGold : Color.brandCream
                ZStack {
                    (yourTurn ? Color.yourTurnBackground : Color.brandGreen)
                        .ignoresSafeArea()
                    if let fold {
                        // The dot goes below the fold, where there's room.
                        FoldPanes(fold: fold) {
                            note(position, yourTurn: yourTurn, beat: beat, size: 210)
                        } bottom: {
                            controls(stripScale: 1.6) {
                                if model.visualMetronome == .dot { BeatDot(beat: beat, color: color, size: 40) }
                            }
                        }
                    } else {
                        ZStack {
                            note(position, yourTurn: yourTurn, beat: beat, size: 150)
                            if model.visualMetronome == .dot {
                                BeatDot(beat: beat, color: color, size: 30).offset(y: 160)
                            }
                        }
                        controls(stripScale: 1) { EmptyView() }
                    }
                }
            }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
    }

    @ViewBuilder
    private func note(_ position: Loop.Position?, yourTurn: Bool, beat: Beat, size: CGFloat) -> some View {
        if let note = position?.note {
            NoteName(pitch: note.pitch, notation: model.notation, transpose: model.transpose, size: size)
                .foregroundStyle(yourTurn ? Color.brandGold : Color.brandCream)
                .scaleEffect(model.visualMetronome == .note ? max(pulse(position), beat.noteScale) : pulse(position))
        }
    }

    /// The scoring strip at the top, the buttons at the bottom, and
    /// optionally something between them.
    private func controls(stripScale: CGFloat, @ViewBuilder middle: () -> some View) -> some View {
        VStack {
            if model.midi.isConnected {
                ResultStrip(result: model.lastResult, name: model.noteText, scale: stripScale)
                    .padding(.top, 24)
            }
            Spacer()
            middle()
            Spacer()
            TrackingChip()
                .padding(.bottom, 12)
            HStack(spacing: 48) {
                Button(action: model.restart) {
                    Image(systemName: "backward.end.fill")
                        .font(.largeTitle)
                        .frame(width: 88, height: 88)
                        .foregroundStyle(Color.brandCream)
                        .overlay(Circle().strokeBorder(Color.brandCream, lineWidth: 3))
                }
                .accessibilityLabel("Restart")
                Button(action: model.stop) {
                    Image(systemName: "stop.fill")
                        .font(.largeTitle)
                        .frame(width: 88, height: 88)
                        .foregroundStyle(Color.brandGreen)
                        .background(Circle().fill(Color.brandCream))
                }
                .accessibilityLabel("Stop")
            }
            .padding(.bottom, 32)
        }
    }

    /// Where the visual metronome is in the beat. It rests where the clicks
    /// do, in the answers of relative-timing echo mode.
    private func beat(_ position: Loop.Position?) -> Beat {
        guard let position, model.visualMetronome != .off,
              !(model.relativeEcho && position.segment.kind == .response)
        else { return Beat(strength: 0, accent: false) }
        let ticks = (position.tick - position.segment.startTick) % ticksPerBeat
        let beatMs = 60_000 / Double(model.tempo)
        let ms = Double(ticks) * beatMs / Double(ticksPerBeat)
        // A quick flash that has faded well before the next beat.
        let fade = min(220, 0.6 * beatMs)
        return Beat(strength: max(0, 1 - ms / fade), accent: position.beatInSegment == 0)
    }

    /// A brief swell at each note onset, so that repeated notes are visible.
    private func pulse(_ position: Loop.Position?) -> CGFloat {
        guard let ticks = position?.ticksIntoNote else { return 1 }
        let ms = Double(ticks) * 60_000 / Double(model.tempo * ticksPerBeat)
        return 1 + 0.08 * max(0, 1 - ms / 150)
    }
}

/// The visual metronome's state: 1 on the beat, fading to 0 after it.
/// Accented on the first beat of each phrase and response, like the clicks.
private struct Beat {
    var strength: Double
    var accent: Bool

    /// The note's size in the pulsing-note metronome: a bigger swell than
    /// at a note onset, so that the beat stands out.
    var noteScale: CGFloat { 1 + (accent ? 0.22 : 0.15) * strength }
}

/// The pulsing-dot visual metronome.
private struct BeatDot: View {
    let beat: Beat
    let color: Color
    let size: CGFloat

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .scaleEffect(1 + (beat.accent ? 0.7 : 0.45) * beat.strength)
            .opacity(0.25 + 0.75 * beat.strength)
            .accessibilityHidden(true)
    }
}

/// Shows whether this session will count towards progress, and switches it.
private struct TrackingChip: View {
    @Environment(PracticeModel.self) private var model

    var body: some View {
        Button {
            model.trackProgress.toggle()
        } label: {
            Label(model.trackProgress ? "Tracking" : "Not tracking",
                  systemImage: model.trackProgress ? "chart.line.uptrend.xyaxis" : "chart.line.flattrend.xyaxis")
                .font(.footnote.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .foregroundStyle(Color.brandCream.opacity(model.trackProgress ? 0.9 : 0.55))
                .overlay(Capsule().strokeBorder(Color.brandCream.opacity(model.trackProgress ? 0.6 : 0.3)))
        }
        .accessibilityLabel("Track progress")
        .accessibilityValue(model.trackProgress ? "On" : "Off")
    }
}

/// How the last scored phrase went, one mark per note. Each mark sits on a
/// tick at the exact time and moves left (early) or right (late) by the size
/// of the error; the shaded band around the tick is what counts as on time.
/// Green: on time. Orange: right note, early or late. Red: wrong note
/// (filled) or missed (hollow). The expected note is written under each mark.
/// With relative timing the ticks are where the notes belong given when the
/// answer started, and a line below says how early or late that was.
private struct ResultStrip: View {
    let result: SegmentResult?
    /// A sounding pitch in the chosen notation.
    let name: (Int) -> String
    /// Enlarges the whole strip where there's room.
    let scale: CGFloat

    private var mark: CGFloat { 12 * scale }

    /// Wide enough to show the timing error, narrow enough for 12 notes.
    private var cell: CGFloat { scale * min(36, 340 / CGFloat(max(result?.notes.count ?? 1, 1))) }

    var body: some View {
        VStack(spacing: 2) {
            marks
            if let offset = result?.entryOffsetMs {
                Text(entry(offset))
                    .font(.system(size: 12 * scale))
                    .foregroundStyle(Color.brandCream.opacity(0.7))
            }
        }
    }

    private var marks: some View {
        HStack(alignment: .top, spacing: 2 * scale) {
            ForEach(Array((result?.notes ?? []).enumerated()), id: \.offset) { _, note in
                noteCell(note)
            }
            if let extras = result?.extraNotes, extras > 0 {
                Text("+\(extras)")
                    .font(.system(size: 12 * scale, weight: .bold))
                    .foregroundStyle(.red)
                    .frame(height: mark + 10 * scale)
                    .padding(.leading, 4 * scale)
                    .accessibilityLabel("\(extras) extra notes")
            }
        }
        .frame(height: 44 * scale, alignment: .top)
        .animation(.easeOut(duration: 0.2), value: result)
    }

    private func entry(_ ms: Double) -> String {
        let rounded = Int(ms.rounded())
        return rounded == 0 ? "Came in on the beat" : "Came in \(abs(rounded)) ms \(rounded < 0 ? "early" : "late")"
    }

    private func noteCell(_ note: NoteResult) -> some View {
        // Full deflection at three times the tolerance.
        let range = 3 * note.toleranceMs
        let half = cell / 2 - mark / 2
        let x = note.timingErrorMs.map { CGFloat(max(-1, min(1, $0 / range))) * half } ?? 0
        return VStack(spacing: 4 * scale) {
            ZStack {
                Capsule()
                    .fill(Color.brandCream.opacity(0.12))
                    .frame(width: half * 2 / 3 + mark, height: mark + 6 * scale)
                Rectangle()
                    .fill(Color.brandCream.opacity(0.35))
                    .frame(width: 1, height: mark + 10 * scale)
                switch note.outcome {
                case .missed:
                    Circle().strokeBorder(.red, lineWidth: 2 * scale).frame(width: mark, height: mark)
                case .wrongNote:
                    Circle().fill(.red).frame(width: mark, height: mark).offset(x: x)
                case .early, .late:
                    Circle().fill(.orange).frame(width: mark, height: mark).offset(x: x)
                case .onTime:
                    Circle().fill(.green).frame(width: mark, height: mark).offset(x: x)
                }
            }
            Text(name(note.expected))
                .font(.system(size: 13 * scale, weight: .medium, design: .rounded))
                .foregroundStyle(Color.brandCream.opacity(0.8))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(width: cell)
    }
}

/// A note name for the big display: a sargam syllable with Bhatkhande marks,
/// or a Western letter with its octave number at sounding pitch.
private struct NoteName: View {
    let pitch: Int
    let notation: NotationDisplay
    let transpose: Int
    /// The syllable's point size; the octave and komal/tivra marks scale with it.
    let size: CGFloat

    private var unit: CGFloat { size / 150 }

    var body: some View {
        switch notation {
        case .sargam: sargam(Pitch.svara(midi: pitch))
        case .western: western(pitch + transpose)
        }
    }

    private func sargam(_ svara: Pitch.Svara) -> some View {
        // Marks above: tivra line, taar dots. Below: komal line, mandra dots.
        // Their rows always take space so the syllable doesn't move.
        VStack(spacing: 6 * unit) {
            HStack(spacing: 10 * unit) {
                if svara.isTivra { Capsule().frame(width: 8 * unit, height: 36 * unit) }
                ForEach(0..<max(svara.octave, 0), id: \.self) { _ in Circle().frame(width: 18 * unit, height: 18 * unit) }
            }
            .frame(height: 36 * unit, alignment: .bottom)
            Text(svara.devanagari)
                .font(.system(size: size, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            VStack(spacing: 10 * unit) {
                if svara.isKomal { Capsule().frame(width: 180 * unit, height: 8 * unit) }
                HStack(spacing: 10 * unit) {
                    ForEach(0..<max(-svara.octave, 0), id: \.self) { _ in Circle().frame(width: 18 * unit, height: 18 * unit) }
                }
            }
            .frame(height: 36 * unit, alignment: .top)
        }
        .accessibilityElement()
        .accessibilityLabel(spoken(svara))
    }

    private func western(_ midi: Int) -> some View {
        let (name, octave) = Notation.western(midi)
        return HStack(alignment: .lastTextBaseline, spacing: 4) {
            Text(name)
                .font(.system(size: size, weight: .semibold, design: .rounded))
            Text("\(octave)")
                .font(.system(size: size * 0.4, weight: .medium, design: .rounded))
                .opacity(0.7)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
    }

    private func spoken(_ svara: Pitch.Svara) -> String {
        [svara.isKomal ? "komal" : nil, svara.isTivra ? "tivra" : nil, svara.syllable,
         svara.octave > 0 ? "taar" : svara.octave < 0 ? "mandra" : nil]
            .compactMap { $0 }.joined(separator: " ")
    }
}

// .brandGreen, .brandGold and .brandCream are generated from Assets.xcassets.
extension Color {
    /// A darker shade of the brand green, for response intervals.
    static let yourTurnBackground = Color(red: 0x12 / 255, green: 0x2B / 255, blue: 0x27 / 255)
}
