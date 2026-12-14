#!/usr/bin/env python3
"""Records the demo video: builds the app, runs its scripted demo mode in the
simulator while recording the screen, then assembles the soundtrack and
captions the app logged and composes the final 1920x1080 video.

    python3 Tools/demo/make_demo.py            # or: make demo

Output in build/demo: Swarabhyas-demo.mp4 and Swarabhyas-demo.srt (captions
for YouTube). Standard library only; the composition step is compose.swift.
"""

import array
import json
import os
import shutil
import subprocess
import sys
import time
import wave

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "build", "demo")
SIM = os.environ.get("SIMULATOR", "iPhone 17")
BUNDLE = "io.github.rao94583.Swarabhyas"
TITLE_SECONDS = 4.0  # the title card covers the app launching
END_SECONDS = 4.0


def run(*args, **kwargs):
    print("+", " ".join(args), flush=True)
    return subprocess.run(args, check=True, **kwargs)


def simctl(*args, check=True):
    return subprocess.run(["xcrun", "simctl", *args], check=check, capture_output=True, text=True)


def build():
    run("xcodebuild", "-project", "Swarabhyas.xcodeproj", "-scheme", "Swarabhyas",
        "-derivedDataPath", "build", "-configuration", "Release", "-quiet",
        "-destination", f"platform=iOS Simulator,name={SIM}", "build", cwd=ROOT)
    return os.path.join(ROOT, "build/Build/Products/Release-iphonesimulator/Swarabhyas.app")


def prepare_simulator(app):
    simctl("boot", SIM, check=False)
    simctl("bootstatus", SIM, "-b")
    simctl("ui", SIM, "appearance", "light")
    simctl("status_bar", SIM, "override", "--time", "9:41", "--batteryState", "charged",
           "--batteryLevel", "100", "--wifiBars", "3", "--cellularMode", "active", "--cellularBars", "4")
    simctl("terminate", SIM, BUNDLE, check=False)
    simctl("uninstall", SIM, BUNDLE, check=False)
    simctl("install", SIM, app)
    return simctl("get_app_container", SIM, BUNDLE, "data").stdout.strip()


def record(data):
    documents = os.path.join(data, "Documents")
    video = os.path.join(OUT, "screen.mov")
    recorder = subprocess.Popen(["xcrun", "simctl", "io", SIM, "recordVideo", "--codec=h264", "--force", video],
                                stderr=subprocess.PIPE, text=True)
    for line in recorder.stderr:
        if "Recording started" in line:
            break
    video_start = time.time()
    print("Recording; launching the demo", flush=True)
    simctl("launch", SIM, BUNDLE, "-demo", "YES")
    done = os.path.join(documents, "demo-done")
    deadline = time.time() + 240
    while not os.path.exists(done):
        if time.time() > deadline:
            recorder.send_signal(2)
            sys.exit("The demo did not finish in time")
        time.sleep(0.5)
    recorder.send_signal(2)  # SIGINT finalizes the movie
    recorder.wait()
    simctl("terminate", SIM, BUNDLE, check=False)
    simctl("status_bar", SIM, "clear", check=False)
    return video, video_start, documents


def soundtrack(documents, video_start, duration):
    """Places each recorded audio chunk at its time relative to the video."""
    log = json.load(open(os.path.join(documents, "demo.json")))
    rate = int(log["sampleRate"])
    samples = array.array("f")
    samples.frombytes(open(os.path.join(documents, "demo-audio.f32"), "rb").read())
    out = array.array("h", bytes(2 * int(duration * rate)))
    offset = 0
    for chunk in log["audioChunks"]:
        start = round((chunk["time"] - video_start) * rate)
        for i in range(chunk["frames"]):
            j = start + i
            if 0 <= j < len(out):
                out[j] = max(-32767, min(32767, int(samples[offset + i] * 32767)))
        offset += chunk["frames"]
    path = os.path.join(OUT, "soundtrack.wav")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(out.tobytes())
    return path, log


def timeline(log, video_start, duration):
    """Captions and card times relative to the start of the video."""
    captions = []
    entries = [(c["time"] - video_start, c["text"]) for c in log["captions"]]
    for (start, text), nxt in zip(entries, entries[1:] + [(duration, "")]):
        if text:
            captions.append({"start": round(start, 3), "end": round(nxt[0], 3), "text": text})
    end = log["marks"]["end"] - video_start
    return {"titleEnd": TITLE_SECONDS, "endStart": round(end, 3), "duration": round(duration, 3),
            "captions": captions}


def srt(timeline, path):
    def stamp(t):
        ms = int(round(t * 1000))
        return f"{ms // 3600000:02d}:{ms // 60000 % 60:02d}:{ms // 1000 % 60:02d},{ms % 1000:03d}"
    entries = [(0, timeline["titleEnd"], "Swarabhyas: melodic practice by ear. Listen. Repeat. Master.")]
    entries += [(c["start"], c["end"], c["text"]) for c in timeline["captions"]]
    entries += [(timeline["endStart"], timeline["duration"], "Swarabhyas, on GitHub: github.com/rao94583/Swarabhyas. Made for the Roland Aerophone Brisa.")]
    with open(path, "w") as f:
        for i, (start, end, text) in enumerate(entries, 1):
            f.write(f"{i}\n{stamp(start)} --> {stamp(end)}\n{text}\n\n")


def main():
    shutil.rmtree(OUT, ignore_errors=True)
    os.makedirs(OUT)
    app = build()
    data = prepare_simulator(app)
    video, video_start, documents = record(data)
    log = json.load(open(os.path.join(documents, "demo.json")))
    duration = log["marks"]["end"] - video_start + END_SECONDS
    audio, log = soundtrack(documents, video_start, duration)
    tl = timeline(log, video_start, duration)
    json.dump(tl, open(os.path.join(OUT, "timeline.json"), "w"), indent=2)
    srt(tl, os.path.join(OUT, "Swarabhyas-demo.srt"))
    run("swift", "-suppress-warnings", os.path.join(ROOT, "Tools/demo/compose.swift"), video, audio,
        os.path.join(OUT, "timeline.json"), os.path.join(ROOT, "Design/AppIcon.png"),
        os.path.join(OUT, "Swarabhyas-demo.mp4"))
    print(f"\nDone: {OUT}/Swarabhyas-demo.mp4 and Swarabhyas-demo.srt")


if __name__ == "__main__":
    main()
