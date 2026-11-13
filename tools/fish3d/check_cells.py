"""Check that re-packed sprite sheets draw every cell exactly where the old ones did.
Compares an old images/aquarium copy (assets.json + sheet_*.png) with the current
one: for every species, view row and swim frame, each cell is placed by its pivot
(as aqPivot does), unmirrored and mirrored, and must match the old placement in
every texel either side can see (alpha > 8). Use it after changing pack.py's crop
or packing; copy images/aquarium somewhere first, then `make sheets`. Only valid
when the renders themselves didn't change (same fins.json/Makefile motion).
usage: python3 check_cells.py <old images/aquarium copy> [new dir]"""
import json, sys
import numpy as np
from PIL import Image

OLD = sys.argv[1]
NEW = sys.argv[2] if len(sys.argv) > 2 else "../../../images/aquarium"

def pages(d, name, n):
    return [np.array(Image.open(f"{d}/sheet_{name}{'' if i == 0 else '_%d' % i}.png").convert("RGBA")) for i in range(n)]

def cell(sh, pg, i):
    """Cell i as [page, x, y, w, h, ox, oy] (older 3-element cells span the row's box)."""
    c = sh["cells"][i]
    if len(c) == 3:
        w, h = sh["rows"][i // sh["frames"]]
        c = c + [w, h, 0, 0]
    p, x, y, w, h, ox, oy = c
    return pg[p][y:y + h, x:x + w], ox, oy

def placed(img, ox, oy, pv, mirror, size=600):
    """The cell on a canvas with the fish's origin at the centre."""
    out = np.zeros((size, size, 4), np.uint8)
    h, w = img.shape[:2]
    if mirror:
        img = img[:, ::-1]
        px = w - (pv[0] - ox)
    else:
        px = pv[0] - ox
    x, y = int(round(size / 2 - px)), int(round(size / 2 - (pv[1] - oy)))
    out[y:y + h, x:x + w] = img
    return out

old = json.load(open(f"{OLD}/assets.json"))["sheets"]
new = json.load(open(f"{NEW}/assets.json"))["sheets"]
bad = 0
for name, b in new.items():
    a = old[name]
    if (a["frames"], a["yaws"]) != (b["frames"], b["yaws"]):
        sys.exit(f"{name}: frames/views changed; the renders differ, nothing to compare")
    po, pn = pages(OLD, name, a.get("pages", 1)), pages(NEW, name, b.get("pages", 1))
    nb = 0
    for i in range(b["yaws"] * b["frames"]):
        r = i // b["frames"]
        for mirror in (False, True):
            co, oxo, oyo = cell(a, po, i)
            cn, oxn, oyn = cell(b, pn, i)
            A = placed(co, oxo, oyo, a["pivots"][r], mirror)
            B = placed(cn, oxn, oyn, b["pivots"][r], mirror)
            seen = (A[..., 3] > 8) | (B[..., 3] > 8)
            if ((A != B).any(2) & seen).any():
                nb += 1
                print(f"  {name} row {r} frame {i % b['frames']}{' mirrored' if mirror else ''} differs")
    print(name, "ok" if nb == 0 else f"{nb} cells differ")
    bad += nb
sys.exit(1 if bad else 0)
