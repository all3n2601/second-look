#!/usr/bin/env python3
"""Narrate second-look-demo-android-camera.mp4 with the macOS voice 'Ava (Premium)'.

Usage: python3 make_narration.py   (needs macOS `say`, ffmpeg, ffprobe)
Output: second-look-demo-android-camera-narrated.mp4 (video copied, AAC voice track)
"""
import subprocess, tempfile, os, json

VOICE = "Ava (Premium)"
RATE = 168  # words per minute
SRC = "second-look-demo-android-camera.mp4"
OUT = "second-look-demo-android-camera-narrated.mp4"

# (start seconds, line). Lines follow what is on screen at that moment.
LINES = [
 (0.6,  "This is Second Look. Point your camera at something you're about to throw out, and it tells you the best thing to do."),
 (9.5,  "No account is needed, so we continue as a guest. Here, the emulator's camera is looking at a real photo of strawberries."),
 (19.8, "One tap on the shutter. The photo is shrunk, its location data is stripped, and it goes to our backend, where a real model identifies it."),
 (31.5, "Fresh strawberries, five days left. So use them up, with quick recipes. Tap, I used it, and it's logged."),
 (40.5, "Next, a wooden chair, live in the camera."),
 (50.5, "The model sees something reusable, so the best move is to give it to a neighbor."),
 (62.5, "The Give screen lists nearby offers. Our demo data has no furniture, so you get an honest empty state."),
 (79.5, "Third scan. An old phone."),
 (86.0, "That's electronics, so it needs to be tossed the right way. Wipe your data first."),
 (98.0, "Second Look finds the nearest drop-off, with the distance and directions."),
 (104.5,"Android asks for location access here. It's optional. Without it, the app uses a default area."),
 (122.5,"Now a hazardous item. Lithium batteries can start fires, so we pick one from the list."),
 (129.0,"The app leads with what matters most: don't put it in the bin. Then it shows where to take it."),
 (152.0,"My impact adds it all up: three things kept out of the trash."),
 (157.3,"Settings keeps you in control. Second Look. Use it, give it, toss it right."),
]

def dur(path):
    out = subprocess.check_output(["ffprobe","-v","error","-show_entries","format=duration","-of","json",path])
    return float(json.loads(out)["format"]["duration"])

vid_len = dur(SRC)
tmp = tempfile.mkdtemp()
clips = []
for i, (t, text) in enumerate(LINES):
    aiff = os.path.join(tmp, f"l{i}.aiff"); wav = os.path.join(tmp, f"l{i}.wav")
    subprocess.check_call(["say","-v",VOICE,"-r",str(RATE),"-o",aiff,text])
    subprocess.check_call(["ffmpeg","-v","error","-y","-i",aiff,"-ar","44100","-ac","1",wav])
    clips.append([t, wav, dur(wav), text])

# Fit each clip before the next one starts (and the video ends): speed up to 1.18x if needed.
args = ["ffmpeg","-v","error","-y","-i",SRC]
filters, labels = [], []
for i, (t, wav, d, text) in enumerate(clips):
    limit = (clips[i+1][0] if i+1 < len(clips) else vid_len) - t - 0.35
    tempo = max(1.0, d/limit) if d > limit else 1.0
    if tempo > 1.18:
        print(f"WARN line {i} needs x{tempo:.2f}: {text[:50]}")
        tempo = 1.18
    args += ["-i", wav]
    ms = int(t*1000)
    f = f"[{i+1}:a]" + (f"atempo={tempo:.3f}," if tempo > 1 else "") + f"adelay={ms}|{ms},volume=1.0[a{i}]"
    filters.append(f); labels.append(f"[a{i}]")
    print(f"{t:6.1f}s  {d:5.1f}s x{tempo:.2f}  {text[:60]}")
fc = ";".join(filters) + ";" + "".join(labels) + f"amix=inputs={len(labels)}:normalize=0,alimiter=limit=0.95,atrim=0:{vid_len}[aout]"
args += ["-filter_complex", fc, "-map","0:v","-map","[aout]","-c:v","copy","-c:a","aac","-b:a","160k","-movflags","+faststart", OUT]
subprocess.check_call(args)
print("wrote", OUT, f"{os.path.getsize(OUT)/1e6:.1f} MB")
