"""Pack rendered frames (s000.png ...) into a sprite sheet, `cols` cells per row in
frame order, all cells the same size (the union bounding box, scaled so the side
view is `length` px long). Writes the sheet to <png> and its layout to <out>.json."""
import glob, json, sys
from PIL import Image

frames, out, cols, length, png = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4]), sys.argv[5]
plan = json.load(open(f"{frames}/plan.json"))
files = sorted(glob.glob(f"{frames}/s*.png"))
ims = [Image.open(f) for f in files]
box = None
for im in ims:
    b = im.getchannel("A").point(lambda v: 255 if v > 8 else 0).getbbox()
    if b is None:
        sys.exit(f"empty frame {im.filename}: did the render fail?")
    box = b if box is None else (min(box[0], b[0]), min(box[1], b[1]), max(box[2], b[2]), max(box[3], b[3]))
s = length / (box[2] - box[0])
cw, ch = round((box[2] - box[0]) * s) + 4, round((box[3] - box[1]) * s) + 4  # 2 px gutter
rows = (len(ims) + cols - 1) // cols
sheet = Image.new("RGBA", (cw * cols, ch * rows))
for i, im in enumerate(ims):
    sheet.paste(im.crop(box).resize((cw - 4, ch - 4), Image.LANCZOS), ((i % cols) * cw + 2, (i // cols) * ch + 2))
sheet.save(png)
json.dump({"cw": cw, "ch": ch, "cols": cols, "swim": plan["swim"], "turn": plan["turn"]}, open(out + ".json", "w"))
print(png, sheet.size, f"{sheet.size[0] * sheet.size[1] * 4 / 1e6:.1f} MB decoded")
