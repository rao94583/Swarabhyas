# Swarabhyas — iOS application specification

## Name and visual identity
- App display name, Xcode project, repository and Swift module: `Swarabhyas`.
- Devanagari name: स्वराभ्यास (practice of musical notes).
- Tagline: Listen. Repeat. Master.
- Subtitle: Melodic practice by ear.
- App icon: use the supplied `AppIcon.png` (1024 × 1024, opaque RGB) in the Xcode AppIcon asset catalog. `AppIcon.svg` is the editable vector master. The icon depicts a cream waveform surrounded by two gold repeat arrows on a deep green background. Do not pre-round the corners; iOS applies its own mask.
- Brand palette: deep green `#214C45`, gold `#E9CF94`, cream `#F6E7C8`. Use system-adaptive colors for the main UI and maintain accessible contrast.
- The app is initially optimized for Brisa practice but its name and design are instrument-independent.

![Swarabhyas app icon](Design/AppIcon.png)

## Purpose
Build a native iPhone app for practicing Roland Aerophone Brisa finger transitions, melodic fluency and rhythmic accuracy. The musician plays Indian film tunes by ear and cannot sight-read music. Audio, not notation, is the primary teaching interface. The app must allow selecting an exercise with minimal interaction and repeating it indefinitely without a timing discontinuity.

## Development environment
Swift, SwiftUI, AVFoundation/AVAudioEngine, Xcode and a physical iPhone. The owner has an Apple Developer account and uses VS Code with Codex. Use Xcode for signing, device deployment and audio testing. Proposed deployment target: iOS 17 or later; confirm with owner. No backend, network, subscription, or bundled WAV library required. Keep dependencies minimal.

## MVP user experience
- Main screen: list of named exercises, with selected exercise clearly indicated. Tapping a row starts it (or switches to it); prominent stop/play control.
- Tempo: 30–180 BPM, default 60, adjustable in 1 or 5 BPM increments; convenient 60/90/120 presets.
- Mode: Play Along or Call and Response. In the latter, play a short phrase, then leave an equal-duration response interval with metronome continuing. Repeat indefinitely.
- Independent melody and metronome volume controls. Default melody should be clear, simple synthesized tone with gentle attack/release; clicks distinct from melody.
- Transpose by semitones and octave; default concert C4 (Sa), A4=440 Hz. Brisa must be set to matching sounding pitch.
- Display current exercise, BPM, mode and optionally beat/response indicator. No sheet music required. Optional note-name or sargam display, hidden by default.
- Persist last selected exercise, tempo, mode, transposition and volumes locally.
- Keep screen usable during practice; support screen-lock/background playback, interruptions and route changes. Use audio playback session and background audio capability appropriately; no microphone permission needed.

## Musical content
Use MIDI pitches (C4=60), with explicit durations in beats. Initial exercises use two notes per beat, except Groups of three, which uses triplets; each phrase has a whole number of beats. The following are proposed original practice patterns, not transcriptions of film songs. C5 is the upper C. Repeat pairs or short phrases; for longer patterns split into manageable phrases in echo mode. Ensure no unintentional pauses between phrases in play-along mode.

| Exercise | Phrases (note names; semicolon separates phrases) |
|---|---|
| Ascending/descending scale | C4 D4 E4 F4 G4 A4 B4 C5; C5 B4 A4 G4 F4 E4 D4 C4 |
| Groups of three (triplets, three notes per beat) | C4 D4 E4 D4 E4 F4 E4 F4 G4 F4 G4 A4; G4 A4 B4 A4 B4 C5; C5 B4 A4 B4 A4 G4 A4 G4 F4 G4 F4 E4; F4 E4 D4 E4 D4 C4 |
| Skipping notes | C4 E4 D4 F4 E4 G4 F4 A4; G4 B4 A4 C5 C5 A4 B4 G4; A4 F4 G4 E4 F4 D4 E4 C4 |
| Changing direction | C4 D4 E4 D4 D4 E4 F4 E4; E4 F4 G4 F4 F4 G4 A4 G4; G4 A4 B4 A4 A4 B4 C5 B4 |
| Chromatic transitions | F4 F#4 F4 F#4; G4 G#4 G4 G#4; A4 Bb4 A4 Bb4; B4 C5 B4 C5; C4 Eb4 C4 Eb4; E4 G#4 E4 G#4 |

The patterns above are starter content; not necessarily identical to previously generated WAV files. Make exercise definitions data-driven and editable in source. Future scale variants: Bilawal (major), Kafi (Dorian), Bhairavi (Phrygian), Kalyan (Lydian), understood as scale drills rather than full raga grammar.

## Audio architecture
- Separate exercise model, deterministic audio renderer, playback controller and SwiftUI view model.
- Model: stable ID, title, description, phrases, note events (MIDI pitch or rest, duration in beats), notes-per-beat/default tempo. Support rational beat durations or integer ticks (e.g. 480 PPQ) for future syncopation.
- Render one complete loop to AVAudioPCMBuffer at the active engine format/sample rate; use AVAudioPlayerNode.scheduleBuffer with .loops. Render off the main thread. Use separate melody/click buffers or pre-mixed audio; if separate, synchronize starts at a shared audio time and identical frame counts. Prefer independent mixer gain without re-rendering for volume changes.
- Derive event boundaries from absolute beat positions rounded to sample frames, not accumulated rounded durations. At arbitrary BPM, total loop length must be rounded to nearest sample; this introduces at most half a sample of period error per loop. No extra count-in or trailing padding. Beat clicks continue during echo intervals, unless relative timing is on. Apply short envelopes to avoid clicks at note boundaries and ensure buffer edges are quiet for melody. Metronome starts at beat zero, with optional accent every four beats where appropriate.
- On tempo/mode/exercise changes, MVP may stop and restart at beat zero (explicitly acceptable); later implement boundary-aligned switching. Avoid stale asynchronous renders and overlapping playback. Handle audio session interruptions and sample-rate changes by rebuilding as needed.
- Frequency = 440 * 2^((MIDI-69)/12). Use sine plus optional low-level harmonics, normalize with headroom. No copyrighted melodies or external audio required.
- Visual beat indication should derive from audio playback position, not drive audio scheduling. Avoid timers for actual note onset.

## Verification / acceptance
1. Build and run on simulator and physical iPhone; verify signing locally.
2. Every exercise plays in both modes and repeats until stopped. Switching exercise is one tap.
3. Unit-test MIDI frequency, phrase durations, echo silence in melody channel, click placement, loop frame counts at 60/90/120 and arbitrary BPM (e.g. 73), and transposition.
4. Listen for loop-boundary gaps or unwanted clicks over many repeats; verify timing using rendered PCM and, where feasible, device audio capture. Test speaker and Bluetooth separately (Bluetooth latency is expected).
5. Verify volume changes, interruption handling, background/lock-screen playback, and persistence on device. Do not claim physical-device verification unless performed.
6. App functions offline and requires no account or microphone access.

## Performance scoring (requested by owner)
Score the player's notes received as MIDI from a Bluetooth instrument (Brisa sends MIDI at sounding pitch while playing its own sound; tongued repeats each send a note-on). No microphone. Score response intervals in echo mode and every phrase in play-along. Per note: on time (within 40 ms or a quarter of the note, whichever is smaller), early, late, wrong note, missed; plus extra notes. While playing, show a strip of the last scored phrase: one mark per note, color for the outcome and horizontal offset for the timing error, with the expected note named below it in the chosen notation. After stopping, show a session summary: notes right, on time, mean timing and consistency, worst transitions, and a faster-tempo suggestion after a clean session. Correct for a fixed input delay (default 15 ms, adjustable); a play-along calibration was tried and dropped because it measured the player's timing, not the link. Optionally measure the delay with the microphone: record the instrument's speaker while the player plays separated notes, detect sound onsets, and take the median of MIDI time minus onset. Microphone permission is requested only for this measurement. Optionally (relative timing, requested by owner) score echo responses for self-consistency instead: no clicks during the response; the answer starts with the first note after the call (up to half a note early) and ends when its last note is due, after a pause longer than any in the phrase, or at the next call; notes are timed after removing the answer's median offset from the beat, which the strip and summary report separately. Keep the scoring independent of the note source so a microphone pitch tracker can feed it later.

## Raga paltas (requested by owner)
Exercise sets per raga (Bilawal, Yaman, Kafi, Bhairav, Bhairavi, Khamaj, Bhupali, Shivranjani, Malkauns, Puriya Dhanashree), chosen with a picker, each with its pakad (common forms in even rhythm, editable in sargam notation) and generated paltas: aaroh/avroh, pairs, threes (triplets), fours, skips, turning back, repeated notes. Range from mandra Pa to taar Sa, limited by the instrument's lowest note (Brisa: C4). The original exercises remain as a "starter" set. Vakra ragas (e.g. Desh, Bihag) need explicit aaroh/avroh phrases and are left for later.

## Instrument sounds (requested by owner)
Melody sound selectable: synthesized tone, or flute, shakuhachi, pan flute, clarinet, shehnai, reed organ, sitar from a bundled subset of the MIT-licensed FluidR3 GM SoundFont, rendered offline with AVAudioUnitSampler into the looped buffer so timing stays sample-accurate. (GarageBand's instruments are not available to other apps.)

## Progress tracking (requested by owner)
A dashboard of tracked sessions: practice time per day, accuracy (notes right and on time) per day, per-exercise time and fastest clean tempo, recurring trouble spots, and the session list. Tracking is a switch on the main and playing screens, so a session can be played without being tracked. A session can be discarded from its summary or from the session list, which removes it from every statistic. Stored locally as JSON; no account or network.

## Visual metronome (requested by owner)
Optional, off by default: a dot that pulses on each beat, or the note itself pulsing on the beat. Accented like the clicks, silent where the clicks are, timed from the audio position.

## Later enhancements (not MVP blockers)
Custom exercise editor using note names or sargam; scale variants; automatic tempo ramp at loop boundaries; configurable phrase length, rhythmic subdivisions and syncopation; optional lock-screen media controls; export/import exercise JSON. Scoring beyond the section above (e.g. microphone input) awaits owner request.

## Implementation sequence
Create minimal Xcode SwiftUI project and tests; implement model and pure PCM renderer first; test timing; connect AVAudioEngine and audio session; build exercise list and controls; add persistence and background handling; verify on device. Keep README with build/signing instructions. Ask owner before major scope changes. Initial UI style, deployment target, tempo bounds and phrase grouping are proposed defaults, not fixed owner requirements.
