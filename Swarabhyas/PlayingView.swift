import SwarabhyasCore
import SwiftUI

/// Shown while an exercise plays: only the current note, large, and a stop
/// button. The note is the one sounding, or in a response interval the one
/// you should be playing, timed from the audio clock. Response intervals are
/// shown in gold on a darker background.
struct PlayingView: View {
    @Environment(PracticeModel.self) private var model

    var body: some View {
        TimelineView(.animation) { _ in
            let position = model.position()
            let yourTurn = position?.segment.kind == .response
            ZStack {
                (yourTurn ? Color.yourTurnBackground : Color.brandGreen)
                    .ignoresSafeArea()
                if let note = position?.note {
                    NoteName(pitch: note.pitch, notation: model.notation, transpose: model.transpose)
                        .foregroundStyle(yourTurn ? Color.brandGold : Color.brandCream)
                        .scaleEffect(pulse(position))
                }
                VStack {
                    Spacer()
                    Button(action: model.stop) {
                        Image(systemName: "stop.fill")
                            .font(.largeTitle)
                            .frame(width: 88, height: 88)
                            .foregroundStyle(Color.brandGreen)
                            .background(Circle().fill(Color.brandCream))
                    }
                    .accessibilityLabel("Stop")
                    .padding(.bottom, 32)
                }
            }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
    }

    /// A brief swell at each note onset, so that repeated notes are visible.
    private func pulse(_ position: Loop.Position?) -> CGFloat {
        guard let ticks = position?.ticksIntoNote else { return 1 }
        let ms = Double(ticks) * 60_000 / Double(model.tempo * ticksPerBeat)
        return 1 + 0.08 * max(0, 1 - ms / 150)
    }
}

/// A note name for the big display: a sargam syllable with Bhatkhande marks,
/// or a Western letter with its octave number at sounding pitch.
private struct NoteName: View {
    let pitch: Int
    let notation: NotationDisplay
    let transpose: Int

    private let size: CGFloat = 150

    var body: some View {
        switch notation {
        case .sargam: sargam(Pitch.svara(midi: pitch))
        case .western: western(pitch + transpose)
        }
    }

    private func sargam(_ svara: Pitch.Svara) -> some View {
        // Marks above: tivra line, taar dots. Below: komal line, mandra dots.
        // Their rows always take space so the syllable doesn't move.
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                if svara.isTivra { Capsule().frame(width: 8, height: 36) }
                ForEach(0..<max(svara.octave, 0), id: \.self) { _ in Circle().frame(width: 18, height: 18) }
            }
            .frame(height: 36, alignment: .bottom)
            Text(svara.syllable)
                .font(.system(size: size, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            VStack(spacing: 10) {
                if svara.isKomal { Capsule().frame(width: 180, height: 8) }
                HStack(spacing: 10) {
                    ForEach(0..<max(-svara.octave, 0), id: \.self) { _ in Circle().frame(width: 18, height: 18) }
                }
            }
            .frame(height: 36, alignment: .top)
        }
        .accessibilityElement()
        .accessibilityLabel(spoken(svara))
    }

    private func western(_ midi: Int) -> some View {
        let names = ["C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "G♯", "A", "B♭", "B"]
        let octave = Int((Double(midi) / 12).rounded(.down)) - 1
        return HStack(alignment: .lastTextBaseline, spacing: 4) {
            Text(names[((midi % 12) + 12) % 12])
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
