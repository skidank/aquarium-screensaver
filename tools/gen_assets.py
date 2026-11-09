#!/usr/bin/env python3
"""Generate raw art via the OpenAI image API. Skips files that already exist.

Usage: aquarium/tools/gen_assets.py [name ...]   (no names = everything)
"""
import base64, json, os, sys, urllib.request
from concurrent.futures import ThreadPoolExecutor

MODEL = "gpt-image-1.5"
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "raw")

FISH = ("Photorealistic aquarium photograph, exact side profile of a single {}, facing right, "
        "entire body and full tail fin in frame with margin, sharp focus, soft natural lighting. "
        "Fins are thin and translucent where the real species' fins are. "
        "Isolated on a fully transparent background, no shadow, no water, no bubbles, no text.")
DECOR = ("Photorealistic aquarium decor photograph of {}, viewed straight on from the front at tank level, "
         "entire object in frame, base sitting flat on the bottom edge, natural lighting. "
         "Isolated on a fully transparent background, no shadow, no water, no gravel, no text.")
BACK = ("Photorealistic wide view through the glass of a large freshwater planted aquarium, {}. "
        "Dim soft-focus depth, gentle blue-green water haze, light filtering from above. "
        "No fish, no glass reflections, no frame, no text.")

ASSETS = {
    # fish (transparent sprites)
    "fish_neon_tetra":   (FISH.format("neon tetra (Paracheirodon innesi) with clear nearly invisible fins"), True),
    "fish_angelfish":    (FISH.format("silver freshwater angelfish (Pterophyllum scalare) with long trailing fins and black vertical bars"), True),
    "fish_discus":       (FISH.format("turquoise and red discus fish (Symphysodon)"), True),
    "fish_betta":        (FISH.format("male royal blue and red betta splendens with long flowing fins"), True),
    "fish_guppy":        (FISH.format("male fancy guppy with a large orange and blue patterned tail"), True),
    "fish_corydoras":    (FISH.format("bronze corydoras catfish (Corydoras aeneus) with barbels"), True),
    "fish_pleco":        (FISH.format("bristlenose pleco (Ancistrus) catfish, dark brown with pale spots"), True),
    "fish_clown_loach":  (FISH.format("clown loach (Chromobotia macracanthus), orange with three black bands"), True),
    # decor (transparent sprites)
    "decor_driftwood_large": (DECOR.format("a large gnarled branching piece of aquarium driftwood, spreading wide, about twice as wide as tall"), True),
    "decor_driftwood_small": (DECOR.format("a small twisted piece of spider wood driftwood"), True),
    "decor_rock_large":  (DECOR.format("a large jagged grey dragon stone (ohko) rock"), True),
    "decor_rock_medium": (DECOR.format("a medium rounded grey seiryu stone with natural veins"), True),
    "decor_rock_cluster":(DECOR.format("a small cluster of three smooth river pebbles"), True),
    "decor_moss_rock":   (DECOR.format("a rock covered in lush green java moss"), True),
    "decor_amazon_sword":(DECOR.format("a lush amazon sword plant (Echinodorus) with broad green leaves, roots hidden"), True),
    "decor_java_fern":   (DECOR.format("a java fern plant (Microsorum pteropus) with long dark green leaves"), True),
    "decor_vallisneria": (DECOR.format("a tall clump of vallisneria grass with long thin ribbon leaves, very tall and narrow"), True),
    "decor_anubias":     (DECOR.format("a compact anubias nana plant with dark glossy rounded leaves"), True),
    # background panels (opaque; stitched into a panorama)
    "back_1": (BACK.format("left end of the tank: tall dense green stem plants and a dark corner"), False),
    "back_2": (BACK.format("background of tall vallisneria and amazon swords swaying, open water in the foreground"), False),
    "back_3": (BACK.format("background of red and green stem plants and distant driftwood silhouettes, open water in the foreground"), False),
    "back_4": (BACK.format("right end of the tank: dense ferns and tall plants fading into a dark corner"), False),
    "gravel_1": ("Photorealistic close-up of natural fine brown and tan aquarium gravel substrate seen from a low front angle, "
                 "filling the entire frame edge to edge, evenly lit from above, underwater tint, no plants, no objects, no text.", False),
    "gravel_2": ("Photorealistic close-up of natural fine brown and tan aquarium gravel with a few small dark pebbles, "
                 "seen from a low front angle, filling the entire frame edge to edge, underwater tint, no plants, no text.", False),
}

def gen(name):
    path = os.path.join(OUT, name + ".png")
    if os.path.exists(path):
        return f"skip {name}"
    prompt, transparent = ASSETS[name]
    body = {"model": MODEL, "prompt": prompt, "size": "1536x1024", "quality": "high",
            "output_format": "png", "background": "transparent" if transparent else "opaque"}
    key = open(os.path.expanduser("~/.openai.key")).read().strip()
    req = urllib.request.Request("https://api.openai.com/v1/images/generations", json.dumps(body).encode(),
                                 {"Authorization": "Bearer " + key, "Content-Type": "application/json"})
    try:
        d = json.load(urllib.request.urlopen(req, timeout=600))
    except urllib.error.HTTPError as e:
        return f"FAIL {name}: {e.read().decode()[:300]}"
    with open(path, "wb") as f:
        f.write(base64.b64decode(d["data"][0]["b64_json"]))
    return f"ok   {name} ({d['usage']['output_tokens']} tok)"

if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    names = sys.argv[1:] or list(ASSETS)
    with ThreadPoolExecutor(6) as pool:
        for line in pool.map(gen, names):
            print(line, flush=True)
