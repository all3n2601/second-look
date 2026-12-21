#!/usr/bin/env python3
"""Burns lower-third captions into the raw simulator recording.

Usage: make_captions.py RAW.mov CAPS.txt OUT.mp4 [TRIM_START_SECONDS] [SPEED]
CAPS.txt comes from record_demo_full.sh. No drawtext in this ffmpeg build, so
each caption is rendered to a PNG with Pillow and overlaid with a 0.2 s fade.
"""
import subprocess, sys, os, tempfile
from PIL import Image, ImageDraw, ImageFont

W, H = 604, 1312
PAD = 150  # dark strip under the app, captions live here (nothing in the app is covered)
FONT = os.path.join(os.path.dirname(__file__), "../../assets/fonts/Nunito-VF.ttf")
CAPTIONS = {
    0: "Real sign-up against a local Supabase backend (email + password)",
    1: "Real photo pipeline: downscale, strip EXIF, local identify function, real model. The preview is a static frame (no camera on the simulator). Verdict: alkaline can go in the trash",
    2: "An old phone: electronics drop-off, nearest places and a map",
    3: "Food: use it up first, with recipes from the local recipes function",
    5: "A reusable bulb: real seeded listings nearby with distances. Claim one",
    6: "A wooden chair: list yours with a title and photo, saved to the local database and storage",
    7: "My impact: kg and a rough CO2 estimate from what you logged",
    8: "Settings: signed-in account, units, text size, privacy",
    9: "AI switch off: Scan says so and nothing leaves the phone. Then back on",
    10: "Use it. Give it. Toss it right.",
}

def font(px):
    f = ImageFont.truetype(FONT, px)
    f.set_variation_by_name("ExtraBold")
    return f

def wrap(draw, text, f, maxw):
    lines, cur = [], ""
    for w in text.split():
        t = (cur + " " + w).strip()
        if draw.textlength(t, font=f) <= maxw:
            cur = t
        else:
            lines.append(cur); cur = w
    lines.append(cur)
    return lines

def render(text, path):
    img = Image.new("RGBA", (W, H + PAD), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    maxw = W - 2 * 20 - 2 * 24
    for px in range(30, 15, -1):
        f = font(px)
        lines = wrap(d, text, f, maxw)
        if len(lines) <= 3:
            break
    assert len(lines) <= 3, text
    lh = int(px * 1.25)
    ov = Image.new("RGBA", (W, H + PAD), (0, 0, 0, 0))
    od = ImageDraw.Draw(ov)
    y0 = H + (PAD - lh * len(lines)) / 2
    for i, l in enumerate(lines):
        lw = d.textlength(l, font=f)
        od.text(((W - lw) / 2, y0 + i * lh), l, font=f, fill=(255, 255, 255, 255))
    ov.save(path)
    return px, lines

def main():
    raw, caps, out = sys.argv[1:4]
    trim = float(sys.argv[4]) if len(sys.argv) > 4 else 0.0
    speed = float(sys.argv[5]) if len(sys.argv) > 5 else 1.0
    ofs = -trim
    ev = [l.split() for l in open(caps) if l.strip()]
    spans, cur = [], None
    for k, t in ev:
        t = float(t) + ofs
        if k.isdigit():
            cur = (int(k), t)
        elif k == "END" and cur:
            spans.append((cur[0], cur[1], t)); cur = None
    dur = float(subprocess.check_output(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", raw])) - trim
    tmp = tempfile.mkdtemp()
    cmd = ["ffmpeg", "-y", "-i", raw]
    flt = ["[0:v]trim=start=%.2f,setpts=PTS-STARTPTS,scale=%d:%d:flags=lanczos,fps=30,pad=%d:%d:0:0:color=0x12203F,format=yuv420p[v0]" % (trim, W, H, W, H + PAD)]
    for i, (n, a, b) in enumerate(spans):
        p = os.path.join(tmp, "c%d.png" % n)
        print(n, render(CAPTIONS[n], p))
        cmd += ["-loop", "1", "-framerate", "30", "-t", "%.2f" % (b + 0.5), "-i", p]
        flt.append("[%d:v]format=rgba,fade=t=in:st=%.2f:d=0.2:alpha=1,fade=t=out:st=%.2f:d=0.2:alpha=1[c%d]" % (i + 1, a, b - 0.2, i))
        flt.append("[v%d][c%d]overlay=enable='between(t,%.2f,%.2f)':format=auto[v%d]" % (i, i, a, b, i + 1))
    flt.append("[v%d]setpts=PTS/%.3f,fps=30[vout]" % (len(spans), speed))
    cmd += ["-filter_complex", ";".join(flt), "-map", "[vout]", "-t", "%.2f" % (dur / speed),
            "-c:v", "libx264", "-preset", "medium", "-crf", "26", "-movflags", "+faststart", "-an", out]
    subprocess.check_call(cmd)

main()
