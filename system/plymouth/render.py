#!/usr/bin/env python3
"""The boot screen's frames: system/plymouth/loader.js -> ewe/throbber-NNNN.png.

Plymouth's two-step module plays throbber-*.png round and round until the system is
up: always two seconds a round, at 30 frames a second. So loader.js lasts two seconds
and this writes 60 frames; more would be skipped, a longer round would play too fast.
Run this after changing loader.js and commit the PNGs: a checkout installs without node
or librsvg.

    system/plymouth/render.py [--height 200] [--sheet preview.png]
"""
import argparse
import glob
import io
import json
import os
import subprocess

from PIL import Image

FPS = 30        # fixed in Plymouth (ply-throbber.c)
HERE = os.path.dirname(os.path.realpath(__file__))
JS = """
const L = require(process.argv[1]), n = Math.round(L.duration * %d), out = [];
for (let i = 0; i < n; i++) out.push(L.frame(i / %d));
console.log(JSON.stringify({ view: L.view, frames: out }));
""" % (FPS, FPS)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--height", type=int, default=200, help="of a frame, in pixels")
    ap.add_argument("--sheet", help="also write a contact sheet, to look at")
    ap.add_argument("--out", default=os.path.join(HERE, "ewe"))
    a = ap.parse_args()
    job = json.loads(subprocess.run(["node", "-e", JS, os.path.join(HERE, "loader.js")],
                                    capture_output=True, check=True, text=True).stdout)
    assert len(job["frames"]) == 2 * FPS, "Plymouth plays one round in two seconds"
    x, y, w, h = job["view"]
    width = round(a.height * w / h)
    for old in glob.glob(os.path.join(a.out, "throbber-*.png")):
        os.remove(old)
    shots = []
    for i, body in enumerate(job["frames"], 1):
        svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="%s %s %s %s">%s</svg>' % (x, y, w, h, body)
        png = subprocess.run(["rsvg-convert", "-w", str(width), "-h", str(a.height)],
                             input=svg.encode(), capture_output=True, check=True).stdout
        im = Image.open(io.BytesIO(png)).convert("RGBA")
        im.save(os.path.join(a.out, "throbber-%04d.png" % i), optimize=True)
        shots.append(im)
    if a.sheet:
        cols, pick = 8, shots[::2]
        sheet = Image.new("RGB", (cols * width, -(-len(pick) // cols) * a.height), "#0b0a08")
        for k, im in enumerate(pick):
            sheet.paste(im, ((k % cols) * width, k // cols * a.height), im)
        sheet.resize((sheet.width * 2 // 3, sheet.height * 2 // 3), Image.LANCZOS).save(a.sheet)
    size = sum(os.path.getsize(f) for f in glob.glob(os.path.join(a.out, "throbber-*.png")))
    print("%d frames, %dx%d, %d KB" % (len(shots), width, a.height, size // 1024))


if __name__ == "__main__":
    main()
