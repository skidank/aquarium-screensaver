#!/usr/bin/env python3
"""Generate or edit raw fish art with the OpenAI Images API (assets/raw/fish_*.png).

  gen_art.py gen  OUT_PREFIX PROMPT_FILE [-n 2]           -> OUT_PREFIX_1.png ...
  gen_art.py edit OUT.png    PROMPT_FILE --image IN.png [--matte ORIG.png]  -> OUT.png

The prompt file is plain text. Record every prompt you use in assets/raw/prompts.md.
Key: ~/.openai.key (a bare key or KEY=value; never print it or commit it).
Model: gpt-image-1.5 made the first species but is retired; gpt-image-2 can't do a
transparent background; gpt-image-2.6-sunburst can (it rejects input_fidelity).
Edits come back with a faint halo / black corners in alpha: --matte ORIG.png limits
the edit's alpha to the original's (min); needs Pillow + numpy (python3.14 here).
"""
import argparse, base64, json, os, uuid, urllib.error, urllib.request

MODEL = "gpt-image-2.6-sunburst"
API = "https://api.openai.com/v1/images/"


def key():
    line = open(os.path.expanduser("~/.openai.key")).read().strip().splitlines()[0]
    return line.split("=", 1)[-1].strip().strip("'\"")


def post(url, body, ctype):
    req = urllib.request.Request(url, data=body, headers={"Authorization": "Bearer " + key(), "Content-Type": ctype})
    try:
        return json.load(urllib.request.urlopen(req, timeout=600))
    except urllib.error.HTTPError as e:
        raise SystemExit(e.read().decode()[:800])
    except (urllib.error.URLError, TimeoutError) as e:
        raise SystemExit(f"request failed ({e}); a paid request may have completed without output")


def multipart(fields, files):
    b = uuid.uuid4().hex
    out = b""
    for k, v in fields.items():
        out += f'--{b}\r\nContent-Disposition: form-data; name="{k}"\r\n\r\n{v}\r\n'.encode()
    for k, path in files.items():
        out += (f'--{b}\r\nContent-Disposition: form-data; name="{k}"; filename="{os.path.basename(path)}"\r\n'
                "Content-Type: image/png\r\n\r\n").encode() + open(path, "rb").read() + b"\r\n"
    return out + f"--{b}--\r\n".encode(), "multipart/form-data; boundary=" + b


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("mode", choices=["gen", "edit"])
    ap.add_argument("out")
    ap.add_argument("prompt_file")
    ap.add_argument("--image")
    ap.add_argument("--matte")
    ap.add_argument("-n", type=int, default=2)
    ap.add_argument("--model", default=MODEL)
    ap.add_argument("--force", action="store_true", help="overwrite existing output files")
    a = ap.parse_args()
    outs = [f"{a.out}_{i + 1}.png" for i in range(a.n)] if a.mode == "gen" else [a.out]
    if not a.force and any(os.path.exists(o) for o in outs):
        raise SystemExit("output exists (use --force): " + ", ".join(o for o in outs if os.path.exists(o)))
    if a.matte:  # before the paid request, so a missing Pillow/numpy can't waste it
        import numpy as np
        from PIL import Image
    prompt = open(a.prompt_file).read().strip()
    common = {"model": a.model, "prompt": prompt, "size": "1536x1024", "background": "transparent", "quality": "high"}
    if a.mode == "gen":
        r = post(API + "generations", json.dumps({**common, "output_format": "png", "n": a.n}).encode(), "application/json")
        for i, x in enumerate(r["data"]):
            open(f"{a.out}_{i + 1}.png", "wb").write(base64.b64decode(x["b64_json"]))
    else:
        if not a.image:
            raise SystemExit("edit needs --image")
        r = post(API + "edits", *multipart(common, {"image": a.image}))
        open(a.out, "wb").write(base64.b64decode(r["data"][0]["b64_json"]))
        if a.matte:
            im = Image.open(a.out).convert("RGBA")
            ma = np.asarray(Image.open(a.matte).convert("RGBA").getchannel("A").resize(im.size, Image.LANCZOS))
            im.putalpha(Image.fromarray(np.minimum(np.asarray(im.getchannel("A")), ma)))
            im.save(a.out)
    print("ok", len(r["data"]))


if __name__ == "__main__":
    main()
