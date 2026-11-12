"""Pack rendered frames (s000.png ...) into a sprite sheet: one row per yaw view,
one column per swim-cycle frame (yaw-major, as render.mjs writes them). Every
frame is first made into a full cell of the same size (the union bounding box,
centred on the fish's origin, plus a 2 px transparent gutter on every side);
then each row's cells are cropped tight to that row's own extent, each side on
its own, still with a 2 px transparent gutter; pivots[r] records where the cell
centre (the fish's origin, the engine's pivot) sits in row r's crop. A head-on row is far narrower than a
profile one, so this saves about a third of the texture memory while every
drawn pixel stays identical. rows[r] = [w, h] is row r's cell size; the cells
are packed and cells[r * F + f] = [page, x, y, w, h, ox, oy] is where each one
is, its size, and where it sits in its row's box (each cell is cropped on its own).
The scale comes from the right-profile frames alone, so the side view is
SCALE x `length` px long; the head-on views are narrower and would shrink it.
Each view's drawn width (mean over its frames, in cell px) goes in "widths": the
engine stretches a view horizontally to the width of the angle between views, so
a turn is continuous rather than a step every yawStep degrees.
A sheet over MAX_MB decoded is split into pages: <png> holds the first,
<png minus .png>_1.png the next, and so on.
The frame count must be even: the engine shows a mirrored view half a swim
cycle on (frame f + F/2), which is only a frame boundary for even F.
Writes the sheet to <png> and its layout to <out>.json.
usage: pack.py <framesDir> <out> <length> <png> [scale]"""
import glob, json, os, sys
from PIL import Image, ImageFilter
import numpy as np

SCALE = 1.15     # default: rendered larger than nominal, so a near fish is barely upscaled
GUTTER = 2       # keeps bilinear sampling from bleeding a neighbour's edge texels
MAX_MB = 16      # decoded RGBA budget per sheet page
PAGE_W = 2048    # page width (well inside the device's texture size limit)

frames, out, length, png = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4]
if len(sys.argv) > 5:
    SCALE = float(sys.argv[5])   # smaller buys texture memory for more frames
plan = json.load(open(f"{frames}/plan.json"))
F, Y = plan["frames"], plan["yaws"]
if F < 2 or F % 2:
    sys.exit(f"{frames}: {F} frames per view; must be even (mirrored views are half a cycle on)")
LIST = plan.get("yawList") or [plan.get("yaw0", 0) + r * plan["yawStep"] for r in range(Y)]
R0 = LIST.index(0)   # the right-profile row
files = sorted(glob.glob(f"{frames}/s*.png"))
if len(files) != F * Y:
    sys.exit(f"{frames}: {len(files)} frames, plan wants {F * Y}")

def close_gaps(im, k=7):
    """Fill gaps a few px wide inside the silhouette. The model is two shells meeting
    along the outline (index.html); seen head-on or tail-on they meet only through the
    thin median fins, which leaves a see-through slit down the middle: close it (alpha
    closing) and colour the filled texels from their opaque neighbours."""
    im = im.convert("RGBA")
    a = im.getchannel("A")
    closed = a.filter(ImageFilter.MaxFilter(k)).filter(ImageFilter.MinFilter(k))
    av = np.asarray(a).astype(float)
    cv = np.asarray(closed).astype(float)
    fill = (av < 16) & (cv > 128)   # true holes only, not see-through fin membrane
    if not fill.any():
        return im
    px = np.asarray(im).astype(float)
    w = av / 255
    num = np.dstack([np.asarray(Image.fromarray((px[..., c] * w).astype(np.uint8)).filter(ImageFilter.BoxBlur(k // 2))).astype(float) for c in range(3)])
    den = np.asarray(Image.fromarray((w * 255).astype(np.uint8)).filter(ImageFilter.BoxBlur(k // 2))).astype(float) / 255
    col = num / np.maximum(den, 1e-3)[..., None]
    px[..., :3] = np.where(fill[..., None], np.clip(col, 0, 255), px[..., :3])
    px[..., 3] = np.where(fill, cv, av)
    return Image.fromarray(px.astype(np.uint8), "RGBA")

ims = [close_gaps(Image.open(f)) for f in files]

def union(boxes):
    return (min(b[0] for b in boxes), min(b[1] for b in boxes), max(b[2] for b in boxes), max(b[3] for b in boxes))

boxes = []
for im in ims:
    b = im.getchannel("A").point(lambda v: 255 if v > 8 else 0).getbbox()
    if b is None:
        sys.exit(f"empty frame {im.filename}: did the render fail?")
    if b[0] == 0 or b[1] == 0 or b[2] == im.width or b[3] == im.height:
        sys.exit(f"{im.filename} touches the canvas edge: a fin is clipped")
    boxes.append(b)
# centre the crop on the canvas centre, where the fish's origin projects, so the
# cell centre is the same body point in every yaw row (the engine's pivot)
u, prof = union(boxes), union(boxes[R0 * F:(R0 + 1) * F])
cx, cy = ims[0].width / 2, ims[0].height / 2
hw, hh = max(cx - u[0], u[2] - cx), max(cy - u[1], u[3] - cy)
box = (int(cx - hw), int(cy - hh), int(cx + hw + 0.5), int(cy + hh + 0.5))
s = length * SCALE / (prof[2] - prof[0])
g2 = 2 * GUTTER
cw, ch = round((box[2] - box[0]) * s) + g2, round((box[3] - box[1]) * s) + g2
cols = F
widths = [round(sum(b[2] - b[0] for b in boxes[r * F:(r + 1) * F]) / F * s, 1) for r in range(Y)]
cells = []
for im in ims:
    c = Image.new("RGBA", (cw, ch))
    c.paste(im.crop(box).resize((cw - g2, ch - g2), Image.LANCZOS), (GUTTER, GUTTER))
    cells.append(c)
# per-row crop: tight to what every frame of the row covers (plus the gutter), on
# each side independently; the pivot (the cell centre) is recorded per row, as it
# is no longer the middle of the crop. Symmetric crops kept as much blank on the
# short side as the long one needed (~11 MB over the sheets)
rows, pivots, cboxes = [], [], []
for c in cells:
    # texels under alpha 8 (3 %) are invisible: the resampling's faint fringe
    b = c.getchannel("A").point(lambda v: 255 if v > 8 else 0).getbbox() or (0, 0, 1, 1)
    cboxes.append((max(0, b[0] - GUTTER), max(0, b[1] - GUTTER), min(cw, b[2] + GUTTER), min(ch, b[3] + GUTTER)))
for r in range(Y):
    bs = cboxes[r * F:(r + 1) * F]
    x0, y0 = min(b[0] for b in bs), min(b[1] for b in bs)
    x1, y1 = max(b[2] for b in bs), max(b[3] for b in bs)
    rows.append((x0, y0, x1 - x0, y1 - y0))
    pivots.append([round(cw / 2 - x0, 2), round(ch / 2 - y0, 2)])
# Each cell is then cropped to its own extent too (a swim frame can be much
# narrower than its row's widest; ~7 MB over the sheets): off = where in the
# row's box. Cells are packed MaxRects (bottom-left: lowest top edge first) onto pages
# PAGE_W wide and under MAX_MB decoded; shelves left ~7 % of the pages empty.
HMAX = int(MAX_MB * 1e6 / (PAGE_W * 4))
def sz(i):
    b = cboxes[i]
    return b[2] - b[0], b[3] - b[1]
def fits(fr, w, h):
    return fr[2] >= w and fr[3] >= h
def place_in(free, w, h):
    best = None
    for fr in free:
        if fits(fr, w, h):
            score = (fr[1] + h, fr[0])
            if best is None or score < best[0]:
                best = (score, fr)
    if best is None:
        return None
    x, y = best[1][0], best[1][1]
    out = []
    for fr in free:   # split every free rect the placed one overlaps
        if x >= fr[0] + fr[2] or x + w <= fr[0] or y >= fr[1] + fr[3] or y + h <= fr[1]:
            out.append(fr); continue
        if x > fr[0]: out.append((fr[0], fr[1], x - fr[0], fr[3]))
        if x + w < fr[0] + fr[2]: out.append((x + w, fr[1], fr[0] + fr[2] - x - w, fr[3]))
        if y > fr[1]: out.append((fr[0], fr[1], fr[2], y - fr[1]))
        if y + h < fr[1] + fr[3]: out.append((fr[0], y + h, fr[2], fr[1] + fr[3] - y - h))
    free[:] = [a for a in out if not any(a is not b and b[0] <= a[0] and b[1] <= a[1] and
               b[0] + b[2] >= a[0] + a[2] and b[1] + b[3] >= a[1] + a[3] for b in out)]
    return x, y
order = sorted(range(Y * F), key=lambda i: (-sz(i)[1], -sz(i)[0], i))
place = [None] * (Y * F)
pages = []            # per page: list of (cell index, x, y)
todo = order
while todo:
    free, items, left = [(0, 0, PAGE_W, HMAX)], [], []
    for i in todo:
        w, h = sz(i)
        at = place_in(free, w, h)
        if at is None:
            left.append(i)
        else:
            items.append((i, at[0], at[1]))
    if not items:
        sys.exit("a cell doesn't fit on a page")
    for i, x, y in items:
        b, r = cboxes[i], rows[i // F]
        place[i] = [len(pages), x, y, b[2] - b[0], b[3] - b[1], b[0] - r[0], b[1] - r[1]]
    pages.append(items)
    todo = left
base = png[:-4]
for old in glob.glob(base + "_[0-9]*.png"):
    os.remove(old)
total = 0
for k, items in enumerate(pages):
    pw = max(x + sz(i)[0] for i, x, y in items)
    ph = max(y + sz(i)[1] for i, x, y in items)
    sheet = Image.new("RGBA", (pw, ph))
    for i, x, y in items:
        sheet.paste(cells[i].crop(cboxes[i]), (x, y))
    name = png if k == 0 else f"{base}_{k}.png"
    sheet.save(name, optimize=True)
    pmb = pw * ph * 4 / 1e6
    total += pmb
    print(name, sheet.size, f"{pmb:.1f} MB decoded")
json.dump({"cw": cw, "ch": ch, "yaws": Y, "frames": F, "yawList": LIST, "mirror": plan.get("mirror", False), "pages": len(pages),
           "rows": [[w, h] for mx, my, w, h in rows], "pivots": pivots, "cells": place,
           "widths": widths, "scale": SCALE}, open(out + ".json", "w"))
print(png, f"{len(pages)} page(s), {total:.1f} MB decoded")
