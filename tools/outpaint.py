#!/usr/bin/env python3
"""Extend back_1 to the right with masked edit calls into one seamless panorama.

Each step feeds the rightmost half of the panorama so far plus an empty right half,
then cross-fades the new content in over a band to hide any drift in the kept half.
"""
import base64, io, json, os, uuid, urllib.request
from PIL import Image

RAW = os.path.join(os.path.dirname(__file__), "..", "assets", "raw")
OUT = os.path.join(RAW, "panorama.png")
STEPS = [
    "tall vallisneria and amazon sword plants, mossy rocks, open sandy water in the middle",
    "red and green stem plants with distant driftwood silhouettes",
    "dense ferns and tall plants fading into the dark right-hand corner of the tank",
]
PROMPT = ("Continue this photorealistic freshwater planted aquarium scene seamlessly to the right, "
          "matching lighting, water haze, colour, focus and plant scale exactly. The new part shows {}. "
          "No fish, no glass edges, no frame, no text.")
W, H, HALF, FADE = 1536, 1024, 768, 256

def edit(canvas, prompt):
    key = open(os.path.expanduser("~/.openai.key")).read().strip()
    buf = io.BytesIO(); canvas.save(buf, "PNG"); png = buf.getvalue()
    b = uuid.uuid4().hex
    parts = []
    for name, val in (("model", "gpt-image-1.5"), ("prompt", prompt), ("size", f"{W}x{H}"),
                      ("quality", "high"), ("output_format", "png")):
        parts.append(f'--{b}\r\nContent-Disposition: form-data; name="{name}"\r\n\r\n{val}\r\n'.encode())
    for field in ("image", "mask"):
        parts.append(f'--{b}\r\nContent-Disposition: form-data; name="{field}"; filename="{field}.png"\r\n'
                     f'Content-Type: image/png\r\n\r\n'.encode() + png + b"\r\n")
    parts.append(f"--{b}--\r\n".encode())
    req = urllib.request.Request("https://api.openai.com/v1/images/edits", b"".join(parts),
                                 {"Authorization": "Bearer " + key,
                                  "Content-Type": f"multipart/form-data; boundary={b}"})
    d = json.load(urllib.request.urlopen(req, timeout=600))
    return Image.open(io.BytesIO(base64.b64decode(d["data"][0]["b64_json"]))).convert("RGB")

pano = Image.open(os.path.join(RAW, "back_1.png")).convert("RGB")
for i, desc in enumerate(STEPS):
    canvas = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    canvas.paste(pano.crop((pano.width - HALF, 0, pano.width, H)), (0, 0))
    out = edit(canvas, PROMPT.format(desc))
    out.save(os.path.join(RAW, f"panorama_step{i}.png"))
    grown = Image.new("RGB", (pano.width + HALF, H))
    grown.paste(pano, (0, 0))
    base = pano.width - HALF
    # cross-fade the regenerated kept half over the last FADE px before the new content
    for x in range(HALF - FADE, W):
        t = min(1.0, (x - (HALF - FADE)) / FADE)
        col_new = out.crop((x, 0, x + 1, H))
        if t < 1.0:
            col_new = Image.blend(pano.crop((base + x, 0, base + x + 1, H)), col_new, t)
        grown.paste(col_new, (base + x, 0))
    pano = grown
    print(f"step {i}: {pano.width}px", flush=True)
pano.save(OUT)
