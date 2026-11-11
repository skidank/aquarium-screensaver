"""Cut out the fish, give it the same water grading and see-through fins as the flat
sprites, and compute a thickness map from its silhouette (distance to edge).

A species with a body outline in fins.json also gets fins.png for index.html, so its
fins can move apart from the body (R: how much tail fin (else dorsal/anal), G: distance out from the body, B: a
soft fin mask), see-through fins inside that outline rather than in horizontal bands,
and pect.png, its pectoral fin cut out as a separate sprite."""
import json, os, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import build_images as bi

src, out, name = sys.argv[1], sys.argv[2], sys.argv[3]
FINS = json.load(open(os.path.join(os.path.dirname(__file__), "fins.json")))
spec = FINS.get(name)
im = Image.open(src).convert("RGBA")
im = im.crop(im.getchannel("A").point(lambda a: 255 if a > 8 else 0).getbbox())
W = 1024
pad = 16
k = W / im.width
if spec is None and name in bi.FIN_BAND:
    im = bi.clear_fins(im, name, bi.FISH[name][1])
im = bi.grade(im, 0.08)
im = im.resize((W, round(im.height * k)), Image.LANCZOS)
canvas = Image.new("RGBA", (W + 2 * pad, im.height + 2 * pad)); canvas.paste(im, (pad, pad))

# The cut-out's soft, light edge is where the two sides of the model meet (index.html),
# so seen edge-on (head-on, tail-on, over the back) it shows as a pale or see-through
# seam: firm the alpha up to a 1-2 px ramp and give the edge texels the colour from
# just inside it
ca = np.asarray(canvas).astype(float)
alpha = ca[..., 3] / 255
solid = (alpha > 0.9).astype(np.float32)
def blur(x, r=3):
    """Gaussian blur of a float array (separable; PIL can't blur float images)."""
    k = np.exp(-0.5 * (np.arange(-3 * r, 3 * r + 1) / r) ** 2); k /= k.sum()
    x = np.apply_along_axis(lambda v: np.convolve(v, k, "same"), 0, x)
    return np.apply_along_axis(lambda v: np.convolve(v, k, "same"), 1, x)
wsum = blur(solid)
inner = np.dstack([blur((ca[..., c] * solid).astype(np.float32)) for c in range(3)]) / np.maximum(wsum, 1e-3)[..., None]
edge = (alpha < 0.98)[..., None] & (wsum > 0.02)[..., None]
ca[..., :3] = np.where(edge, inner, ca[..., :3])
ca[..., 3] = np.clip((alpha - 0.25) / 0.5, 0, 1) * 255
alpha0 = alpha   # unfirmed; fins away from the body get it back below
canvas = Image.fromarray(np.clip(ca, 0, 255).astype(np.uint8), "RGBA")


def steps(mask):
    """Per pixel, how many 4-neighbour erosions it survives (a distance to the edge)."""
    d = np.zeros(mask.shape, float); cur = mask.copy(); n = 0
    while cur.any():
        d += cur; n += 1
        nxt = cur.copy()
        nxt[1:] &= cur[:-1]; nxt[:-1] &= cur[1:]; nxt[:, 1:] &= cur[:, :-1]; nxt[:, :-1] &= cur[:, 1:]
        cur = nxt
    return d, n


if spec is not None:
    cw, ch = canvas.size
    body = Image.new("L", canvas.size)
    ImageDraw.Draw(body).polygon([(pad + x, pad + y) for x, y in spec["body"]], fill=255)
    inside = np.asarray(canvas.getchannel("A")) > 128
    bodym = (np.asarray(body) > 128) & inside
    fin = inside & ~bodym
    # distance out from the body: erosions of the complement, at half resolution
    away, _ = steps(~np.asarray(body.resize((cw // 2, ch // 2))).astype(bool))
    away = np.asarray(Image.fromarray(away.astype(np.float32)).resize(canvas.size, Image.BILINEAR)) * 2
    # kept outside the silhouette too (only the body is zeroed): the displacement must
    # run on past the alpha edge, or the last fin vertex moves and the next one doesn't,
    # standing the fin edge up as a dark, stair-stepped wall
    bodypoly = np.asarray(body) > 128
    away = np.where(bodypoly, 0, away)
    ys, xs = np.mgrid[0:ch, 0:cw]
    cyb = (ys * bodym).sum() / bodym.sum()
    cx, cy0, cy1 = spec["caudal"]
    tail = (xs < pad + cx) & (ys >= pad + cy0) & (ys <= pad + cy1) & ~bodypoly
    # how much a fin pixel moves as tail fin rather than dorsal/anal fin, blurred so
    # the two motions blend where the fins meet instead of tearing apart
    caud = np.asarray(Image.fromarray((tail * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(spec.get("caudalBlur", 14)))).astype(float)
    region = np.where(bodypoly, 0, np.maximum(caud, tail * 255))
    soft = np.asarray(Image.fromarray((fin * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(4))).astype(float) / 255
    # see-through fins: bright, unsaturated fin pixels (the membrane, not the rays or
    # the pattern) let the water through, more so further out from the body
    a = np.asarray(canvas).astype(float) / 255
    # the firmed alpha edge is for the body's outline (the seam); fins keep their own
    # soft edges and fringes
    near = np.asarray(Image.fromarray((bodym * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(17))) > 0
    a[..., 3] = np.where(near, a[..., 3], alpha0)
    mx, mn = a[..., :3].max(-1), a[..., :3].min(-1)
    membrane = np.clip((mx - 0.55) / 0.25, 0, 1) * np.clip(1 - ((mx - mn) / np.maximum(mx, 1e-3) - 0.10) / 0.15, 0, 1)
    out_k = np.clip(away / 60, 0.4, 1)
    a[..., 3] *= 1 - soft * membrane * out_k * 0.6
    canvas = Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8), "RGBA")
    gmax = max(1, away[fin].max() if fin.any() else 1)
    g = np.clip(away / gmax, 0, 1)
    Image.fromarray(np.dstack([region, g * 255, soft * 255]).astype(np.uint8), "RGB").save(f"{out}/fins.png")

    # the pectoral fin, its own sprite from its base to its tip (drawn on top,
    # sculling, in index.html)
    pj = {}
    if "pectoral" in spec:
        p = spec["pectoral"]
        (bx, by), (tx, ty), pw = p["base"], p["tip"], p["width"]
        L = float(np.hypot(tx - bx, ty - by))
        ang = np.degrees(np.arctan2(ty - by, tx - bx))
        # drawn rather than cut out: under it the photo shows the body, which would move
        # with the fin. Like a real pectoral: a narrow base fanning out to a rounded
        # edge, a nearly clear membrane carrying fine darker rays, tinted like the
        # membrane of the other fins
        pw2, L2 = int(round(pw)), int(round(L))
        u = np.linspace(0, 1, L2)[None, :]
        v = np.linspace(-1, 1, pw2)[:, None]
        half = 0.2 + 0.8 * np.sqrt(np.clip(u, 0, 1))                      # fans out from the base
        edge = np.sqrt(np.clip(1 - v ** 2, 0, 1)) * 0.25 + 0.75            # rounded distal edge
        inside = np.clip((half - np.abs(v)) * pw2 / 3, 0, 1) * np.clip((edge - u) * L2 / 3, 0, 1)
        ang_r = np.arctan2(v * pw / 2, u * L + 2.0)                       # rays fan from the base
        rays = np.cos(ang_r * 18) ** 12
        tint = a[fin & (membrane > 0.5)][:, :3].mean(0) * 255 if (fin & (membrane > 0.5)).any() else np.array([200, 205, 210])
        s = np.zeros((pw2, L2, 4))
        s[..., :3] = np.clip(tint[None, None, :] * (1.0 - 0.35 * rays[..., None]), 0, 255)
        s[..., 3] = 255 * inside * (0.15 + 0.25 * rays) * np.clip(u / 0.08, 0, 1)
        Image.fromarray(s.astype(np.uint8), "RGBA").save(f"{out}/pect.png")
        pj = {"base": [(pad + bx) / cw, (pad + by) / ch], "len": L / cw, "width": pw / cw, "angle": ang}
    elif os.path.exists(f"{out}/pect.png"):
        os.remove(f"{out}/pect.png")
    ex, ey, er = spec.get("eye", [0, 0, 0])
    pj["eye"] = [(pad + ex) / cw, (pad + ey) / ch, er / cw]
    pj["outLen"] = float(gmax) / cw   # G = 1 in fins.png is this far from the body (plane units)
    json.dump(pj, open(f"{out}/pect.json", "w"))
else:
    for f in ("fins.png", "pect.png", "pect.json"):
        if os.path.exists(f"{out}/{f}"):
            os.remove(f"{out}/{f}")

canvas.save(f"{out}/tex.png")
# thickness from the distance transform at half res: of the body alone when the fins
# are known (fins are membranes), else of the whole silhouette
shape = Image.fromarray((bodym * 255).astype(np.uint8)) if spec is not None else canvas.getchannel("A")
d, n = steps(np.asarray(shape.resize((canvas.width // 2, canvas.height // 2))) > 128)
d = d / d.max()
t = Image.fromarray((d * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(2)).resize(canvas.size, Image.BILINEAR)
t.save(f"{out}/thick.png")
print(canvas.size, "erosion steps", n)
