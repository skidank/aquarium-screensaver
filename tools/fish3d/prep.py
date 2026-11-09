"""Cut out the fish, give it the same water grading and see-through fins as the flat
sprites, and compute a thickness map from its silhouette (distance to edge)."""
import os, sys
import numpy as np
from PIL import Image, ImageFilter
sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import build_images as bi

src, out, name = sys.argv[1], sys.argv[2], sys.argv[3]
im = Image.open(src).convert("RGBA")
im = im.crop(im.getchannel("A").point(lambda a: 255 if a > 8 else 0).getbbox())
if name in bi.FIN_BAND:
    im = bi.clear_fins(im, name, bi.FISH[name][1])
im = bi.grade(im, 0.08)
W = 1024
im = im.resize((W, round(im.height * W / im.width)), Image.LANCZOS)
pad = 16
canvas = Image.new("RGBA", (W + 2 * pad, im.height + 2 * pad)); canvas.paste(im, (pad, pad))
canvas.save(f"{out}/tex.png")
# distance transform by repeated erosion at half res
small = canvas.getchannel("A").resize((canvas.width // 2, canvas.height // 2))
inside = np.asarray(small) > 128
d = np.zeros(inside.shape, float); cur = inside.copy(); k = 0
while cur.any():
    d += cur; k += 1
    nxt = cur.copy()
    nxt[1:] &= cur[:-1]; nxt[:-1] &= cur[1:]; nxt[:, 1:] &= cur[:, :-1]; nxt[:, :-1] &= cur[:, 1:]
    cur = nxt
d = d / d.max()
t = Image.fromarray((d * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(2)).resize(canvas.size, Image.BILINEAR)
t.save(f"{out}/thick.png")
print(canvas.size, "erosion steps", k)
