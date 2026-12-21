#!/usr/bin/env python3
"""Burns lower-third captions into the raw simulator recording.

Usage: make_captions.py RAW.mov CAPS.txt OUT.mp4 [TRIM_START_SECONDS] [SPEED]
CAPS.txt comes from record_demo_full.sh. No drawtext in this ffmpeg build, so
each caption is rendered to a PNG with Pillow and overlaid with a 0.2 s fade.
"""
import subprocess, sys, os, tempfile
from PIL import Image, ImageDraw, ImageFont

W, H = 604, 1312
FONT = os.path.join(os.path.dirname(__file__), "../../assets/fonts/Nunito-VF.ttf")
CAPTIONS = {
    0: "Start: a calm splash, then continue as a guest (accounts are optional)",
    1: "No camera on the simulator: pick from a list. On a phone, point and shoot",
    2: "Batteries: do not put it in the bin. Here is the nearest drop-off",
    3: "Food: use it up first, with quick recipes",
    4: "Reusable: give it to a neighbor",
    5: "Every action adds to My impact (kg and a rough CO2 estimate)",
    6: "Settings: units, search radius, text size, privacy, and an AI-off switch",
    7: "Use it. Give it. Toss it right.",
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
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    maxw = W - 2 * 20 - 2 * 24
    for px in range(40, 25, -1):
        f = font(px)
        lines = wrap(d, text, f, maxw)
        if len(lines) <= 2:
            break
    assert len(lines) <= 2, text
    lh = int(px * 1.25)
    tw = max(d.textlength(l, font=f) for l in lines)
    bw, bh = tw + 48, lh * len(lines) + 28
    x0 = (W - bw) / 2
    y1 = H - int(H * 0.08)
    y0 = y1 - bh
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    od = ImageDraw.Draw(ov)
    od.rounded_rectangle([x0, y0, x0 + bw, y1], radius=26, fill=(0x12, 0x20, 0x3F, int(255 * 0.85)))
    for i, l in enumerate(lines):
        lw = d.textlength(l, font=f)
        od.text(((W - lw) / 2, y0 + 14 + i * lh), l, font=f, fill=(255, 255, 255, 255))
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
    flt = ["[0:v]trim=start=%.2f,setpts=PTS-STARTPTS,scale=%d:%d:flags=lanczos,fps=30,format=yuv420p[v0]" % (trim, W, H)]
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
