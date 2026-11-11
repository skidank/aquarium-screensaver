#!/usr/bin/env python3
"""The Aquarium screensaver's own channel art (images/aquarium/icon_focus_{hd,sd}.png),
composed from the screensaver's textures so it looks like the tank: a crop of the
background water, a discus and an angelfish from their sprite sheets (side view), a
few neon tetras and the gravel, under the same vignette. Run after `make images`/`make sheets`."""
import json, os
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.join(os.path.dirname(__file__), "..", "..")
IMG = os.path.join(ROOT, "images", "aquarium")
meta = json.load(open(os.path.join(IMG, "assets.json")))


def cell(name, frame=0, view=0):
    """One side-view cell from a species' sprite sheet."""
    sh = meta["sheets"][name]
    row = sh["yawList"].index(view)
    p, x, y = sh["cells"][row * sh["frames"] + frame]
    w, h = sh["rows"][row]
    page = Image.open(os.path.join(IMG, "sheet_%s%s.png" % (name, "" if p == 0 else "_%d" % p))).convert("RGBA")
    return page.crop((x, y, x + w, y + h))


def paste(base, im, cx, cy, height, flip=False, alpha=1.0):
    k = height / im.height
    im = im.resize((max(1, round(im.width * k)), max(1, round(im.height * k))), Image.LANCZOS)
    if flip:
        im = im.transpose(Image.FLIP_LEFT_RIGHT)
    if alpha < 1:
        a = np.asarray(im).astype(float); a[..., 3] *= alpha; im = Image.fromarray(a.astype(np.uint8), "RGBA")
    base.alpha_composite(im, (round(cx - im.width / 2), round(cy - im.height / 2)))


def icon(W, H):
    # water: a calm stretch of the background with the light rays, filling the frame
    bg = Image.open(os.path.join(IMG, "bg_1.jpg")).convert("RGB")
    k = H * 1.25 / bg.height
    bg = bg.resize((round(bg.width * k), round(bg.height * k)), Image.LANCZOS)
    x0 = (bg.width - W) // 2
    base = bg.crop((x0, 0, x0 + W, H)).convert("RGBA")
    # gravel along the bottom
    gr = Image.open(os.path.join(IMG, "gravel.png")).convert("RGBA")
    gk = H * 0.30 / gr.height
    gr = gr.resize((round(gr.width * gk), round(gr.height * gk)), Image.LANCZOS)
    for gx in range(0, W, gr.width):
        base.alpha_composite(gr, (gx, H - gr.height + round(H * 0.04)))
    # a few distant neons, then the two big fish
    for (fx, fy, s) in ((0.46, 0.20, 0.06), (0.55, 0.15, 0.055), (0.52, 0.27, 0.05), (0.62, 0.70, 0.06)):
        paste(base, cell("neon_tetra", 2), fx * W, fy * H, s * H, flip=True, alpha=0.85)
    paste(base, cell("angelfish", 3), 0.27 * W, 0.52 * H, 0.52 * H)
    paste(base, cell("discus", 5), 0.77 * W, 0.40 * H, 0.42 * H, flip=True)
    # the screensaver's vignette, scaled to the icon
    vg = Image.open(os.path.join(IMG, "vignette.png")).convert("RGBA").resize((W, H), Image.LANCZOS)
    base.alpha_composite(vg)
    return base.convert("RGB")


if __name__ == "__main__":
    for name, size in (("icon_focus_hd.png", (290, 218)), ("icon_focus_sd.png", (248, 140))):
        icon(*size).save(os.path.join(IMG, name))
        print(name, size)
