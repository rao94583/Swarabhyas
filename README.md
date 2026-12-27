# Swarabhyas — स्वराभ्यास

*Listen. Repeat. Master.* Melodic practice by ear.

A native iPhone app for practicing finger transitions, melodic fluency and
rhythmic accuracy on a wind instrument (initially the Roland Aerophone
Brisa). Pick an exercise and it loops indefinitely with a metronome, either
continuously (**play along**) or phrase by phrase with an equally long gap
for you to echo it (**call and response**). Audio is the interface; there is
no notation to read. Offline, no account, no microphone. See
[SPEC.md](SPEC.md) for the full specification.

**Demo video (85 s, captioned):**
[Swarabhyas-demo.mp4](https://github.com/rao94583/Swarabhyas/releases/download/v0.2/Swarabhyas-demo.mp4),
from the [v0.2 release](https://github.com/rao94583/Swarabhyas/releases/tag/v0.2).

Swift 6, SwiftUI, AVAudioEngine; iOS 17 or later; no third-party
dependencies.

```sh
make test                      # core unit tests on the Mac, ~15 s
make sim                       # build and launch in the iOS simulator
make devices                   # list connected iPhones
make device DEVICE=<udid>      # build (Release), install and launch on the phone
make help
```

## Layout

| Path | What |
|---|---|
| `SwarabhyasCore/` | Swift package with no AVFoundation dependency: exercise model, built-in exercises, loop layout, PCM renderer, and their tests. |
| `SwarabhyasCore/Sources/SwarabhyasCore/Exercises.swift` | **The exercises.** Edit the note-name strings to change or add exercises. |
| `Swarabhyas/` | The iOS app: `LoopPlayer` (AVAudioEngine and audio session), `PracticeModel` (state and persistence), SwiftUI views, assets. |
| `Swarabhyas.xcodeproj` | Xcode project. The `Swarabhyas/` folder is synchronized: new files in it are picked up automatically, so the project file rarely needs editing. |
| `Design/` | Icon master (`AppIcon.svg`) and the exported PNG. |

## How the audio works

1. An `Exercise` is a list of phrases; each phrase is a list of notes or rests
   with durations in integer ticks (480 per beat).
2. `Loop` lays out one repetition for the chosen mode. In call and response,
   each phrase is followed by a silent interval of the same length.
3. `Renderer` turns the loop into two mono `[Float]` buffers of identical
   length at the output sample rate: melody (sine plus two weak harmonics,
   10 ms attack, 30 ms release) and metronome (short high pings, accented at
   the start of each phrase and response). Every note and click boundary is
   computed from its absolute tick position, rounded to the nearest frame, so
   errors never accumulate. The loop length is off by at most half a sample.
4. `LoopPlayer` copies the buffers into two `AVAudioPlayerNode`s, schedules
   each with `.loops`, and starts both at the same host time. Because they
   are the same length and share a clock, they stay in sync indefinitely.
   The volume sliders set node volumes, so no re-rendering is needed.
5. The note display reads the player's sample position (minus
   output latency, so it matches what you hear over Bluetooth too). It
   never affects timing.

Changing exercise, tempo, mode or transposition re-renders and restarts at
beat zero, as the spec allows for the MVP. Rendering runs off the main
thread, and a generation counter discards renders made obsolete by a later
change.

## Demo video

`make demo` records a captioned 1920×1080 demo video in the simulator,
`build/demo/Swarabhyas-demo.mp4`, plus `Swarabhyas-demo.srt` subtitles for
YouTube. The app's demo mode (`-demo YES`, `Swarabhyas/DemoDirector.swift`)
drives a scripted tour with its own default settings, shows scoring with a
simulated performance, and logs its audio output and caption times.
`Tools/demo/make_demo.py` records the simulator screen and lines up the
soundtrack and captions. `Tools/demo/compose.swift` then draws the frames
(phone, captions, title and end cards) and encodes them with AVFoundation.
To change the tour or its captions, edit `DemoDirector.run()`.

## Working without the Xcode GUI

Xcode must be **installed**: it provides the compiler, the iOS SDK, the
simulator and the command-line tools that the Makefile uses. Day-to-day work
does not require opening it.

**Editor.** In VS Code, install the official *Swift* extension
(`swiftlang.swift-vscode`). It gives full language support for
`SwarabhyasCore` out of the box. For completion in the app target as well,
install [xcode-build-server](https://github.com/SolaWing/xcode-build-server)
(`brew install xcode-build-server`), run
`xcode-build-server config -project Swarabhyas.xcodeproj -scheme Swarabhyas`
once in the repository root, then run `make build`.

**Seeing the simulator.** Xcode 27 has no separate Simulator app. Simulator
screens appear in **Device Hub**
(`/Applications/Xcode.app/Contents/Applications/DeviceHub.app`), which
`make sim` opens. Select the booted simulator in its sidebar to see and use
the app.

**Faster render in Debug.** Debug builds of Swift are unoptimized. Rendering
the longest loop takes about 1 s in Debug and 20 ms in Release, which is why
`make device` builds Release by default (`CONFIG=Debug` to override).

## One-time setup for your iPhone

These steps happen once, or once a year when the certificate renews:

1. **Sign in to Xcode** (the one GUI step). Open Xcode, then go to
   Settings → Accounts → + and add your Apple ID (team `TVAU2SQAM3`). This lets
   `xcodebuild -allowProvisioningUpdates` create your *Apple Development*
   certificate and a provisioning profile for
   `io.github.rao94583.Swarabhyas` automatically. Your keychain currently holds
   only a *Developer ID* certificate, which is for Mac distribution and can't
   sign iPhone builds. You can quit Xcode afterwards.
2. **Pair the iPhone** in Device Hub (Xcode → Open Developer Tool → Device
   Hub). Either connect it by cable, tap *Trust* and click *Pair*, or, on
   iOS 27 and later, choose + → Pair Nearby Device… with both on the same
   Wi-Fi.
3. **Enable Developer Mode** on the phone: Settings → Privacy & Security →
   Developer Mode, then restart the phone. The option appears only after
   pairing has started.
4. Run `make devices`, then `make device DEVICE=<identifier>` (the UDID
   column). The first build registers the phone with your team. Once paired, the
   phone is reachable over Wi-Fi on the same network.

The app is never submitted to the App Store. With a paid developer account,
the development profile is valid for a year. Reinstalling with
`make device` refreshes it.

## Sounds

Settings → Sound → Melody chooses the melody's sound: flute (the default),
shakuhachi, pan flute, clarinet, shehnai, reed organ (harmonium-like),
sitar, or the original simple synthesized tone. The instruments are seven
presets extracted from the FluidR3 GM SoundFont (MIT licensed; see
`ThirdParty/FluidR3_GM-copyright.txt`) into
`Swarabhyas/Sounds/Instruments.sf2` (3.6 MB) with `Tools/sf2_subset.py`:

```sh
python3 Tools/sf2_subset.py FluidR3_GM.sf2                       # list presets
python3 Tools/sf2_subset.py FluidR3_GM.sf2 Swarabhyas/Sounds/Instruments.sf2 73 75 77 71 111 20 104
```

FluidR3_GM.sf2 itself comes from Debian's `fluid-soundfont-gm` package.
The loop is still rendered offline: Apple's sampler plays the notes into the
same looped buffer, with each note starting and stopping on exactly the
frames the synthesized tone uses, and any sound ringing past the end of the
loop folded back into its start (`SampledMelody.swift`).

## Exercises

A picker above the list chooses the exercise set: the original **starter
exercises** (including chromatic transitions), or **paltas on a raga**:
Bilawal, Yaman, Kafi, Bhairav, Bhairavi, Khamaj (shuddha Ni up, komal Ni
down), Bhupali, Shivranjani, Malkauns and Puriya Dhanashree. Each raga has
its **pakad** (characteristic phrase, written in a compact sargam notation in
`Ragas.swift`: `N. R G:2 R:2 S:2 | P:2 R:2 N. R S:4`, where "." is mandra,
"'" taar, ":2" two half-beats and "|" separates phrases; played an octave
higher if it would go below the instrument's lowest note) and seven paltas,
generated from its svaras (`SwarabhyasCore/Sources/SwarabhyasCore/Ragas.swift`):
aaroh and avroh, pairs, groups of three (in triplets), groups of four,
skipping notes, turning back (SRGR RGmG…) and repeated notes. Paltas run from
as low as mandra Pa up to taar Sa and back, split into phrases of at most four
beats for echo mode. They never go below the instrument's lowest note
(Settings → Transpose, default C4): with Sa at C4 they start on Sa, and with
Sa at F4 they reach mandra Pa. Switching raga keeps the same palta selected.

## Settings and behavior

- Tempo is 30–180 BPM (default 60), in steps of ±1 or ±5, with 60/90/120
  presets. Button presses repeat while held.
- Transposition is ±11 semitones and −2…+1 octaves. The default Sa is C4 at
  A4 = 440 Hz. Set the Brisa to the same sounding pitch.
- While an exercise plays, the screen shows only the current note, large,
  and a stop button. The note is timed from the audio, so it changes when you
  hear it. In echo mode the response interval shows the note you should be
  playing, in gold on a darker background. Each note swells briefly at its
  onset, so repeated notes are visible. Names are sargam in Devanagari (सा रे ग…,
  with Bhatkhande komal/tivra lines and octave dots, relative to Sa) or
  Western (sounding pitch), selectable in Settings; sargam is the default.
  The raga line, palta descriptions and session summary use the same
  notation.
- **Scoring with a MIDI instrument.** Tap the keyboard icon at the top left
  to connect a Bluetooth MIDI instrument (a green dot shows it's connected).
  Note times are corrected by a fixed input delay (Settings → Scoring, default
  15 ms: Bluetooth MIDI on iOS sends every 11.25–15 ms and carries timestamps
  that remove most jitter). It deliberately isn't calibrated by playing along,
  which would hide your own tendency to be early or late. Instead,
  *Measure with microphone…* records the instrument's own speaker while you
  play ten short notes, finds where each sound starts
  (`SwarabhyasCore/Sources/SwarabhyasCore/Onsets.swift`) and compares that
  with the MIDI timestamps. The microphone is used only on that screen.
  While playing, a strip at the top shows the last phrase you played, one
  mark per note, with the note's name under it: green on time, orange right
  note but early or late, red wrong (filled) or missed (hollow). Each mark sits on a tick at the exact
  time and moves left or right by the size of the timing error; the shaded
  band is what counts as on time (within 40 ms, or a quarter of the note at
  fast tempos). In echo mode the response intervals are scored; in play
  along, every phrase. After you stop, a summary shows notes right, on time,
  average timing and consistency, the transitions that went wrong most
  often, and suggests 5 BPM faster after a clean session. Expected notes are
  at sounding pitch, so the instrument's transposition must match the app's.
  The scoring logic is in `SwarabhyasCore/Sources/SwarabhyasCore/Performance.swift`.
- *Relative timing* (Settings → Call and response, off by default) silences
  the metronome while you answer and times your notes against each other
  rather than the beat, so coming in early or late costs nothing but uneven
  notes or a different tempo still do. The answer starts with your first
  note after the call (up to half a note before its end) and is scored when
  its last note is due, after a pause longer than any in the phrase, or when
  the next call starts, whichever is first. Its offset from the beat is the
  median timing error of the right notes, so a stray or missed first note
  doesn't shift it. The strip says how early or late you came in, and the
  summary shows the average entry instead of the average timing.
- *Subdivision clicks* (Settings → Metronome, on by default) adds a softer,
  lower click between the beats, on every note position: halfway for two
  notes per beat, in thirds for triplets. Without them, half-beat notes in
  a response interval fall between clicks and are hard to place.
- *Visual metronome* (Settings → Metronome, off by default): a dot under
  the note that pulses on every beat, or the note itself swelling on the
  beat (more than at an ordinary note onset). Both pulse harder on the first
  beat of each phrase or response, like the accented click, and rest with
  the clicks while you answer in relative-timing echo mode. Like the note
  display, it follows the audio position.
- **Progress.** The chart button at the top right opens a dashboard: day
  streak, practice time per day (2 weeks, a month or 3 months), the share of
  scored notes right and on time per day, each exercise's time, sessions,
  latest score and fastest clean tempo (the summary's "try faster"
  threshold: 20+ notes, 95% right, 85% on time), recurring trouble spots,
  and the list of sessions. A session runs from Play to Stop; changing
  exercise, tempo or mode while playing adds a part to it. The *Tracking*
  button beside Play (and the chip on the playing screen) decides whether
  it counts: switch it off when just messing around. Sessions under 15 s
  with nothing scored are dropped as stray taps. The summary after a scored
  session can discard it (or add an untracked one after all), and any
  session can be swiped away in the session list. The history is
  `practice-log.json` in the app's Application Support folder; the summary
  logic is in `SwarabhyasCore/Sources/SwarabhyasCore/PracticeLog.swift`.
- *Keep screen on while playing* (default on) stops auto-lock during practice.
  You can still lock the phone, and playback continues in the background.
- *Listen in the background* (Settings → Instrument, default on) keeps the
  app reading MIDI while another app plays, so you can practice along with
  a backing track on YouTube or Apple Music. With the iPhone's USB output
  connected to the Brisa's USB port, the backing track is mixed into the
  Brisa's headphones; but the Brisa hangs after about 30 seconds of playing
  (last note stuck, then it shuts down) if nothing reads its USB MIDI
  output. Open Swarabhyas first, then switch to the other app. While the
  app is in the background with an instrument connected and no exercise
  playing, `BackgroundKeeper` plays silence, mixed with the other app's
  audio, so that iOS doesn't suspend it.
- Exercise, tempo, mode, transposition, volumes and display options are
  saved.
- Interruptions such as calls or Siri stop playback, which resumes if iOS
  says to. Unplugging headphones stops playback. An output change, such as a
  Bluetooth device with a different sample rate, re-renders and restarts.

For development, `xcrun simctl launch booted io.github.rao94583.Swarabhyas -autoplay YES`
starts playing immediately on launch.

## Verification status

- `make test`: 23 tests pass, on the Mac and on the iOS simulator
  (`make test-sim`). They cover MIDI frequency, note parsing, phrase
  durations, the silent melody channel in response intervals, click
  placement and accents, loop frame counts at 30/60/73/90/120/180 BPM at
  44.1 and 48 kHz, quiet loop edges, no discontinuity across the loop seam,
  and transposition (pitch measured from the rendered PCM).
- The app builds with no warnings under Swift 6 strict concurrency. It
  launches in the simulator, plays, and the beat and response display
  tracks the playback position.
- **Not yet verified:** anything on a physical iPhone, including signing,
  sound quality, loop seams by ear over many repeats, Bluetooth, lock screen
  and background playback, interruptions, and persistence across launches.
