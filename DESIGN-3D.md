# DESIGN-3D — realistic 3D fish motion for the Aquarium screensaver

Status: **implemented** (engine in `source/aq_*.brs`, pipeline in
`tools/fish3d/`); CLAUDE.md "Aquarium screensaver" is the current
summary. Deviations from this design, all found on the device or the emulator:

- Views: 13 views over −90..90° (not 12 over 360° every 30°), crowded toward
  head-on and tail-on (`VIEWS` in the Makefile), with
  the other half drawn mirrored, 8 swim frames, and a horizontal stretch to the
  true angle between views instead of a crossfade (the crossfade read as a
  ghosted, see-through fish). Sheets are cropped per view row and shelf-packed.
- Mirroring: never a negative scale at θ ≠ 0 (the 4660X turns the sprite 180°
  instead); mirrored cells come from per-fish bitmaps or whole mirrored sheets
  made at θ = 0.
- Turning has capped angular acceleration (eased in and out), not a capped
  rate only; reversals take ~1.2–2.5 s depending on species.
- Device fill rate set the scene: rays and the far fog plane are baked into the
  background tiles (the rays no longer breathe), the vignette is drawn as edge
  bands, the background is opaque with no Clear, bubbles are 18 not 28.
- Pacing: a steady-30 fps fallback with a retry of 60; integer-ms time.
- y integrates at v, not v·k (step 5): the draw already scales it by depth,
  and scaled twice near fish climbed steeper than they pointed; pitch aims
  with the climb scaled by k to match.
- Slow species (betta, discus; not the angelfish, whose fins flicker)
  blend each swim frame into the next in quarter steps while under 24 frames/s
  (guppy and clown loach too: their mirrored sheets make it free).
- Angelfish and discus swim as in real footage: rigid body, rippling
  dorsal/anal fins, sweeping tail, sculling pectorals (fins.json + prep.py +
  index.html), raised eye domes, 16 frames a cycle at cell scale 1.0. The
  betta (12 frames) and guppy get flowing fins the same way, and every species
  has a body outline so only the body is puffed (no seam head-on). Section 3.4's
  cell sizes are the original plan; `assets.json` has today's.
- Fish more than 400 px outside their layer's view update at quarter rate.
- The corydoras and pleco were dropped (2026-11-12) for texture memory; where
  sections 3.4 and 4.3 below still list them, that is the original plan.
- Deferred (from the 2026-11-12 review; do if they show):
  - Hovering angelfish animate at ~9 frames/s and can't blend (their fins
    flicker): more frames (~5-10 MB, re-render) if they look steppy. A faster
    idle beat would conflict with the footage (they idle slowly).
  - `coarse` (every other swim frame) is per group (far only), and only while
    the fish's live frame rate is fast; gate it by a fish's size on screen if a
    distant fish ever steps visibly.
  - A neon school resting at its goal may look twitchy (seen in the code,
    not noticed on the TV, 2026-12-18): an arrived member retargets to its
    offset shuffled by about 40 px, often inside the 60 px arrival radius, so
    it arrives again within a frame or two and re-rolls heading and speed,
    turning at the neon's ~300 deg/s about once a second (aqArrive,
    aqRetarget). Fix if it shows: when the new spot is that close, idle along
    the school's heading instead, hovering 1-3 s while the goal holds.
  - Memory, if ever needed: loach at cell scale 1.0 (-4.4 MB, softer up
    close); background tiles at 1/3 res (-2.2 MB, softer rays, banding risk).
- The SceneGraph `Aquarium`/`Fish` components and the legacy-sheet adapter are
  gone (section 4.9 no longer applies).

## Behaviour rules (from real footage)

How the fish must look and move, taken from the reference clips the user
recorded (2026-11-11: angelfish, discus, betta, guppy) and the Roku aquarium
video. The bar is **photorealistic** within the Roku's limits. Check changes
against these; a direction that conflicts with one is flagged to the user, who
may override it (then update the rule here).

All fish
- Seen from every angle; swim through a large depth range; pitch nose-up or
  nose-down in the direction they swim.
- Every motion is smooth: no pops in turns, views or animation.
- Cruising fish turn in wide arcs; hovering fish pivot gently, nearly in place.
- Near the ends of their zone they start turning early and turn away from the
  edge, through whichever side (in depth) has room.
- Now and then (rarely; `dart` in `aqSpecies`) a fish, or a whole school
  together, darts: a sharp swerve a little off its heading (the one exception
  to wide arcs), a burst with the tail thrashing, then a glide with the tail
  still while it slows back to its pace. A school's startle runs through it
  over a fraction of a second.
- Fins are thin membranes, see-through where real ones are; no seam where body
  and fins (or the model's two sides) meet; eyes stand out so a fish facing the
  camera shows both.

Angelfish
- Body nearly rigid; when cruising it flexes just ahead of the tail and the tail
  sweeps visibly (a fully rigid fish reads as a gliding cutout).
- Hovering, the pectorals are the main motion: out like wings head-on, beating
  continuously (about two strokes per tail beat).
- Dorsal and anal fins ripple, short waves running back to the tail; the long
  trailing filaments swing loosely.
- Hovers and pivots nearly in place; in a turn the body curves and the dorsal
  trails. Head-on: a thin blade, an eye each side.

Discus
- Even more rigid than the angelfish; hovers and glides slowly, adjusting its
  heading in small steps; a visible tail beat when cruising.
- Clear pectorals fan constantly, the translucent tail flutters, fin rims ripple.
- Darts only mildly (`mild`): about 1.5x its pace, a small swerve, the tail at
  its cruising rate.
- Head-on: a thin oval, an eye each side.

Betta
- Body barely moves; the huge fins do the work and move slowly.
- Fins billow like fabric: waves run outward along the rays to frilly,
  fluttering edges; the fins trail the body and flow together.
- Darts only mildly (`mild`), as the discus does.

Clown loach
- Swims carangiform: the front of the body stays fairly straight, the rear
  third bends into a strong side-to-side beat of the forked red tail.
- The big red pectorals are opaque paddles held out wide and beating
  constantly (the most visible motion head-on); the red pelvic fins paddle too;
  the dorsal is held up.

Guppy
- Often hovers nose-up on a fairly steady body that bends mostly just before
  the tail.
- The fan tail sways about three times a second and ripples along its edge; the
  dorsal waves like a flag; the pectorals beat fast.

The original design follows. Two workstreams built it in parallel:
**A** = sprite render/pack pipeline (`tools/fish3d/`, `build_images.py`),
**B** = the BrightScript motion/draw engine (`source/`). Section 2 is the contract
between them; neither needs to wait for the other.

Reference look: SereneScreen-style marine tank (the Roku "Aquarium" app in the
screen recording): fish seen from every yaw (3/4, head-on, tail-on), swimming
into and out of depth (≈2× size change over a traverse), nose-up/nose-down when
climbing/diving, wide 3D arcs rather than in-place flips.

---

## 0. Decision: rewrite the screensaver on the Roku 2D API (roScreen + roRegion), keep SceneGraph for the host app

The fish engine becomes a per-frame BrightScript loop drawing `roRegion` cells of
yaw sprite sheets with `ifDraw2D.DrawTransformedObject` (scale + rotation at draw
time) into a double-buffered `roScreen`, back to front, with the same three
parallax layers as today. Pitch, bank, depth scale, fog and z-order are all
computed per frame; only **yaw** is sampled into sprites (12 views × 6 swim
frames per species). The SceneGraph `Aquarium`/`Fish` components are deleted.

### Why this beats the SceneGraph/clippingRect design

I worked the SceneGraph route through first (padded cells + per-segment
precomputed interpolator keys); it is implementable but every one of its costs is
structural, and the Draw2D route removes them outright:

| | SceneGraph (clip-window sheets) | Draw2D (roRegion sprites) |
|---|---|---|
| Show one cell | Group `clippingRect` + offset sheet Poster; window fixed per segment | `roRegion(bitmap, x, y, w, h)` is a sub-rect, no window |
| Pitch | can't rotate a clip ancestor (hard rule 2). Either bake 3 pitch levels (≈5× cell memory incl. taller pitched bboxes, pops between levels) or rotate the Poster *inside* the window, which needs cells padded to the rotated bbox (≈1.9–2.3× memory) | `DrawTransformedObject(..., theta, sx, sy, region)` — continuous, free |
| Depth scale mid-segment | window can't follow; cells need transparent gutters sized to the segment's scale ratio (r=1.2 → 1.56× memory) or a script tick every few hundred ms per fish | scale argument per draw |
| Sheet memory (8 species) | ≈120 MB decoded (2.7× today), ≈143 MB total | ≈53 MB decoded, ≈75 MB total (section 5) |
| Yaw changes | script at each bucket switch rewrites keyValue arrays; crossfade needs extra posters | one integer per frame; crossfade = a second draw |
| Fog | one opacity interpolator per segment | alpha byte of the per-draw `rgba` |
| Motion model | 2D Beziers per segment + z ramp; heading only approximated at segment ends | true 3D heading integrated every frame; yaw/pitch/scale all derive from it |
| Code | Fish.brs grows from 830 lines to ~1300 of interpolator plumbing | one loop, ~700 lines total, no node graph |
| Emulator perf (measured, section 5) | 62 fps on an idle machine (user), 6.5–7.7 fps on this loaded machine | 62 fps capped, **79 fps uncapped** at 49 fish on the same loaded machine; 60 at 98 fish |

What Draw2D costs: a one-time rewrite of the background/decor/effects as draw
calls (~400 lines of Aquarium.brs become closed-form functions of `t`), an
on-device fps check before committing (step 0 below), and giving up SceneGraph's
native animations (we no longer need them; everything is `f(t)`).

What would make me abandon it: step 0 failing — `roScreen` not usable from
`RunScreenSaver()` on the 4660X, or the 49-fish microbench running < 30 fps on the
device. Plan B (SceneGraph with rotation-inside-window, Appendix) is then the
fallback; A's output is identical for both routes except that plan B needs padded
cells (one pack.py flag), so A's work is not wasted either way.

### Answers to the Draw2D questions

1. **Can `RunScreenSaver` use `roScreen`?** The screensaver runs as its own
   process with its own entry point (`source/screensaver.brs`), so the host app's
   `roSGScreen` never coexists with it. Draw2D screensavers predate SceneGraph
   screensavers (the original screensaver API was roScreen/roImageCanvas) and the
   Roku docs describe screensavers as ordinary channel code reached via
   `RunScreenSaver()`. I have not run it on the device, so **step 0 of the
   migration is a 20-line smoke test**: `RunScreenSaver()` creates
   `roScreen(true, 1920, 1080)`, draws a moving rectangle, `SwapBuffers()`, exits
   on `roUniversalControlEvent`. Verify via *Settings → Theme → Screensaver →
   Preview* and the 8087 console. (The `screensaver_title` manifest line and the
   sideload-only caveat are unchanged.)
2. **Device frame rate.** Draw calls are GPU blits on Roku; the per-frame cost is
   the interpreter. The microbench loop below runs ≈2,500 BrightScript statements
   per frame for 49 fish (sim + cell choice + ≈160 draw calls). Native BrightScript
   on the 4660X should do that in a few ms (it is a bytecode interpreter, far faster
   than brs-engine's JS tree-walker, which already fits it in ≈8 ms). Expectation:
   60 fps; acceptance gate: ≥ 30 fps sustained. The engine is `dt`-based so 30
   and 60 look the same except smoothness. Mitigations if needed: steer at 20 Hz
   (integrate position every frame, recompute heading/bucket every 3rd), drop the
   caustic sheets to one, halve the bubble count.
3. **brs-engine support.** Verified in `build/emu/brs.worker.js` (beautified copy
   at `scratchpad/emu/brs.worker.pretty.js`): `roScreen` (double-buffered,
   1080p), `roBitmap`, `roRegion` (`SetScaleMode` present), full `ifDraw2D`
   including `DrawTransformedObject(x, y, theta, sx, sy, src, rgba)`, `SortBy`.
   `SwapBuffers` posts the frame and busy-waits to `deviceInfo.maxFps` (60).
   Measured with the bench harness (`scratchpad/bench`, package source in
   `scratchpad/d2d`): 49 fish from the real sheets, every one drawn with
   `DrawTransformedObject` from an `roRegion`, plus all background/decor/effect
   draws: **62.5 fps capped; 79 fps with the cap lifted; 60 fps at 98 fish; 32 fps at
   196 fish** (≈0.17 ms per fish per frame including its shadow). Per-draw alpha on
   a quarter of the fish: no measurable change. Screenshot: scene renders correctly
   (`scratchpad/bench/shots/d2d_nofog_zip.png`).
   Two emulator-specific facts the design respects (both found in the worker):
   - **`rgba` with RGB ≠ FFFFFF re-tints the whole bitmap on the CPU** (per-bitmap
     cache keyed on the full rgba int, including the alpha byte). Rule: never pass an
     RGB tint per draw. Alpha-only rgba (`&hFFFFFFaa`) costs a GPU copy of the
     bitmap each time the value *changes* for that bitmap, so fog alpha is quantised
     (section 4.6) to bound the copies.
   - Scaled draws use nearest-neighbour unless the region's `SetScaleMode(1)` is set.
     Every drawn bitmap is wrapped in a region with scale mode 1 (same call exists on
     the device).
4. **Memory.** `roBitmap` from `pkg:` decodes to RGBA in texture memory like a
   Poster does. The new sheets are smaller than today's (72 tight cells vs 80):
   ≈53 MB decoded for all eight species at 1.15× render size, ≈75 MB total with the
   unchanged scene textures (section 5). Package grows ≈17 → ≈20 MB.

---

## 1. Conventions (both workstreams)

- Screen: 1920×1080, y down. Layer units = screen px at parallax 1 (as today).
- **Yaw** θ, degrees: `0` = right profile (nose +x), `90` = nose toward the
  camera (head-on), `180` = left profile, `270` = tail toward the camera.
  Bucket `b = round(θ / 30) mod 12`, 12 buckets.
- **Pitch** p, degrees, positive = nose up. Baked pitch is always 0; pitch is a
  draw-time rotation (section 4.5).
- `DrawTransformedObject(x, y, theta, sx, sy, src, rgba)`: `(x, y)` is where the
  source's **top-left** lands and is the rotation pivot; `theta` in degrees,
  **positive = counter-clockwise on screen** (verified in the emulator:
  `translate(x,y); rotate(-theta)`; confirm once on the device with a 45° test
  draw). To draw a cell of size `cw×ch` scaled by `s`, rotated by `theta`, with its
  centre at `(fx, fy)`:
  ```
  hw = cw * s / 2 : hh = ch * s / 2
  c = Cos(theta * DEG) : sn = Sin(theta * DEG)      ' DEG = pi/180
  x = fx - (hw * c + hh * sn)
  y = fy - (hh * c - hw * sn)
  ```
- Depth `z ∈ [-1, 1]` within a layer (−1 = back). Scale `k = 1 + DEPTH_K·z`,
  `DEPTH_K = 0.35` (k ∈ [0.65, 1.35], ratio 2.08, matching the reference).
  Fish never leave their layer; draw order inside a layer group is by `z`.

---

## 2. Contract: sheet layout and `assets.json`

### 2.1 Sheet

`images/aquarium/sheet_<name>.png`, cells in **yaw-major** order, `cols = frames`
so **each row is one yaw bucket**:

```
row r (0..11)  = yaw bucket r  (θ = 30·r)
col f (0..F-1) = swim-cycle frame f (phase f/F)
cell index i   = r * F + f
cell origin    = ((i mod cols) * cw, Int(i / cols) * ch)
```

Every cell is the same `cw×ch` (union bbox of all 72 frames, as pack.py does now),
with a **2 px transparent gutter inside the cell on every side** (also as now).
The gutter is what keeps bilinear sampling at scale > 1 from bleeding a
neighbour's edge texels; roRegion gives exact sub-rects otherwise, so no further
padding is needed. The fish's pivot is the **cell centre**.

No turn sequences. Turns are the engine walking through yaw rows.

### 2.2 `assets.json` → `sheets.<name>`

New shape (produced by pack.py, copied through by `build_images.py:sheets()`
unchanged):

```json
"discus": { "cw": 236, "ch": 206, "cols": 6, "yaws": 12, "frames": 6,
            "yawStep": 30, "scale": 1.15 }
```

- `scale`: the profile frame's body length is `scale × FISH[name].length`
  (`build_images.py`), i.e. the sheet is rendered 15 % larger than nominal so a
  fish at k = 1.35 is only upscaled 1.17×. The engine divides by it.
- Legacy sheets (today's) have `swim`/`turn` and no `yaws`. B's loader accepts
  both (section 4.9) so B can run on today's sheets until A lands.

Everything else in `assets.json` (`fish`, `decor`, `bg`, `gravel`) is unchanged.
`fish.<name>` (flat body/tail metadata) stays because `build_images.py` emits it;
the engine ignores it.

---

## 3. Workstream A — render & pack

Files: `tools/fish3d/render.mjs`, `pack.py`, `build.sh`,
`Makefile` (SHEETS line), `tools/build_images.py` (no change
needed unless noted). `index.html` is reused as-is except for one fix.

### 3.1 Render plan (`render.mjs`)

Replace the plan builder with:

```js
// usage: node render.mjs <outDir> <query> <frames> [yaws=12]
for (let r = 0; r < YAWS; r++)
  for (let f = 0; f < FRAMES; f++)
    plan.push([r * 360 / YAWS, f / FRAMES, 0, 0]);   // yaw, phase, bend=0, swing=0
fs.writeFileSync(`${out}/plan.json`, JSON.stringify({ yaws: YAWS, frames: FRAMES, yawStep: 360 / YAWS }));
```

`renderFrame(yawDeg, phase, bend, swing)` in `index.html` already renders any yaw
(it sets `fish.rotation.y = -(yaw + WAG·sin)`), so 181–359° work with no change;
the second (back) face is textured with the same image, so tail-on and away-facing
views are correct. Keep WAG (head sway) — it is what keeps the profile from looking
like a flat card. No bend, no swing (those were for the baked turns).

Render all 12 yaws directly (72 frames per species, fewer than today's 80); do
not bother mirroring.

**Bug to fix while there** (`index.html` line 28): `scene.add(sun)` is inside the
trailing comment, so the directional light is never added and every render is
hemisphere-lit only. Enabling it gives the 3/4 and head-on views real shading and
makes the yaw change read as rotation. Do it, re-render all species, and eyeball
one profile frame against the current sheet so the species don't change
brightness; if it does, trim `sun` intensity (1.4 → ~0.9) rather than revert.

Camera stays `PerspectiveCamera(18°)`; the slight perspective is right for
head-on views. Thickness/amp parameters per species stay as in the Makefile.

### 3.2 Pack (`pack.py`)

- Read `plan.json` `{yaws, frames, yawStep}`.
- Union bbox over all frames (as now), but compute the scale from the **profile
  frames only** (cells 0..F−1, yaw 0): `s = (length × SCALE) / profileBboxWidth`,
  `SCALE = 1.15`. Today's code scales from the union width, which with head-on
  frames in the union would make profiles too small.
- `cols = frames`; cell = bbox × s + 4 (2 px gutter each side), as now.
- Write `{"cw","ch","cols","yaws","frames","yawStep","scale": 1.15}`.
- Print decoded MB; fail if any single sheet > 16 MB decoded (keeps the budget
  honest; discus/angelfish are the ones to watch).

Optional flag `--pad-rotation <deg>` that pads every cell to the bbox rotated by
±deg and writes `"pad": deg` — only needed by Plan B; don't implement unless step
0 fails.

### 3.3 `build.sh` / Makefile

`build.sh <name> <length> [t] [amp] [frames=6]`: pass `frames` to render.mjs in
place of the old `10 30 beats`. In the Makefile SHEETS tuples, the 5th field
(beats per turn) becomes `frames`; set all to 6 initially. Big slow species
(discus, angelfish, betta) may go to 8 later if the beat steps show at their
1.2–1.8 Hz; that costs +33 % of their sheet.

### 3.4 Sizes (cells at 1.15×, F = 6, 6×12 layout; the original plan, incl. the since-dropped pleco and corydoras)

| species | cell (px) | sheet (px) | decoded MB |
|---|---|---|---|
| angelfish | 223×204 | 1338×2448 | 13.1 |
| discus | 235×204 | 1410×2448 | 13.8 |
| betta | 200×136 | 1200×1632 | 7.8 |
| pleco | 258×89 | 1548×1068 | 6.6 |
| clown_loach | 223×92 | 1338×1104 | 5.9 |
| corydoras | 131×62 | 786×744 | 2.3 |
| guppy | 120×64 | 720×768 | 2.2 |
| neon_tetra | 97×44 | 582×528 | 1.2 |
| **total** | | | **≈53** (today 44.5) |

Cell sizes are today's × 1.15; the head-on/tail-on frames are narrower than the
profile so they don't grow the union. PNG size ≈ today's 13 MB × 1.2 ≈ 16 MB.

---

## 4. Workstream B — the engine

### 4.1 Files

| file | role |
|---|---|
| `source/screensaver.brs` | rewritten: `RunScreenSaver()` = roScreen + the frame loop |
| `source/aq_scene.brs` (new) | asset loading, layers, decor/effects draw list, camera |
| `source/aq_fish.brs` (new) | fish state, steering, schools, cell/rotation/scale, draw |
| `source/aq_util.brs` (new) | `aqAtan2`, `aqClamp`, `aqRand`, `aqRgbaAlpha` |
| `components/aquarium/*` | **deleted** at the end of the migration |

All `source/*.brs` compile into the host app too (one global scope), so every
function is prefixed `aq` and nothing collides with `main.brs`. The host app never
calls them. No new components, no Tasks: the screensaver process owns the main
thread and `SwapBuffers` paces it to vsync.

### 4.2 Loop

```
sub RunScreenSaver()
    screen = CreateObject("roScreen", true, 1920, 1080)   ' double-buffered
    screen.SetAlphaEnable(true)
    port = CreateObject("roMessagePort")
    screen.SetMessagePort(port)
    aq = aqCreate()                      ' bitmaps, regions, layers, fish (section 4.3)
    clock = CreateObject("roTimespan")
    last = 0
    while true
        msg = port.GetMessage()           ' non-blocking; never Wait(0) here
        if type(msg) = "roUniversalControlEvent" then return
        t = clock.TotalMilliseconds() / 1000
        dt = t - last : last = t
        if dt > 0.1 then dt = 0.1         ' after a stall, no teleporting
        aqUpdate(aq, t, dt)
        aqDraw(aq, screen, t)
        screen.SwapBuffers()
    end while
end sub
```

Dev aid: every 5 s `print "fps " + ...` (visible on the 8087 console; the bench
harness ignores it).

### 4.3 `aqCreate()`

- `meta = ParseJson(ReadAsciiFile("pkg:/images/aquarium/assets.json"))`.
- Bitmaps: `bg_0..2.jpg`, `gravel.png`, `caustics_strip.png`, `bubble.png`,
  `ray.png`, `shadow.png`, `vignette.png`, every `decor_*.png` used by the scene
  (a still piece is mirrored at draw time, at angle 0 where a negative scaleX
  flips on the device; only the swaying vallisneria and `_near` plants, drawn
  rotated, need `_l` mirrored files), each wrapped in a full-size `roRegion`
  with `SetScaleMode(1)`.
- Sheets: per species one `roBitmap` and `yaws × frames` regions
  (`aqSheet(meta.sheets[name], uri)` → `{cells[], cw, ch, frames, yaws, scale}`),
  each region `SetScaleMode(1)`. ≈576 small objects total; created once.
- Layers (same order and parallax as `Aquarium.brs`): `bg` (p = (bg.w−1920)/3840),
  `far` (0.78, fishS 0.7), fog rect, `mid` (1.0; groups `midBack`, `midFront`
  with `shadowY = 940`), `near` (1.2, fishS 1.2). Each layer: `{p, w, groups[]}`;
  each group: `{fishS, fish[], floor?, shadowY?}`.
- Fish population exactly as `populateFar/buildMid/buildNear` today (49 fish,
  same species/bands/schools), via `aqAddFish(group, name, yTop, yBot, extra)` and
  `aqAddSchool(...)`. School state `{members, bounds, goal[3], hop, pauseRange,
  nextAt}` lives in `aq.schools`.
- Effects state: rays (`x, w, rot, phase`), bubbles (28 phases), caustic drift,
  plant sway phases — all closed-form in `t`, no state beyond the random seeds.

Species table (`aqSpecies()`): today's fields plus
`yawRate = pi / (2 * turnT)` rad/s (a 180° turn takes 2·turnT, as `turn()` does
now), `pitchRate = yawRate`, `maxPitch = 30°` (`corydoras`, `pleco`: 12°),
`zBand = [-1, 1]` (`pleco`, `corydoras`: `[-0.3, 0.3]`, `floor = true`).

### 4.4 Fish state and update (per fish, per frame)

```
f = { sp, cfg, group, s,                  ' s = group.fishS
      x, y, z, yaw, pitch,                ' yaw/pitch radians; heading derived
      v, vTarget, mode, modeT,            ' px/s at k=1; "cruise" | "idle"
      target: [tx, ty, tz],
      phase, beat,                        ' swim cycle 0..1, Hz
      bucket, bucketPrev, fadeT,          ' yaw row shown, crossfade
      temper, mood, moodLeft, school, offset: [ox, oy, oz] }
```

`aqUpdateFish(f, dt)`:

1. **Target.** School fish: `target = school.goal + offset` (offset re-jittered
   when a target is reached, as `planNext` does). Lone fish: when within
   `60·s` of the target, or `modeT` expired, pick a new one: `x ± (600 | 2500 w.p.
   0.3)·s`, `y` uniform in the band, `z` uniform in `zBand` but re-drawn until
   `|dz| ≥ 0.4` with probability 0.5 (so half the traverses visibly change
   depth), clamped to the group bounds. With probability `stopChance` enter
   `idle` for `pauseMin..pauseMax` s instead.
2. **Desired heading.** `d = normalize(tx−x, ty−y, (tz−z)·Z_PX)` with
   `Z_PX = 600` (one depth unit ≈ 600 px of travel, so z-speed matches x-speed).
   `yawWant = atan2(dz, dx)`, `pitchWant = clamp(atan2(−dy, hypot(dx, dz)), ±maxPitch)`.
3. **Turn.** Move `yaw` toward `yawWant` by at most `yawRate·dt` along the
   shorter arc; `pitch` toward `pitchWant` by `pitchRate·dt`. Record
   `yawRateNow = Δyaw/dt` for banking. This replaces `turn()`/`uTurn()`: a target
   behind the fish produces a wide arc at the species' turn rate, through head-on
   or tail-on depending on which side the target is (bias: if `|dz| < 0.2` pick
   the arc that swings toward the camera 60 % of the time — the reference tank
   favours it).
4. **Speed.** Mood/temper logic ported verbatim from `planNext`/`pickMood`/
   `startSwim` (it is state, not geometry); `vTarget` from it; `v` eases toward
   `vTarget` at `|dv| ≤ 0.8·cfg.speed·dt` (≈1 s to accelerate). Idle: `vTarget = 0`.
5. **Integrate.** `k = 1 + DEPTH_K·z`; `h = [cos p cos y, −sin p, cos p sin y]`;
   `x += hx·v·k·dt`, `y += hy·v·dt` (the draw scales y by depth about the
   horizon; scaled here too, it was scaled twice), `z += hz·v·k·dt / Z_PX`. Soft walls: if
   the next position leaves the band, re-target inward immediately (never clamp
   mid-traverse — that reads as a wall hit). Hard clamp only as a last resort.
6. **Beat.** `beat = cfg.freq · clamp(v / cfg.speed, 0.4, 1.6)`; `phase += beat·dt
   mod 1`. Idle fish fan at 0.4×; dashing fish beat faster. Phase is continuous
   across every mode change — no segment boundaries exist any more.
7. **Idle bob.** In idle, `y += 2·sin(2π·t / 3)·dt·s` and a forward drift of
   `cfg.drift` along the heading (bottom dwellers: none), as today.
8. **Bucket.** `deg = yaw·180/π mod 360`; `want = round(deg/30) mod 12`; switch
   only when `|deg − 30·bucket|` (wrapped) `> 20°` (**5° hysteresis** past the
   15° half-step, so a fish cruising near a boundary doesn't flicker). On switch:
   `bucketPrev = bucket; bucket = want; fadeT = FADE = 0.12`.
9. `fadeT = max(0, fadeT − dt)`.

Per-frame cost target: ≤ 50 statements per fish (the bench loop is ≈35 incl.
draw and measured 0.17 ms/fish in the emulator).

### 4.5 Draw-time rotation (pitch at profile, bank at head-on)

```
g = clamp(1.5 * Cos(yaw), -1, 1)                  ' ±1 within 48° of a profile, 0 at head/tail-on
theta = pitchDeg * g + bankDeg * (1 - Abs(g))
bankDeg = clamp(-12 * yawRateNow / cfg.yawRate, -12, 12)   ' lean into the turn
```

Screen rotation of a profile sprite *is* pitch; of a head-on sprite it *is* roll,
so one `theta` serves both. The sign flips with `cos(yaw)` automatically
(nose-up is CCW for a right-facing fish, CW for a left-facing one). At 3/4 views
the rotation is attenuated (g = 0.75 at 60°), which is what the reference fish do
(the approaching damsel tilts ≈15–20° while diving ≈25°). Tunables: 1.5, 12.

### 4.6 Draw (per fish)

```
sh = aq.sheets[f.sp]
k = 1 + DEPTH_K * f.z
s = f.s * k / sh.scale
sy = EYE_Y + (f.y - EYE_Y) * k        ' EYE_Y = 480; groups with floor=true use sy = f.y
sx = f.x + layerOffsetX               ' no horizontal perspective (the pan supplies it)
cell = f.bucket * sh.frames + Int(f.phase * sh.frames)
alpha = aqFog(f.z)                    ' 1 - 0.3 * clamp(-z, 0, 1), quantised to 6 levels
if f.fadeT > 0
    u = f.fadeT / FADE
    draw cell of bucketPrev (same frame)  with alpha * u
    draw cell of bucket                   with alpha * (1 - u)
else
    draw cell with alpha
```

`draw` = the `DrawTransformedObject` call from section 1, `rgba = &hFFFFFF00 +
Int(alpha·255)`; **omit the rgba argument entirely when alpha = 1** (the emulator
then takes the untinted fast path). Fog alpha is quantised to 6 levels
(`Int(alpha·20)/20`-style, steps of 0.05, invisible) so that within a z-sorted
group each species' rgba key changes at most 6 times per frame — this bounds the
emulator's per-change bitmap copies; measured cost at 12 continuously varying
fish was nil, and quantisation keeps it bounded as the fogged count grows.

Shadow (groups with `shadowY`): `DrawScaledObject` of `shadow.png`, width
`0.8·cw·s`, height `0.18·cw·s`, centred under `sx` at `shadowY`, alpha
`0.45·clamp(1 − (shadowY − sy)/650, 0.08, 1)` — same as today.

### 4.7 Scene draw list (per frame, in this order)

Everything is today's `Aquarium.brs` turned into draws; `cam = (1 −
cos(2π t / 260)) / 2 · 3840`, `ox(layer) = −cam · p`. Items marked *alpha* pass
an `rgba` with RGB = FFFFFF.

1. `Clear(&h061A22FF)`.
2. **bg**: 3 tiles `DrawScaledObject(ox + tileW·i, 0, 2, 2, tile)` (they are stored
   at half res); rays: `DrawTransformedObject` at rotation −0.10±0.025 rad,
   *alpha* 0.04–0.12 breathing with `sin(t/14..26)`.
3. **far** group: fish sorted by z (`arr.SortBy("z")`; fall back to the insertion
   sort in the bench if `SortBy` misbehaves), drawn back to front.
4. Fog plane: `DrawRect(0, 0, 1920, 1080, &h2A667033)` (alpha 0.20 — up from 0.16
   because the far-layer species tint `#C7D9DF` is **dropped**: a per-draw RGB
   tint is a CPU re-tint in the emulator and the same sheets are drawn untinted in
   the mid layer, so it would re-tint every frame).
5. **midBack** fish (z-sorted).
6. Back-row decor (the ten `decor(...)` calls): plants via `DrawTransformedObject`
   pivoting at the base (`x = cx − w/2`, `y = baseY − h`, rotation = sway
   `±sway·sin(2π t / 6..11)`, pivot offset computed as in section 1 with the pivot
   at `(w/2, h)` instead of the centre); rocks via `DrawScaledObject`.
7. Gravel tiles (`DrawObject`, step `gravel.w − 1`).
8. Grounded pieces: contact shadow (*alpha* 0.55, constant) then the decor.
9. Bubbles: 28 × `DrawScaledObject` *alpha* with the phase/wobble formulas from
   `buildBubbles` evaluated at `t`.
10. Caustics: two rows of 512-px tiles at scale 0.5 drifting one tile per 18 s /
    29 s, *alpha* 0.12 / 0.10.
11. **midFront** fish (z-sorted, with shadows).
12. **near** fish (z-sorted).
13. Near plants (`_near` textures, scale 2× their stored half-res, sway as 6).
14. Vignette `DrawScaledObject(0, 0, 2, 2)`.

≈165 draw calls per frame for the current population (counted in the bench).

### 4.8 Schools

`onSchoolTimer` becomes: when `t ≥ school.nextAt`, hop the goal (x by
`hop[0..1]`, y uniform, **z uniform in the group's zBand**) and set
`nextAt = t + rand(pauseRange)`. Members re-read `school.goal` whenever they pick
a target (step 1), so a hop is not an interruption; stragglers (> 500·s behind)
get `vTarget × 1.4` as today.

### 4.9 Legacy-sheet adapter (so B runs before A delivers)

`aqSheet()` on a legacy entry (`swim`/`turn`, no `yaws`) builds a 12-row
virtual layout: rows 0 and 6 → the right/left swim cycles (10 frames, use
`frames = 10`); rows 1–5 → turn-sequence cells `2·swim + round(29 · acos(1 −
θ/90)/π)` (static, phase ignored); rows 7–11 → the same cells as rows 5–1
(wrong — a fish facing away looks like one facing toward — but geometry, speeds,
sorting, fog and rotation are all exercised). `scale = 1`. Delete the adapter
when the new sheets land.

---

## 5. Budget and measurements

**Texture memory (decoded RGBA).** Sheets ≈53 MB (section 3.4) + scene textures
≈22 MB (bg tiles at half res, gravel, decor incl. `_l` copies, caustics, misc) =
**≈75 MB**, versus ≈67 MB today. Ceiling: **120 MB** — below the user's 150 MB
guess because the 4660X shares its texture pool with the host app's grid thumbnails
when the screensaver is previewed from inside the channel, and because the
device's `r2d2_bitmaps` headroom is unmeasured (check it on port 8080 after step 2
and record the number in CLAUDE.md). F = 8 for the three big species would add
≈12 MB and still fit.

**Package.** ≈17 MB → ≈20 MB (sheets ≈16 MB PNG; transparent gutters are
nearly free).

**Emulator fps (brs-engine 2.6.2, this machine under load; harness
`scratchpad/bench/run.mjs`, 8 s warm-up, 12–15 s sample):**

| package | fps (cap 60) | fps (cap lifted) | p50 / p99 frame gap |
|---|---|---|---|
| Draw2D bench, 49 fish | 62.5 | 79.3 | 16.2 / 20.6 ms |
| same + alpha fog on ¼ of fish | 62.5 | — | 16.6 / 25 ms |
| 98 fish | 59.7 | 60.5 | 16.7 / 22.9 ms |
| 196 fish (all with fog) | — | 32.1 | 33 / 37 ms |
| SceneGraph `depth` (current HEAD) | 6.5–7.7 (!) | 0 frames in multi-page runs | 131–150 ms |

The SceneGraph number is not the 62 fps the user measured earlier; this machine
had WindowServer and two Chrome renderers at 35 % each during my runs. The
Draw2D numbers were taken under the same load, so Draw2D is at least an order of
magnitude cheaper in the emulator, but **re-run `depth.zip` on an idle machine
before quoting a ratio**. Per-fish cost in the emulator ≈0.17 ms/frame (sim +
transformed draw + shadow); at 49 fish ≈8 ms of the 16.7 ms budget.

Bench artefacts (scratchpad, not in the repo): package source
`scratchpad/d2d/source/main.brs` (+ `bench.json` knobs `fog`, `fishx`), zips in
`scratchpad/bench/www/d2d_*.zip`, `cap.html`/`run_cap.mjs` (lifts the 60 fps cap
via `deviceInfo.maxFps`), `run_dbg.mjs` (prints the BrightScript console — the
bench page hides runtime errors, which cost me two runs). Worth copying
`main.brs` into `aquarium/bench/` as the device fps probe for step 0.

---

## 6. Migration (in order)

0. **Device gate (B, 1 h):** sideload a screensaver whose `RunScreenSaver` opens
   an `roScreen` and runs `scratchpad/d2d/source/main.brs`'s loop (49 fish from
   today's sheets, fps printed every 5 s). Pass: it runs from Screensaver →
   Preview and holds ≥ 30 fps (expect 60). Fail → Appendix plan B.
1. **A:** render.mjs/pack.py/build.sh changes, `scene.add(sun)` fix, `make
   sheets`, commit `images/aquarium/sheet_*.png` + `assets.json`. Independent of 0.
2. **B:** `source/aq_*.brs` + new `screensaver.brs`, developed on today's sheets
   through the legacy adapter, in the emulator (`make preview` works unchanged
   except the Makefile edit below) and the bench.
3. **Integrate:** drop the adapter; delete `components/aquarium/`; Makefile
   `preview` target: remove `cp -R $(REPO)/components/aquarium ...`, add
   `cp $(REPO)/source/aq_*.brs $(PREVIEW)/source/`; same two lines in
   `scratchpad/bench/mkpkg.sh`. The preview's stub `Main()` still calls
   `RunScreenSaver()`.
4. **Docs:** CLAUDE.md "Aquarium screensaver" (Draw2D, no SceneGraph, 8087
   console, the rgba/scale-mode rules, texture number from `r2d2_bitmaps`),
   README layout tree, `Makefile` comment.
5. Tune species `yawRate`/`maxPitch`/`DEPTH_K` on the device.

---

## 7. What could go wrong

- **`roScreen` refused inside `RunScreenSaver`** (or screensaver Preview shows
  black): abandon → plan B. 1 hour to find out.
- **Device fps < 30**: first cut steering to 20 Hz and bubbles to 14; if still
  short, plan B. The emulator can't predict this; only the gate can.
- **`DrawTransformedObject` missing on the device firmware**: there is no other
  scaled+rotated blit in ifDraw2D (`DrawRotatedObject` and `DrawScaledObject` can't
  be combined), so this too means plan B. I believe it has been in ifDraw2D for
  years; step 0 confirms it.
- **Yaw popping at 30° steps** reads as "sprite" rather than "3D": the 120 ms
  crossfade is the first knob; the second is 24 buckets (15°) at +100 % sheet
  memory (≈105 MB sheets, over the 120 MB ceiling unless F drops to 4). Decide
  by eye on the device, not in the emulator.
- **Emulator per-draw-alpha copies** become visible with many fogged fish: drop
  the quantisation to 4 levels, or fog only `z < −0.3`. The device is unaffected.
- **Bilinear bleed slivers** at the cell edge when scaled up: the 2 px gutter
  covers ≤ 1 texel of bleed at ≤ 2× upscale; if slivers show (verification step
  below), raise the gutter to 4 px in pack.py.
- **Turn geometry**: a target directly behind a slow fish makes a wide arc that
  may hit the band wall; the soft-wall re-target (step 5) handles it, but if
  fish visibly "bounce", add a wall-avoidance term to `yawWant` (steer away when
  within 150·s px).
- **Floor dwellers** with perspective off (`floor = true`) don't shrink with z;
  their zBand is narrow (±0.3) so it won't show. If it does, map their y to the
  gravel plane instead of switching perspective off.

## 8. Verified vs. inferred

Verified by reading/running: everything about the current code (`Fish.brs`,
`Aquarium.brs`, pipeline, `assets.json`), brs-engine's Draw2D support and its
rgba-cache/scale-mode behaviour (worker source), the Draw2D bench numbers above,
the `DrawTransformedObject` pivot/sign convention in the emulator, the
`scene.add(sun)` bug, the reference video's motion (frames at 6–12 fps in
`scratchpad/ref2/`).

Inferred, not verified: `roScreen` from `RunScreenSaver` on the device; device fps;
`DrawTransformedObject` availability and pivot convention on the device (the
emulator mirrors the docs, but confirm with one 45° draw); the 4660X texture
pool size; whether the per-draw `rgba` on the device multiplies alpha (the docs say it
modulates colour and alpha; fog and the crossfade rely on it, and there is no
per-draw alternative — check in step 0 by drawing one fish at `&hFFFFFF80`).

---

## Appendix — Plan B (SceneGraph), only if step 0 fails

Keep `Fish.brs` architecture; sheets from the same pipeline but packed with
`--pad-rotation 30` (cells padded to the ±30° rotated bbox, ≈1.9–2.3× area).
Per fish: `mover` → `clip` Group (`clippingRect` = padded cell × `kmax` of the
segment) → two sheet Posters (A/B for crossfades), each with
`scaleRotateCenter` = its current cell centre, `rotation` = theta (section 4.5),
`scale` = k. Per segment, precompute on the segment's two alternating Animations:
position keys (Bezier, 11 pts), `rotation` keys, `scale` keys (linear in the
eased fraction), and **step keys** (repeated-key trick from `stepKeys`) for
poster `translation` and `scaleRotateCenter` covering every swim frame and yaw
change in the segment (≈2·beats·F + yaw switches keys). Cap the within-segment
scale ratio at 1.2 and add gutters of `(r−1)·b / (2(2−r))` = 12.5 % of the fish
bbox per side (1.56× area), so the window never shows a neighbour as the content
shrinks; total ≈2.7× today's sheet memory (≈120 MB sheets, ≈143 MB total).
Rotating the Poster inside an axis-aligned clip window is legal (the window
itself is never rotated or scaled — hard rules 1–3 hold); verified in the
emulator only by reading `pushClippingRect` (translation only) and the Poster's
rotated draw path, not by running it. Yaw bucket changes still need a script
callback to swap cell runs mid-segment unless baked into the step keys; fog is
one opacity interpolator per segment. Expect ~2 weeks instead of ~1 and the
memory ceiling to bind.
