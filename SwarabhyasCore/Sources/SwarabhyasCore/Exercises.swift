// The built-in exercises. Edit freely: each string is one phrase of note names
// (C4 = Sa, C5 = upper Sa, "-" = rest), two notes per beat unless
// `notesPerBeat` says otherwise. Every phrase must last a whole number of
// beats; the unit tests check this. Keep `id`s stable, since the app saves
// the selected one.

extension Exercise {
    public static let builtIn: [Exercise] = [
        make(id: "scale", title: "Ascending/descending scale",
             summary: "Up and down one octave",
             phrases: ["C4 D4 E4 F4 G4 A4 B4 C5",
                       "C5 B4 A4 G4 F4 E4 D4 C4"]),
        // Triplets: each group of three fills one beat.
        make(id: "groups-of-three", title: "Groups of three",
             summary: "Overlapping three-note steps, in triplets",
             notesPerBeat: 3,
             phrases: ["C4 D4 E4 D4 E4 F4 E4 F4 G4 F4 G4 A4",
                       "G4 A4 B4 A4 B4 C5",
                       "C5 B4 A4 B4 A4 G4 A4 G4 F4 G4 F4 E4",
                       "F4 E4 D4 E4 D4 C4"]),
        make(id: "skipping-notes", title: "Skipping notes",
             summary: "Thirds up and down",
             phrases: ["C4 E4 D4 F4 E4 G4 F4 A4",
                       "G4 B4 A4 C5 C5 A4 B4 G4",
                       "A4 F4 G4 E4 F4 D4 E4 C4"]),
        make(id: "changing-direction", title: "Changing direction",
             summary: "Turn back after every third note",
             phrases: ["C4 D4 E4 D4 D4 E4 F4 E4",
                       "E4 F4 G4 F4 F4 G4 A4 G4",
                       "G4 A4 B4 A4 A4 B4 C5 B4"]),
        make(id: "chromatic", title: "Chromatic transitions",
             summary: "Half steps and awkward leaps",
             phrases: ["F4 F#4 F4 F#4",
                       "G4 G#4 G4 G#4",
                       "A4 Bb4 A4 Bb4",
                       "B4 C5 B4 C5",
                       "C4 Eb4 C4 Eb4",
                       "E4 G#4 E4 G#4"]),
    ]

    private static func make(id: String, title: String, summary: String,
                             notesPerBeat: Int = 2, phrases: [String]) -> Exercise {
        do {
            return try Exercise(id: id, title: title, summary: summary,
                                notesPerBeat: notesPerBeat, phrases: phrases)
        } catch {
            fatalError("Invalid built-in exercise \(id): \(error)")
        }
    }
}
