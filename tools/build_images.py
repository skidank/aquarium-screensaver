#!/usr/bin/env python3
"""Turn assets/raw/*.png into Roku-ready textures in images/aquarium/ (repo root) plus its assets.json.

Fish are cropped, scaled to their on-screen length and split into a body and a tail
texture (same canvas size, so they stack) with a feathered overlap at the joint.
"""
import glob, json, math, os
import numpy as np
from PIL import Image, ImageFilter

ROOT = os.path.join(os.path.dirname(__file__), "..")
RAW = os.path.join(ROOT, "assets", "raw")
OUT = os.path.join(ROOT, "..", "images", "aquarium")

# name: (length px at full scale, tail fraction of length)
FISH = {
    "neon_tetra": (80, 0.28), "guppy": (100, 0.42),
    "betta": (170, 0.38), "clown_loach": (190, 0.24), "angelfish": (190, 0.30),
    "discus": (200, 0.20),
}
# name: (axis, px) - decor is scaled so that axis ("w" or "h") has that size
DECOR = {
    "driftwood_large": ("w", 900), "driftwood_small": ("h", 320), "rock_large": ("h", 380),
    "rock_medium": ("h", 250), "rock_cluster": ("w", 210), "moss_rock": ("w", 420),
    "amazon_sword": ("h", 440), "java_fern": ("h", 370), "vallisneria": ("h", 680),
    "anubias": ("h", 180),
}

WATER = np.array([38, 92, 98], float)

# The tank's light: clear tropical water, slightly blue. Scenery (background,
# decor, gravel) goes through tropical() last: the colour matrix takes the
# yellow out (less red, green leaning toward cyan, more blue), then a gamma
# lift brightens the mid-tones without clipping the highlights. Fish don't:
# their sheets come from fish3d with their own lighting.
TROPICAL = np.array([[0.90, 0.06, 0.00],
                     [0.00, 0.94, 0.08],
                     [0.00, 0.10, 1.04]])
LIFT = 1.18

def tropical(rgb):
    rgb = np.clip(rgb @ TROPICAL.T, 0, 255)
    return 255 * (rgb / 255) ** (1 / LIFT)

def grade(im, haze, sat=1.0):
    """Pull colours toward the water tone so sprites sit in the hazy tank."""
    a = np.asarray(im).astype(float)
    rgb = a[..., :3]
    grey = rgb.mean(-1, keepdims=True)
    rgb = grey + (rgb - grey) * sat
    a[..., :3] = np.clip(rgb * (1 - haze) + WATER * haze, 0, 255)
    return Image.fromarray(a.astype(np.uint8), im.mode)

def crop(im):
    return im.crop(im.getchannel("A").point(lambda a: 255 if a > 8 else 0).getbbox())

def ramp(w, h, x0, x1):
    """Alpha mask rising 0 -> 1 between columns x0 and x1."""
    xs = np.clip((np.arange(w) - x0) / max(1, x1 - x0), 0, 1)
    return np.tile(xs, (h, 1))

# Fin zones for clear_fins: rows further than this fraction of the height from
# the body's centre line, plus everything behind the tail joint.
FIN_BAND = {"neon_tetra": 0.30, "angelfish": 0.22}

def clear_fins(im, name, tail_frac):
    """Make bright, unsaturated fin pixels translucent, leaving the silver body alone."""
    a = np.asarray(im).astype(float) / 255
    h, w = a.shape[:2]
    rows = np.arange(h)
    cy = (a[..., 3].sum(1) * rows).sum() / a[..., 3].sum()
    zone = (np.abs(rows - cy)[:, None] > FIN_BAND[name] * h) | (np.arange(w)[None, :] < tail_frac * w)
    mx, mn = a[..., :3].max(-1), a[..., :3].min(-1)
    fin = zone & (mx > 0.72) & ((mx - mn) / np.maximum(mx, 1e-3) < 0.14)
    a[..., 3] = np.where(fin, a[..., 3] * 0.45, a[..., 3])
    return Image.fromarray((a * 255).astype(np.uint8), "RGBA")

def fish(name, length, tail_frac, meta):
    im = crop(Image.open(os.path.join(RAW, f"fish_{name}.png")).convert("RGBA"))
    if name in FIN_BAND:
        im = clear_fins(im, name, tail_frac)
    h = round(im.height * length / im.width)
    im = grade(im.resize((length, h), Image.LANCZOS), 0.08)
    pad = 4  # keep the rotated tail from clipping at the texture edge
    canvas = Image.new("RGBA", (length + 2 * pad, h + 2 * pad))
    canvas.paste(im, (pad, pad))
    w, hh = canvas.size
    cut = pad + round(length * tail_frac)
    feather = max(2, round(length * 0.04))
    arr = np.asarray(canvas).astype(float)
    body, tail = arr.copy(), arr.copy()
    body[..., 3] *= ramp(w, hh, cut - feather, cut + feather)
    tail[..., 3] *= 1 - ramp(w, hh, cut + feather, cut + feather + 1)
    # Mirrored "_l" copies for swimming left; negative scale doesn't flip
    # images in brs-engine and isn't something to rely on on devices either.
    # the channel only ships the flat textures for a fish with no 3D sheet
    has_sheet = os.path.exists(os.path.join(ROOT, "assets", "sheets", name + ".json"))
    for part, px in (("body", body), ("tail", tail)):
        if has_sheet:  # drop any stale flat textures so they aren't shipped
            for f in (f"fish_{name}_{part}.png", f"fish_{name}_{part}_l.png"):
                if os.path.exists(os.path.join(OUT, f)):
                    os.remove(os.path.join(OUT, f))
            continue
        im = Image.fromarray(px.astype(np.uint8))
        im.save(os.path.join(OUT, f"fish_{name}_{part}.png"))
        im.transpose(Image.FLIP_LEFT_RIGHT).save(os.path.join(OUT, f"fish_{name}_{part}_l.png"))
    col = arr[:, cut, 3]
    py = float((col * np.arange(hh)).sum() / col.sum()) if col.sum() else hh / 2
    meta["fish"][name] = {"w": w, "h": hh, "px": cut, "py": round(py, 1)}

# Decor is studio-lit; darken it to the tank's light level. Rocks and wood need more.
EXPOSURE = {"rock_large": 0.68, "rock_medium": 0.72, "rock_cluster": 0.75, "moss_rock": 0.85,
            "driftwood_large": 0.75, "driftwood_small": 0.75, "anubias": 0.66}
SATURATION = {"driftwood_large": 0.6, "driftwood_small": 0.6, "anubias": 0.6}
FOG = np.array([42, 104, 140], float)
NEAR = ("vallisneria", "java_fern", "amazon_sword")  # also drawn out of focus against the glass

def tone(rgb, exposure, sat, haze, light_bottom=1.0):
    """Desaturate, darken (optionally more toward the bottom) and haze toward the water."""
    grey = rgb.mean(-1, keepdims=True)
    rgb = grey + (rgb - grey) * sat
    light = np.linspace(1.0, light_bottom, rgb.shape[0])[:, None, None]
    return tropical(np.clip(rgb * exposure * light * (1 - haze) + FOG * haze, 0, 255))

def underwater(im, exposure, sat, haze, blur=0):
    """Lit from above (darker toward the base), desaturated and hazed toward the water;
    the alpha edge is pulled in a little to drop the light cut-out fringe."""
    if blur:
        im = im.filter(ImageFilter.GaussianBlur(blur))
    a = np.asarray(im).astype(float)
    a[..., :3] = tone(a[..., :3], exposure, sat, haze, 0.78)
    alpha = Image.fromarray(a[..., 3].astype(np.uint8)).filter(ImageFilter.GaussianBlur(0.8))
    a[..., 3] = np.clip((np.asarray(alpha).astype(float) - 38) / 217, 0, 1) * 255
    return Image.fromarray(a.astype(np.uint8), "RGBA")

# Decor the engine draws mirrored while swaying (rotated, where a negative scale
# doesn't flip on the device): only these get a mirrored "_l" copy; still pieces
# are mirrored at draw time (aqDecor).
SWAY_MIRRORED = {"decor_vallisneria"}

def save_pair(im, name):
    """Save a texture, plus its mirrored "_l" copy if it is drawn mirrored while swaying."""
    im.save(os.path.join(OUT, f"{name}.png"))
    if name in SWAY_MIRRORED or name.endswith("_near"):
        im.transpose(Image.FLIP_LEFT_RIGHT).save(os.path.join(OUT, f"{name}_l.png"))

def decor(name, axis, size, meta):
    im = crop(Image.open(os.path.join(RAW, f"decor_{name}.png")).convert("RGBA"))
    s = size / (im.width if axis == "w" else im.height)
    im = im.resize((round(im.width * s), round(im.height * s)), Image.LANCZOS)
    save_pair(underwater(im, EXPOSURE.get(name, 0.82), SATURATION.get(name, 0.7), 0.30), f"decor_{name}")
    if name in NEAR:
        # heavily blurred, so half resolution loses nothing (meta keeps the full size)
        near = underwater(im, 0.6, 0.7, 0.10, blur=5)
        save_pair(near.resize((im.width // 2, im.height // 2), Image.LANCZOS), f"decor_{name}_near")
        meta["decor"][name + "_near"] = {"w": im.width, "h": im.height}
    meta["decor"][name] = {"w": im.width, "h": im.height}

def background(meta):
    # Scaled to 1250 tall so it is wider (parallax ~0.72, a tank rather than a pond);
    # keep the underside of the water surface, crop the floor the gravel hides anyway.
    pano = Image.open(os.path.join(RAW, "panorama.png")).convert("RGB")
    pano = pano.resize((round(pano.width * 1250 / pano.height), 1250), Image.LANCZOS)
    pano = pano.crop((0, 20, pano.width, 1100)).filter(ImageFilter.GaussianBlur(2.5))
    a = np.asarray(pano).astype(float)
    pano = Image.fromarray(tropical(a * 0.92 + np.array([60, 125, 165]) * 0.08).astype(np.uint8))
    tiles = 3
    tw = math.ceil(pano.width / tiles)
    overlap = 4
    # Saved at half resolution (it is blurred anyway); the posters draw it full size.
    for i in range(tiles):
        t = pano.crop((i * tw, 0, min(pano.width, (i + 1) * tw + overlap), 1080))
        t.resize((t.width // 2, t.height // 2), Image.LANCZOS).save(
            os.path.join(OUT, f"bg_{i}.jpg"), quality=90)
    meta["bg"] = {"w": pano.width, "h": 1080, "tiles": tiles, "tileW": tw, "overlap": overlap}

def gravel(meta):
    # Fine grain (photos at 0.4 scale) from both gravel photos joined side by side,
    # so the tile is wide enough not to visibly repeat.
    h, band = 230, 120
    parts = []
    for f in ("gravel_1", "gravel_2"):
        im = Image.open(os.path.join(RAW, f + ".png")).convert("RGB")
        im = im.resize((614, 410), Image.LANCZOS).crop((0, 410 - h, 614, 410))
        # matched to the graded rocks; flat light, since the bottom of the strip is nearest
        parts.append(tone(np.asarray(im).astype(float), 0.55, 0.65, 0.30))
    t = np.linspace(0, 1, band)[None, :, None]
    a = np.concatenate([parts[0][:, :-band], parts[0][:, -band:] * (1 - t) + parts[1][:, :band] * t,
                        parts[1][:, band:]], axis=1)
    w = a.shape[1]
    # wrap horizontally: blend the right edge into a copy of the left edge
    a[:, w - band:] = a[:, w - band:] * (1 - t) + a[:, :band] * t
    a = a[:, band:]  # the blended end now leads straight into column 0
    # top edge undulates (sines with whole periods per tile, so it still tiles)
    W = a.shape[1]
    x = np.arange(W) * 2 * np.pi / W
    bump = 0.5 + (0.5 * np.sin(2 * x) + 0.3 * np.sin(5 * x + 1) + 0.2 * np.sin(9 * x + 2)) / 2
    alpha = np.clip((np.arange(h)[:, None] - 25 * bump[None, :]) / 60.0, 0, 1)
    out = np.dstack([a, alpha * 255]).astype(np.uint8)
    Image.fromarray(out, "RGBA").save(os.path.join(OUT, "gravel.png"))
    meta["gravel"] = {"w": out.shape[1], "h": h}

def worley_edge(n, cells, seed):
    """Distance to the nearest Voronoi edge (in cell units) on a tileable n x n grid."""
    rng = np.random.default_rng(seed)
    pts = rng.random((cells, cells, 2))
    ys, xs = np.mgrid[0:n, 0:n] * cells / n
    cx, cy = xs.astype(int), ys.astype(int)
    d = []
    for ox in (-1, 0, 1):
        for oy in (-1, 0, 1):
            gx, gy = cx + ox, cy + oy
            p = pts[gy % cells, gx % cells]
            d.append(np.hypot(gx + p[..., 0] - xs, gy + p[..., 1] - ys))
    d = np.sort(np.stack(d), axis=0)
    return d[1] - d[0]

def caustics():
    """Tileable caustic net, white on transparent: fine bright lines plus a softer coarse
    octave, broken up by a low-frequency cloud so it never reads as a grid."""
    n = 1024
    fine = np.clip(1 - worley_edge(n, 14, 7) / 0.07, 0, 1) ** 1.5
    soft = np.clip(1 - worley_edge(n, 7, 11) / 0.14, 0, 1) ** 1.5 * 0.6
    u = np.arange(n) * 2 * np.pi / n
    cloud = np.sin(u)[None, :] + np.sin(2 * u + 1)[:, None] + 0.6 * np.sin(u[None, :] * 3 + u[:, None] * 2)
    cloud = 0.4 + 0.6 * (cloud - cloud.min()) / (cloud.max() - cloud.min())
    lines = np.clip(fine + soft, 0, 1) * cloud
    img = np.zeros((n, n, 4), np.uint8)
    img[..., :3] = 255
    img[..., 3] = (lines * 255).astype(np.uint8)
    # blur a 3x3 tiling and keep the centre so the blur wraps and the tile stays seamless
    big = Image.fromarray(np.tile(img, (3, 3, 1)), "RGBA").filter(ImageFilter.GaussianBlur(1.2))
    tile = big.crop((n, n, 2 * n, 2 * n))
    # same pattern fading in over its top 30%, for the strip lying across the substrate
    t = np.asarray(tile).copy()
    t[..., 3] = (t[..., 3] * np.clip(np.arange(n) / (0.3 * n), 0, 1)[:, None]).astype(np.uint8)
    # only ever drawn at half size, and only rows 60..300 of that: above, the fade-in
    # is under 1 % once drawn; below, the strip is off the bottom of the screen
    half = Image.fromarray(t, "RGBA").resize((n // 2, n // 2), Image.LANCZOS)
    half.crop((0, 60, n // 2, 300)).save(os.path.join(OUT, "caustics_strip.png"))

def bubble():
    n = 32
    ys, xs = (np.mgrid[0:n, 0:n] + 0.5) / n * 2 - 1
    r = np.sqrt(xs ** 2 + ys ** 2)
    rim = np.clip(1 - np.abs(r - 0.85) / 0.15, 0, 1)
    hl = np.clip(1 - np.hypot(xs + 0.35, ys + 0.35) / 0.25, 0, 1)
    alpha = np.clip(rim * 0.85 + hl + (r < 0.85) * 0.12, 0, 1) * (r < 1)
    img = np.zeros((n, n, 4), np.uint8)
    img[..., :3] = 235
    img[..., 3] = (alpha * 255).astype(np.uint8)
    Image.fromarray(img, "RGBA").save(os.path.join(OUT, "bubble.png"))

def ray():
    w, h = 160, 540
    xs = np.linspace(-1, 1, w)[None, :]
    ys = np.linspace(0, 1, h)[:, None]
    alpha = np.exp(-(xs / (0.35 + 0.5 * ys)) ** 2) * (1 - ys) ** 2
    img = np.zeros((h, w, 4), np.uint8)
    img[..., :3] = (220, 245, 255)
    img[..., 3] = (alpha * 255).astype(np.uint8)
    Image.fromarray(img, "RGBA").save(os.path.join(OUT, "ray.png"))

def shadow():
    """Soft dark ellipse placed under heavy decor where it meets the gravel."""
    w, h = 256, 64
    ys, xs = np.mgrid[0:h, 0:w]
    r = np.hypot((xs + 0.5) / w * 2 - 1, (ys + 0.5) / h * 2 - 1)
    img = np.zeros((h, w, 4), np.uint8)
    img[..., 3] = (np.clip(1 - r, 0, 1) ** 1.5 * 255).astype(np.uint8)
    Image.fromarray(img, "RGBA").save(os.path.join(OUT, "shadow.png"))

def vignette():
    # quarter size: a smooth gradient, drawn 4x (alpha within 2/255 of half size)
    w, h = 480, 270
    ys, xs = np.mgrid[0:h, 0:w]
    nx, ny = xs / w * 2 - 1, ys / h * 2 - 1
    alpha = np.clip((np.hypot(nx * 0.9, ny) - 0.55) / 0.9, 0, 1) ** 1.6 * 0.75
    img = np.zeros((h, w, 4), np.uint8)
    img[..., :3] = (0, 10, 30)
    img[..., 3] = (alpha * 255).astype(np.uint8)
    Image.fromarray(img, "RGBA").save(os.path.join(OUT, "vignette.png"))

def sheets(meta):
    """3D sprite sheets made by aquarium/tools/fish3d/build.sh, which writes each sheet
    straight to images/aquarium/sheet_<name>.png; they replace the flat body+tail."""
    meta["sheets"] = {}
    for js in sorted(glob.glob(os.path.join(ROOT, "assets", "sheets", "*.json"))):
        name = os.path.basename(js)[:-5]
        meta["sheets"][name] = json.load(open(js))

if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    meta = {"fish": {}, "decor": {}}
    for n, (length, tf) in FISH.items():
        fish(n, length, tf, meta)
    for n, (axis, size) in DECOR.items():
        decor(n, axis, size, meta)
    background(meta)
    gravel(meta)
    sheets(meta)
    caustics(); bubble(); ray(); shadow(); vignette()
    with open(os.path.join(OUT, "assets.json"), "w") as f:
        json.dump(meta, f, indent=1)
    print(json.dumps(meta))
