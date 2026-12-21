#!/usr/bin/env python3
"""Generate the Pebble app icon and launch image for every platform.

Run from the repo root (needs Pillow):

    python3 -m venv /tmp/icon-venv && /tmp/icon-venv/bin/pip install pillow
    /tmp/icon-venv/bin/python tool/make_icon.py

Writes:
  - assets/icon/icon.png, icon_foreground.png   (sources for flutter_launcher_icons)
  - ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png (every size in Contents.json)
  - ios/Runner/Assets.xcassets/LaunchImage.imageset/*.png (rounded tile for the launch screen)
  - android/app/src/main/res/mipmap-*/ic_launcher.png and drawable-*/ic_launcher_foreground.png

The mark: a white pebble holding a camera lens, with a small amber dot, on a soft
blue-to-green gradient. iOS icons are opaque and full-bleed (the OS rounds them).
"""
import json
import math
import os
from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
S = 4096  # supersampled master size

BLUE = (0x3B, 0x6B, 0xFF)
GREEN = (0x16, 0xA3, 0x6B)
BLUE_SOFT = (0x5E, 0x86, 0xFF)
GREEN_SOFT = (0x2C, 0xB8, 0x80)
INK = (0x12, 0x20, 0x3F)
AMBER = (0xF5, 0x9E, 0x0B)
BG = (0xEE, 0xF3, 0xFF)


def gradient(size, c0, c1):
    """Diagonal gradient, c0 at the top-left to c1 at the bottom-right."""
    n = 256
    small = Image.new("RGB", (n, n))
    px = small.load()
    for y in range(n):
        for x in range(n):
            t = (x + y) / (2.0 * (n - 1))
            px[x, y] = tuple(round(a + (b - a) * t) for a, b in zip(c0, c1))
    return small.resize((size, size), Image.BICUBIC)


def blob_points(cx, cy, rx, ry, tilt_deg, n=720):
    """A superellipse 'pebble' (exponent a little above 2), rotated."""
    pts = []
    t = math.radians(tilt_deg)
    e = 2.0 / 2.5
    for i in range(n):
        th = 2 * math.pi * i / n
        c, s = math.cos(th), math.sin(th)
        x = rx * math.copysign(abs(c) ** e, c)
        y = ry * math.copysign(abs(s) ** e, s)
        # slightly egg shaped: wider at the bottom
        y_scale = 1.0 + 0.03 * (y / ry)
        x *= y_scale
        pts.append((cx + x * math.cos(t) - y * math.sin(t),
                    cy + x * math.sin(t) + y * math.cos(t)))
    return pts


def draw_mark(size, scale=1.0):
    """The white pebble + lens + amber dot on a transparent RGBA layer."""
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    k = size / S * scale
    cx = cy = size / 2

    def P(v):
        return v * k

    # soft shadow under the pebble
    shadow = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    sd.polygon(blob_points(cx, cy + P(150) + (size - size * scale) / 2 * 0, P(1420), P(1300), -8),
               fill=(18, 32, 100, 90))
    shadow = shadow.filter(ImageFilter.GaussianBlur(P(120)))
    layer = Image.alpha_composite(layer, shadow)

    d = ImageDraw.Draw(layer)
    pebble = blob_points(cx, cy, P(1420), P(1300), -8)
    d.polygon(pebble, fill=(255, 255, 255, 255))

    # lens: gradient disc with a white ring gap, tilted with the pebble
    lcx, lcy = cx + P(-40), cy + P(30)
    r_out, r_in, r_core = P(780), P(650), P(300)
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).ellipse([lcx - r_out, lcy - r_out, lcx + r_out, lcy + r_out], fill=255)
    ImageDraw.Draw(mask).ellipse([lcx - r_in, lcy - r_in, lcx + r_in, lcy + r_in], fill=0)
    ring = Image.new("RGBA", (size, size), INK + (255,))
    ring.putalpha(mask)
    # ring uses a deep blue-ink so it reads on the white pebble
    layer = Image.alpha_composite(layer, ring)

    glass_mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(glass_mask).ellipse([lcx - r_in + P(60), lcy - r_in + P(60),
                                        lcx + r_in - P(60), lcy + r_in - P(60)], fill=255)
    glass = gradient(size, BLUE_SOFT, GREEN_SOFT).convert("RGBA")
    glass.putalpha(glass_mask)
    layer = Image.alpha_composite(layer, glass)

    d = ImageDraw.Draw(layer)
    # inner core (aperture) and highlight
    d.ellipse([lcx - r_core, lcy - r_core, lcx + r_core, lcy + r_core], fill=(255, 255, 255, 70))
    d.ellipse([lcx - P(150), lcy - P(150), lcx + P(150), lcy + P(150)], fill=(255, 255, 255, 120))
    hx, hy, hr = lcx - P(300), lcy - P(300), P(120)
    d.ellipse([hx - hr, hy - hr, hx + hr, hy + hr], fill=(255, 255, 255, 235))

    # amber dot (flash) on the pebble's upper right
    ax, ay, ar = cx + P(1000), cy - P(760), P(150)
    d.ellipse([ax - ar, ay - ar, ax + ar, ay + ar], fill=AMBER + (255,))
    return layer


def master_icon():
    bg = gradient(S, BLUE, GREEN).convert("RGBA")
    # soft light bloom top-left so the gradient is not flat
    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse([-S * 0.3, -S * 0.4, S * 0.7, S * 0.5], fill=(255, 255, 255, 50))
    glow = glow.filter(ImageFilter.GaussianBlur(S * 0.12))
    bg = Image.alpha_composite(bg, glow)
    return Image.alpha_composite(bg, draw_mark(S, 0.82)).convert("RGB")


def master_foreground():
    # Android adaptive: keep the mark inside the centre ~60% safe zone.
    return draw_mark(S, 0.62)


def master_tile():
    """Rounded tile for the launch screen (transparent corners)."""
    icon = master_icon().convert("RGBA")
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, S - 1, S - 1], radius=int(S * 0.225), fill=255)
    icon.putalpha(mask)
    return icon


def save(img, path, px):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    out = img.resize((px, px), Image.LANCZOS)
    if img.mode == "RGB":
        out = out.convert("RGB")
    out.save(path, optimize=True)


def main():
    icon, fg, tile = master_icon(), master_foreground(), master_tile()

    save(icon, f"{ROOT}/assets/icon/icon.png", 1024)
    save(fg, f"{ROOT}/assets/icon/icon_foreground.png", 1024)

    iconset = f"{ROOT}/ios/Runner/Assets.xcassets/AppIcon.appiconset"
    with open(f"{iconset}/Contents.json") as f:
        contents = json.load(f)
    for im in contents["images"]:
        size = float(im["size"].split("x")[0])
        scale = int(im["scale"].rstrip("x"))
        save(icon, f"{iconset}/{im['filename']}", round(size * scale))

    launch = f"{ROOT}/ios/Runner/Assets.xcassets/LaunchImage.imageset"
    for name, px in (("LaunchImage.png", 168), ("LaunchImage@2x.png", 336), ("LaunchImage@3x.png", 504)):
        save(tile, f"{launch}/{name}", px)

    res = f"{ROOT}/android/app/src/main/res"
    for dpi, px in (("mdpi", 48), ("hdpi", 72), ("xhdpi", 96), ("xxhdpi", 144), ("xxxhdpi", 192)):
        # legacy launcher icon: the rounded tile on the app background
        save(tile, f"{res}/mipmap-{dpi}/ic_launcher.png", px)
    for dpi, px in (("mdpi", 108), ("hdpi", 162), ("xhdpi", 216), ("xxhdpi", 324), ("xxxhdpi", 432)):
        save(fg, f"{res}/drawable-{dpi}/ic_launcher_foreground.png", px)
    print("done")


if __name__ == "__main__":
    main()
