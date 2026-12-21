#!/usr/bin/env python3
"""Render the HTML scene frame by frame with headless Chromium (Playwright).
usage: render.py <work-dir> <h|v> [--only t1,t2,...]   (writes <work>/frames-<layout>/%05d.png, or stills with --only)"""
import os, sys, pathlib
from playwright.sync_api import sync_playwright

work = pathlib.Path(sys.argv[1]).resolve(); layout = sys.argv[2]
only = None
if '--only' in sys.argv: only = [float(x) for x in sys.argv[sys.argv.index('--only')+1].split(',')]
W, H = (1080, 1920) if layout == 'v' else (1920, 1080)
FPS, DUR = 30, 40.0
src = pathlib.Path(__file__).resolve().parent / 'index.html'
out = work / (f'stills-{layout}' if only else f'frames-{layout}'); out.mkdir(parents=True, exist_ok=True)
exe = os.environ.get('CHROME_PATH')
with sync_playwright() as p:
    b = p.chromium.launch(executable_path=exe) if exe else p.chromium.launch()
    pg = b.new_page(viewport={'width': W, 'height': H}, device_scale_factor=1)
    pg.on('console', lambda m: print('console:', m.text) if m.type in ('error', 'warning') else None)
    pg.on('pageerror', lambda e: print('pageerror:', e))
    pg.goto(f'file://{src}?layout={layout}&work={work}')
    pg.wait_for_function('typeof window.render === "function"')
    times = only if only else [i / FPS for i in range(int(DUR * FPS))]
    for n, t in enumerate(times):
        pg.evaluate('t => window.render(t)', t)
        name = f'{t:05.2f}.png' if only else f'{n:05d}.png'
        pg.screenshot(path=str(out / name))
        if not only and n % 120 == 0: print(f'frame {n}/{len(times)}', flush=True)
    b.close()
