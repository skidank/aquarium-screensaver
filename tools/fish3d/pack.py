"""Pack rendered frames (s000.png ...) into a sprite sheet: one row per yaw view,
one column per swim-cycle frame (yaw-major, as render.mjs writes them), all cells
the same size (the union bounding box, centred on the fish's origin, plus a 2 px
transparent gutter on every side).
The scale comes from the right-profile frames alone, so the side view is
SCALE x `length` px long; the head-on views are narrower and would shrink it.
Each view's drawn width (mean over its frames, in cell px) goes in "widths": the
engine stretches a view horizontally to the width of the angle between views, so
a turn is continuous rather than a step every yawStep degrees.
A sheet over MAX_MB decoded is split into pages of whole rows: <png> holds the
first rows, <png minus .png>_1.png the next, and so on.
Writes the sheet to <png> and its layout to <out>.json.
usage: pack.py <framesDir> <out> <length> <png>"""
import glob, json, os, sys
from PIL import Image

SCALE = 1.15     # rendered larger than nominal, so a near fish is barely upscaled
GUTTER = 2       # keeps bilinear sampling from bleeding a neighbour's edge texels
MAX_MB = 16      # decoded RGBA budget per sheet

frames, out, length, png = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4]
plan = json.load(open(f"{frames}/plan.json"))
F, Y = plan["frames"], plan["yaws"]
YAW0 = plan.get("yaw0", 0)
R0 = round((0 - YAW0) / plan["yawStep"])   # the right-profile row
files = sorted(glob.glob(f"{frames}/s*.png"))
if len(files) != F * Y:
    sys.exit(f"{frames}: {len(files)} frames, plan wants {F * Y}")
ims = [Image.open(f) for f in files]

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
rowMB = cw * cols * ch * 4 / 1e6
per = min(Y, int(MAX_MB / rowMB))
pages = -(-Y // per)
base = png[:-4]
for old in glob.glob(base + "_[0-9]*.png"):
    os.remove(old)
total = 0
for k in range(pages):
    rows = range(k * per, min(Y, (k + 1) * per))
    sheet = Image.new("RGBA", (cw * cols, ch * len(rows)))
    for j, r in enumerate(rows):
        for f in range(F):
            im = ims[r * F + f]
            sheet.paste(im.crop(box).resize((cw - g2, ch - g2), Image.LANCZOS),
                        (f * cw + GUTTER, j * ch + GUTTER))
    name = png if k == 0 else f"{base}_{k}.png"
    sheet.save(name, optimize=True)
    mb = sheet.size[0] * sheet.size[1] * 4 / 1e6
    total += mb
    print(name, sheet.size, f"{mb:.1f} MB decoded")
json.dump({"cw": cw, "ch": ch, "cols": cols, "yaws": Y, "frames": F, "yawStep": plan["yawStep"],
           "yaw0": YAW0, "mirror": plan.get("mirror", False), "pages": pages, "rowsPerPage": per,
           "widths": widths, "scale": SCALE}, open(out + ".json", "w"))
print(png, f"{pages} page(s), {total:.1f} MB decoded")
