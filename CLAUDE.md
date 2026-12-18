# CLAUDE.md — aquarium-screensaver

Guidance for working in this repo. Read this before editing.

## What it is

**Aquarium**, a Roku screensaver: a slowly panning, photoreal tropical fish tank
whose fish swim in 3D (seen from every angle), drawn with the Roku 2D API. It's
a standalone **screensaver-only sideload package** — no app, no `Main()`.

Target device: **Roku Ultra 4660X** (Roku OS 16). Current version: **0.5**
(`manifest`: `major_version`/`minor_version`/`build_version`).

History: it began inside another Roku channel (an NVR clip browser), sharing
one package with that app, until Roku OS 16 stopped listing a sideloaded
screensaver from a package that also has an app. It was split into this repo
on 2026-11-13 with its git history (`git filter-repo`; `aquarium/` moved to the
root).

**Roku OS 16 rule (why this is its own package):** a sideloaded screensaver is
listed under Settings → Theme → Screensavers only when the package is nothing
but a screensaver — no `title=`, no `Main()` (Roku's docs: "Only standalone
screensaver apps are permitted"). A Roku holds one sideloaded package at a time.

## Layout

```
manifest              # screensaver_title=Aquarium; no title=, no Main (OS 16 rule)
source/screensaver.brs # RunScreenSaver: the frame loop + pacing
source/aq_scene.brs    # asset loading, layers, decor/effects draw list, camera
source/aq_fish.brs     # sprite sheets, fish state, steering, mirroring, fish draw
source/aq_util.brs     # maths + small Draw2D helpers
images/aquarium/       # textures + assets.json (built by the pipeline, committed)
Makefile               # pipeline, preview, bench, package, install, watch
DESIGN-3D.md           # design and history (behaviour rules from real footage)
assets/                # raw AI-generated art (assets/raw) + sheet metadata (assets/sheets)
tools/                 # build_images.py, fish3d/ (three.js renderer, pack.py), emulator/, device/
build/                 # outputs (gitignored): the sideload zip, emulator, renders
```

Only `manifest`, `source/` and `images/` go into the sideload zip
(`make package` → `build/aquarium-screensaver.zip`).

`RunScreenSaver()` in `source/screensaver.brs`; it runs in its own context
(debug console port **8087**). Its channel art is
`images/aquarium/icon_focus_*.png` (`make icon`, composed from the tank's own
textures). Design and history: `DESIGN-3D.md`.

## How it works

- **Engine: the 2D API, not SceneGraph.** One double-buffered `roScreen`; every
  frame the loop in `screensaver.brs` draws the scene back to front
  (`aq_scene.brs` `aqDraw`: background, far fish, mid layer, near layer,
  vignette), then advances the fish while the GPU works, then `SwapBuffers`.
  Everything is `aq`-prefixed (from when this shared one scope with the NVR
  app; kept so the code can drop into another channel). Fish move in 3D (`aq_fish.brs` documents the model): yaw picks a view
  row of the sprite sheet (15 views over −90..90°, crowded toward head-on and
  tail-on, stretched between views so turns are continuous; `aqView` picks
  the row by width, or by angle when two views are about as wide, or the end
  views are never drawn and the mirror switch at 90° jumps a view); pitch/bank
  are draw-time rotation; depth is scale + perspective + fog alpha. Species
  with `blend: true` (betta, discus, guppy, clown loach) blend each swim frame into the next
  while their live frame rate (frames × beat) is under 24/s (opaque under, next
  frame fading in on top, in quarter steps), or the picture steps visibly. A
  faded fish's under frame is faded to a(1-u)/(1-au) so the pair covers
  exactly a (drawn at a, it flickered). The angelfish never blends: any blend
  of two frames shows both where they differ, and its filaments and
  see-through fins differ so much that the double snapping back reads as
  flicker. Discus, angelfish, betta and clown loach (`xfade`) fade the old view out over the
  new one for 150 ms at each view switch (on the device a big near fish's
  turn otherwise stepped between views); only while switching, so a fish held
  between views is never a double exposure. A mirrored old view is shown from
  the slot that still holds it, not re-copied (re-copying cost ~30 skipped
  copies/s and 2 fps at busy moments). The fade fraction stays under 1: the
  pair's cover formula divides by 1 − au (a crash on the device).
- **Species:** neon tetra, guppy, betta, angelfish, discus, clown loach. The
  corydoras and pleco were dropped (2026-11-12: barely noticed at the bottom);
  their ~11 MB went to the clown loach's 12 frames and mirrored sheet, so free
  memory stayed ~24.7 MB (39.5 MB after the per-cell crop). Their raw art, `fins.json` outlines and `aq_fish.brs`
  history remain to bring them back.
- **Darting** (`aqDart` in `aq_fish.brs`): every so often a lone fish or a
  whole school bursts off a little off its heading (species `dart`: mean
  interval, peak speed, burst time), then glides; the tail beat during a burst
  is capped at ~40 live frames/s, or the cruising cap where that is higher (`beatMax`). To judge
  it: `make preview DARTDEMO=1` (or `make install DARTDEMO=1`) turns random
  darts off and makes each species dart in turn every 6 s, named on screen.
- **Positions are whole pixels:** ifDraw2D takes Integer x, y, so a slow
  fish moves in 1 px steps; at the slowest near fish that's still above 6 Hz,
  below what reads as stepping. No sub-pixel trick is available.
- **Behaviour rules:** `DESIGN-3D.md` "Behaviour rules (from real
  footage)" lists how each species must look and move; check changes against
  it and flag a direction that conflicts (the user may override, then update it).
- **Realistic swimming** (angelfish, discus; matched to real footage): the body
  stays nearly rigid, the dorsal/anal fins ripple (a wave running to the
  tail), the tail sweeps, the pectorals scull, eyes are raised domes so a fish
  facing the camera shows both. `tools/fish3d/fins.json` outlines the
  body, tail, pectoral and eye per species; `prep.py` makes the fin map and a
  drawn pectoral (nearly clear, fine rays); `index.html` moves them; the motion
  is a query string per species in `Makefile`. Any motion must obey
  mirror(pose(p)) = pose(p + ½): lateral waves at odd harmonics of the beat,
  pectoral strokes (both sides together) an even number per cycle, edge
  flutter at 3× the beat. They have 16 frames a cycle (two pectoral strokes
  stepped at 8) at cell scale 1.0. The betta gets the same treatment for its
  long fins, which flow like cloth (`finOut`/`caudOut`: the wave runs out along
  the rays; `frill`: the edges flutter), its tail motion blended in by position
  along the body only (`caudal` y range open, `caudalBlur` wide, or the
  boundary shows as a seam), a flatter body (`tpow`), 12 frames. The guppy
  likewise: fan tail swaying and rippling, dorsal waving, 8 frames. The clown loach:
  rear-body bend into a strong tail beat, its opaque red pectorals cut from the
  photo (`pectoral.cut`, the photo under them filled) paddling wide, 12
  frames, and a whole mirrored sheet (`aqPreMirrored`: four fast-beating fish
  were the biggest mirror-copy load).
- **Raw art** (`assets/raw/fish_*.png`): generated with the OpenAI Images API
  by `tools/gen_art.py` (key in `~/.openai.key`): 1536x1024, transparent
  background, side view, head right, fins flat in the image plane, even
  symmetric light. The first species used `gpt-image-1.5` (retired); now
  `gpt-image-2.6-sunburst` (`gpt-image-2` can't do transparency). Record each
  prompt in `assets/raw/prompts.md` (it has the template). A pectoral that
  covers the flank needs its own image: an edit of the photo with the fin
  removed (the body) and one with only the fin, each edit's alpha limited to
  the original's (`gen_art.py edit --matte`) to drop its halo; `prep.py` has
  no code yet for drawing such a fin as its own sprite.
- **The model is two shells** (`index.html`: the photo on a near and a far
  side, puffed by a thickness map) meeting along the outline. Three things keep
  that seam from showing (head-on, tail-on, over the back): every species has a
  body outline in `fins.json`, so only the body is puffed and fins are thin
  membranes (puffed fins split into two fans with a gap between); `prep.py`
  firms the cut-out's soft alpha edge near the body (fins keep their soft
  edges) and fills its colour from just inside, and lets the fin displacement
  run on past the alpha edge (cut off there, the fin edge stood up as a dark
  stair-stepped wall);
  `index.html` gives both shells one normal in a band at the rim (else the
  shading creases); and `pack.py` fills true holes of a few px inside each
  rendered frame (not see-through membrane). `pectoral` in `fins.json` is optional (the pleco kept its own).
- **Running it on the device:** the package has no `Main`, so it can't be
  launched as an app; it runs when the Roku starts it (idle timer, or Settings →
  Theme → Screensavers → Preview). Watch it on console **8087** (`make watch`).
  ECP `keypress/Home` exits. `aqProfile()` in `aq_scene.brs` (off by default)
  prints per-section ms/frame next to the 5 s `aquarium fps` line. (While it lived
  in the NVR channel, a `launch/dev?aquarium=1` hook started it through that
  app's `Main`; gone with the split.)
- **Device rules for `DrawTransformedObject`** (measured on the 4660X; brs-engine
  differs, so the emulator can't catch these):
  - **Positive scales only at θ ≠ 0.** With a negative scaleX and any non-zero
    angle the device turns the sprite 180° (upside down) instead of mirroring
    it, and ignores the sign of scaleY. At exactly θ = 0 both signs are honoured
    on device and emulator.
  - So mirrored (left-facing) fish are never mirrored at draw time: each fish of
    a species without a whole mirrored sheet owns a small bitmap holding the
    mirror image of its current cell, made at θ = 0 with alpha off when the cell
    changes, and is drawn from it with positive scales (`aqMirrored`). Copies
    are budgeted per second, not per frame (3 a frame at 60 fps, 6 at 30:
    16-frame species need one per swim frame; the near fish, drawn last, get
    one more on top), or the frames go stale. The
    fish are drawn back to front, so a starved budget hits the near fish last
    and worst (measured: up to 85 copies/s skipped, a visible stutter on near
    discus and angelfish turns); the far and back-mid groups (`coarse`)
    therefore step through every other frame of a 16-frame cycle (not
    12: a distant betta's 6 frames stepped visibly), far group only (the
    back-mid group's big fish stepped at 5-14 fps), and only while a fish's
    live frame rate is 18/s or more (14 to switch back: a resting far
    angelfish or discus otherwise showed 4-6 pictures a second), which
    kept skips under ~10/s (0/s measured 2026-11-12, with the near fish's
    extra copy). The `aquarium fps` line prints copies and skips
    per second; a view-row change always
    copies. A blending fish has **one mirror bitmap per blend slot** — sharing
    one made the pleco see-through. Small fast-beating species
    (`aqPreMirrored`) get a whole mirrored copy of their sheet at load instead.
  - Test any sign/flip question with an **asymmetric** image (an "F"): a fish
    or other symmetric sprite looks right either way and once gave a false
    "always upright".
  - `GetByteArray` reads back zeros from drawn bitmaps on the device (it works
    in brs-engine), so the device's behaviour can't be probed at runtime.
- **The GPU is the limit on the device.** Every full-screen pass costs ~2.6 ms
  (opaque or blended, scaled or not); a draw costs ~11–14 µs of CPU. So the
  light rays and water haze are baked into the background tiles at load, the
  background is drawn opaque with no `Clear`, and the vignette is four edge
  bands. 60 fps on the device with ~0.5 ms to spare at the busiest pan position.
- **Pacing:** 60 fps while frames keep up; after three 2 s windows running with
  > 5 % of frames missing a vsync, a steady 30 fps (fixed 33.3 ms schedule — the
  swap doesn't reliably block on vsync, so holding relative to the last swap
  drifts; after a stall leaves it more than a slot behind it re-bases rather
  than running unpaced to catch up), retrying 60 after 30 s. The scene runs on
  its own clock of capped steps (≤ 100 ms), so a stall pauses scenery and fish
  alike; the `aquarium fps` line ends with how many frame steps fell in
  ≤15/16-17/18-33/>33 ms (even pacing is nearly all 16-17). Time is integer ms (a LongInteger count);
  phases come from `(ms mod periodMs) * (1 / periodMs)` — **never divide a
  LongInteger by an Integer**: brs-engine does integer division there (0).
- **Texture memory: a 120 MB pool**, shared by the screen's two 8.3 MB buffers
  and every `roBitmap`. Read it while the screensaver runs with
  `r2d2_bitmaps` on the device's port 8080 (`Available texture memory … used …
  max 120000000`). Measured 22.2 MB free at `88d1272` (sheets ~61 MB) and
  **8.9 MB free at `54089a8`** (sheets ~75 MB: 16-frame angelfish/discus,
  12-frame betta), 12.3 MB with the 15-view/orthographic sheets (~72.6 MB); the
  fin flare and tail swing put the sheets at ~78 MB (~6-7 MB free, estimated);
  cropping each view tight on all four sides (pack.py, `pivots`) brought them to
  ~69 MB (24.7 MB free); cropping each cell on its own, packing them tighter and
  mirroring still decor at draw time: sheets 51.2 MB, **39.5 MB free measured**
  (screensaver package, 2026-11-12). Still, free memory before adding a species or frames (whole mirrored sheets ~7 MB, per-fish mirror bitmaps ~2 MB, screen
  buffers 16.6 MB, rest scene textures) — measure it on the device. Bitmaps only needed for baking (ray, full vignette, original
  background tiles) are let go after load; every `CreateObject` of a bitmap or
  region is checked — a species whose sheet fails to load is left out, a fish
  without a mirror bitmap is drawn unmirrored, and missing scene textures are
  skipped.
- **Emulator facts:** an `rgba` with RGB ≠ FFFFFF re-tints the whole bitmap on
  the CPU (only ever pass alpha); scaled draws are nearest-neighbour unless the
  region has `SetScaleMode(1)`.
- **Sheets** (`tools/fish3d/`): `render.mjs` renders the 15 views of
  `VIEWS` (`Makefile`) × 8 swim frames (16 for angelfish/discus) per species (lighting must stay left-right symmetric: half the views
  are mirrored); `pack.py` crops each view row tight on all four sides and
  records where the pivot (the fish's origin) sits in it (`pivots`, beside
  `rows`/`cells` in `assets.json`), then crops each cell on its own within
  that box (`cells[i] = [page, x, y, w, h, ox, oy]`, `ox, oy` its place in
  the row's box) and packs the cells MaxRects bottom-left onto pages cropped
  to what they use; `aqPivot` places a cell by its pivot, measured from the
  other side for a mirror image (per-fish mirror bitmaps and whole mirrored
  sheets alike). Both crops were checked pixel-identical to the placement
  before them for every species, view, frame and mirror. The frame count must be even (mirrored views are half a
  swim cycle on) and the view list must ascend from −90 to 90 through 0; both
  are checked. `assets.json` carries each sheet's `yawList`.
- **The look** (clear, slightly blue tropical water): the scenery's grade is
  `tropical()` in `tools/build_images.py` (colour matrix + gamma lift,
  applied last to background, decor and gravel), with the decor haze `FOG` and
  the vignette colour there too; the far-water haze is `aqHaze()` in
  `aq_scene.brs`; the fish are lit in the renderer (`fish3d/index.html`:
  hemisphere + a sun above and in front, never from a side). Fish aren't graded
  with the scenery: brighten them with those lights and `make sheets`, which
  leaves the sheet layout (and so texture memory) unchanged.
- Textures live under `pkg:/images/aquarium/` (~21 MB package). Pipeline at the
  repo root (`make images`, `make sheets`, `make preview`); its outputs in
  `images/aquarium/` are committed so sideloading needs no build. Installing over
  the installed dev package works now (it once failed for space); **deleting the
  dev channel wipes** the screensaver selection, so don't delete unless an
  install fails.

**Before merging an aquarium change — regression check.** Each of these has
broken at least once:
- **Emulator against main:** `make bench` (headless: fps, frame gaps, errors,
  a screenshot in `build/`) and `make preview` (watch it) on both. If
  the change looks choppier than main in the emulator, it is the change, not
  the emulator.
- **On the device:** `make install ROKU=<ip>` (installs over, never deletes),
  then `make watch ROKU=<ip>` and start the screensaver (Settings → Theme →
  Screensavers → Preview, or wait for the idle timer): it logs console 8087 for
  200 s (so the pan passes its busiest part) and reads `r2d2_bitmaps`. Pass:
  lowest fps 59.6–60, no `pacing to 30 fps`, no errors, skipped mirror copies
  near 0/s, ≥ ~8 MB available (39.5 MB measured 2026-11-12).
- **Re-packed sheets** (a `pack.py` crop/packing change, same renders): copy
  `images/aquarium` aside first, `make sheets`, then
  `python3 tools/fish3d/check_cells.py <copy>` (run from `tools/fish3d/`) — every cell, mirrored
  too, must land pixel-identical.
- **By eye on the device:** left-facing fish are upright; no fish vanishes or
  jumps vertically mid-turn; the slow fish (betta, discus, angelfish), at rest too,
  are solid and animate smoothly, with no flicker; turns are continuous, no pops.
- **New textures** (a species, a decor item): every `CreateObject` checked,
  and its size counted against the pool above. Sheets must keep symmetric
  lighting and an even frame count (`pack.py`/`render.mjs` check the latter).
- Still unmeasured on the device: whether `DrawTransformedObject` honours
  fractional coordinates (it would allow sub-pixel motion for slow fish).

## Testing / building

There is **no off-device BrightScript compiler bundled**.

- `make bench` / `make preview` (emulator), `make install ROKU=<ip>` /
  `make watch ROKU=<ip>` (device) — see the regression check above. The Python
  tools need Pillow + numpy: when a Homebrew upgrade leaves `python3` without
  them, pass `PYTHON=python3.14`. The pipeline's Node packages: `npm install` in
  `tools/fish3d/` (bench and sheets need them).
- `make bench` and `make preview` serve the emulator on localhost
  (ports 8766 / 8765); a sandboxed shell may block that, so run them unsandboxed.
- The Roku's IP and password are never committed (`ROKU=` on the command line,
  `~/.roku.pwd`).

## Conventions

- **Keep this CLAUDE.md current** — update it in the same change when you learn
  a device gotcha, change the engine, or change texture memory. Bump `manifest`
  versions for a release to the TV. A public release is a pushed tag
  `v<major>.<minor>` matching `manifest`: `.github/workflows/release.yml`
  builds the zip and publishes the GitHub release (it fails on a mismatch).
- Vanilla BrightScript (2D API), no build step to run: the committed
  `images/aquarium/` means `make package` only zips.
- Check every aquarium change against `DESIGN-3D.md` "Behaviour rules (from
  real footage)", and flag a direction that conflicts with them.
