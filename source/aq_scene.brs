' The Aquarium screensaver's scene, drawn with the 2D API (roScreen): every frame
' is redrawn back to front from closed-form functions of the time, so nothing
' here keeps state beyond the random seeds picked in aqCreate.
'
' Screen is 1920x1080. The camera travels CAM px of the mid (parallax 1.0) layer
' and back over PAN_MS; a layer with parallax p is offset by -cam * p, so it is
' 1920 + CAM * p wide. Draw order (aqDraw):
'
'   bg tiles (light rays and haze baked in) | far fish | mid: back fish, back-row decor,
'   gravel, grounded decor, bubbles, caustics, front fish (with shadows) |
'   near fish | near plants | vignette
'
' Time is whole milliseconds (a LongInteger count, RunScreenSaver), and every
' periodic thing takes its phase from `(ms mod periodMs) * (1 / periodMs)`, so
' nothing drifts or loses precision however long the screensaver runs. (Always
' times a precomputed reciprocal: brs-engine divides a LongInteger by an
' Integer as integers, so `(ms mod p) / p` is 0 there.)
'
' On the device (4660X) the frame is bound by fill: every full-screen pass costs
' about 2.6 ms, opaque or blended, scaled or not, so the scene keeps whole-screen
' passes to a minimum. The light rays and the water haze are baked into the
' background tiles at load (render to texture) instead of drawn every frame,
' the background is drawn opaque with no Clear under it, and the vignette is
' drawn as its four edge bands only. Fish, decor and bubbles are cheap by
' comparison.
'
' Texture memory is the other limit: the device has a 120 MB pool (see
' CLAUDE.md for how to read it), so every bitmap that is only needed while
' baking is let go afterwards, and a texture that fails to load leaves its part
' of the scene out instead of stopping the screensaver.
'
' Two emulator facts shape the draw calls (they cost nothing on the device):
' an rgba with RGB <> FFFFFF re-tints the whole bitmap on the CPU, so only
' alpha is ever passed (aqRgbaAlpha); and scaled draws are nearest-neighbour
' unless the region has SetScaleMode(1), so every texture is wrapped in one.

function aqConstants() as object
    return {
        SCREEN_W: 1920
        CAM: 3840
        PAN_MS: 260000      ' one full left-right-left cycle
        PAN_INV: 1 / 260000
        GRAVEL_Y: 850
        IMG: "pkg:/images/aquarium/"
    }
end function

' Everything the screensaver needs, loaded and placed once.
function aqCreate() as object
    k = aqConstants()
    aq = {
        k: k
        meta: ParseJson(ReadAsciiFile(k.IMG + "assets.json"))
        bm: {}
        sheets: {}
        spec: aqSpecies()
        schools: []
        groups: []
        frame: 0
        fishCount: 0
        mirLeft: 0
        mirCopy: 0
        drawn: 0
        mirSkip: 0
        half: false
        fr: {}
    }
    aq.prof = invalid
    aq.demo = invalid
    if aqDartDemo()
        aq.demo = { kinds: ["neon_tetra", "guppy", "betta", "angelfish", "discus", "clown_loach"], i: 0, wait: 3, show: 0, label: "" }
        aq.demo.font = CreateObject("roFontRegistry").GetDefaultFont(40, true, false)
    end if
    if aqProfile() then aq.prof = { clock: CreateObject("roTimespan"), last: 0, ms: {} }
    for each n in ["gravel.png", "caustics_strip.png", "bubble.png", "shadow.png"]
        aq.bm[n] = aqRegion(k.IMG + n)
    end for
    for each name in aq.meta.sheets
        pre = false
        for each n in aqPreMirrored()
            if n = name then pre = true
        end for
        sh = aqSheet(aq.meta.sheets[name], k.IMG + "sheet_" + name + ".png", pre)
        if sh = invalid
            print "aquarium: sheet_" + name + " could not be loaded (texture memory?); leaving it out"
        else
            aq.sheets[name] = sh
        end if
    end for

    ' layers: parallax and width
    aq.pBg = (aq.meta.bg.w - k.SCREEN_W) / k.CAM
    aq.far = aqGroup(aq, 0.78, 0.7, invalid)
    aq.far.alphaK = 1 - (aqHaze() and 255) / 255   ' behind the haze
    aq.midBack = aqGroup(aq, 1.0, 1.0, invalid)
    aq.far.coarse = true      ' small and distant: every other swim frame (aqDrawFish)
    ' (not midBack: its discus/angelfish are full size, 130-270 px)
    aq.midFront = aqGroup(aq, 1.0, 1.0, k.GRAVEL_Y + 90)
    aq.nearFish = aqGroup(aq, 1.2, 1.2, invalid)
    aq.far.name = "far"
    aq.midBack.name = "mid, back"
    aq.midFront.name = "mid, front"
    aq.nearFish.name = "near"
    aq.midW = k.SCREEN_W + k.CAM

    aqBuildBackground(aq)
    aqBuildVignette(aq)
    aqPopulateFar(aq, aq.far)
    aqBuildMid(aq)
    aqBuildNear(aq)
    return aq
end function

' A texture as a full-size region with bilinear scaling (invalid if it can't
' be loaded).
function aqRegion(uri as string) as dynamic
    b = CreateObject("roBitmap", uri)
    if b = invalid then return invalid
    return aqSubRegion(b, 0, 0, b.GetWidth(), b.GetHeight())
end function

' A group of fish inside a parallax layer p, each drawn at scale fishS (smaller
' further back). shadowY: fish cast a blob on the gravel there.
function aqGroup(aq as object, p as float, fishS as float, shadowY as dynamic) as object
    g = { p: p, w: aq.k.SCREEN_W + aq.k.CAM * p, fishS: fishS, shadowY: shadowY, fish: [], alphaK: 1, coarse: false }
    aq.groups.Push(g)
    return g
end function

' The camera's travel at time ms (0 .. CAM): eases out and back over PAN_MS.
function aqCam(aq as object, ms as dynamic) as float
    k = aq.k
    return (1 - Cos(6.2831853 * ((ms mod k.PAN_MS) * k.PAN_INV))) / 2 * k.CAM
end function

' ---------------------------------------------------------------- background

sub aqBuildBackground(aq as object)
    bg = aq.meta.bg
    ' Narrow, parallel light shafts reaching the floor. They are painted into
    ' the background tiles below at their mean strength rather than drawn every
    ' frame (on the device the GPU is the limit, and they were ~1 ms of fill),
    ' so they no longer breathe.
    rays = []
    x = aqRand(200, 500)
    while x < bg.w - 200
        w = aqRand(90, 170)
        rays.Push({ x: x + w / 2, sx: w / 160, rot: (-0.10 + aqRand(-0.025, 0.025)) * 57.29578, a: aqRand(0.065, 0.09) })
        x = x + aqRand(450, 900)
    end while
    ' only needed for the bake, so it is let go when this returns
    ray = aqRegion(aq.k.IMG + "ray.png")
    aq.tiles = []
    for i = 0 to bg.tiles - 1
        w = bg.tileW
        if i = bg.tiles - 1 then w = bg.w - bg.tileW * i - bg.overlap
        ' tiles carry a few px of overlap so no seam opens between them; they
        ' are stored at half resolution (blurred anyway) and drawn full size
        src = CreateObject("roBitmap", aq.k.IMG + "bg_" + i.ToStr() + ".jpg")
        if src <> invalid
            r = aqBakeTile(src, bg.tileW * i, (w + bg.overlap) / src.GetWidth(), bg.h / src.GetHeight(), rays, ray, aqHaze())
            if r <> invalid then aq.tiles.Push({ r: r, x: bg.tileW * i, sx: (w + bg.overlap) / src.GetWidth(), sy: bg.h / src.GetHeight() })
        end if
    end for
end sub

' Distant fish. The fog plane drawn over them does the depth work (the old
' per-species tint is gone: a per-draw RGB tint is a CPU re-tint in the emulator).
sub aqPopulateFar(aq as object, g as object)
    aqAddSchool(aq, g, "neon_tetra", 9, 200, 650, [300, 1400], [4, 9])
    aqAddFish(aq, g, "angelfish", 180, 600)
    aqAddFish(aq, g, "discus", 250, 650)
    aqAddFish(aq, g, "guppy", 150, 500)
    aqAddFish(aq, g, "guppy", 150, 500)
    aqAddFish(aq, g, "betta", 200, 500)
end sub

' The water between the far fish and the mid layer, which lifts the blacks of
' distant things the way water does: colour and strength.
function aqHaze() as integer
    return &h2C72A833
end function

' A copy of one background tile with the light rays and then the haze painted
' over it, drawn once on the GPU (as full-screen passes every frame they cost
' ~3.7 ms on the device). tileX is the tile's place in the layer and (kx, ky)
' its layer px per texel; ray positions are in layer px. Only the rows above
' screen y 940 are kept: the gravel is opaque below that and always covers the
' rest. The far fish drawn over the tiles fade by the haze's amount
' (aqDrawFish). Returns invalid if the bitmap can't be had.
function aqBakeTile(src as object, tileX as float, kx as float, ky as float, rays as object, ray as dynamic, haze as integer) as dynamic
    w = src.GetWidth()
    h = Int(src.GetHeight() * 940 / 1080) + 2
    b = CreateObject("roBitmap", { width: w, height: h, AlphaEnable: true })
    if b = invalid then return invalid
    b.DrawObject(0, 0, src)
    if ray <> invalid
        for each r in rays
            aqDrawPivot(b, ray, (r.x - tileX) / kx, -40 / ky, 80, 0, r.rot, r.sx / kx, 1150 / 540 / ky, aqRgbaAlpha(r.a))
        end for
    end if
    b.DrawRect(0, 0, w, h, haze)
    b.Finish()
    return aqSubRegion(b, 0, 0, w, h - 1)
end function

' The vignette as four edge bands, leaving out the middle, where its alpha is
' under 8/255: a quarter of a full-screen pass saved, with no visible edge.
' Each band is copied into a bitmap of its own so the full texture can be let
' go. The texture is stored at quarter size (it is a smooth gradient).
sub aqBuildVignette(aq as object)
    aq.vig = []
    b = CreateObject("roBitmap", aq.k.IMG + "vignette.png")
    if b = invalid then return
    w = b.GetWidth()
    h = b.GetHeight()
    top = Int(h * 144 / 540)
    bot = Int(h * 140 / 540)
    side = Int(w * 228 / 960)
    for each q in [[0, 0, w, top], [0, h - bot, w, bot], [0, top, side, h - top - bot], [w - side, top, side, h - top - bot]]
        band = CreateObject("roBitmap", { width: q[2], height: q[3], AlphaEnable: false })
        if band <> invalid
            band.DrawObject(-q[0], -q[1], b)
            band.Finish()
            r = aqSubRegion(band, 0, 0, q[2], q[3])
            if r <> invalid then aq.vig.Push({ r: r, x: q[0] * 1920 / w, y: q[1] * 1080 / h, sx: 1920 / w, sy: 1080 / h })
        end if
    end for
end sub

' ---------------------------------------------------------------- decor

' A decor piece standing with its base centre at (cx, baseY) in its layer. Plants
' (sway > 0, radians) lean gently around that base. Invalid if its texture
' can't be loaded.
function aqDecor(aq as object, name as string, cx as float, baseY as float, scale as float, mirror as boolean, sway as float) as dynamic
    a = aq.meta.decor[name]
    ' A swaying piece is drawn rotated, where the device ignores a negative
    ' scale's flip (CLAUDE.md), so it has a mirrored "_l" texture; a still one
    ' is drawn at angle 0, where a negative scaleX does mirror it, saving the copy.
    uri = aq.k.IMG + "decor_" + name
    if mirror and sway > 0 then uri = uri + "_l"
    key = uri + ".png"
    if aq.bm[key] = invalid then aq.bm[key] = aqRegion(key)
    r = aq.bm[key]
    perMs = Int(aqRand(6, 11) * 1000)
    ph = Rnd(0)
    if r = invalid then return invalid
    w = a.w * scale
    h = a.h * scale
    ' "_near" textures are stored at half size; meta keeps the full size
    sx = w / r.GetWidth()
    if mirror and sway <= 0 then sx = -sx
    return { r: r, cx: cx, baseY: baseY, w: w, h: h, sx: sx, sy: h / r.GetHeight(), pu: r.GetWidth() / 2, pv: r.GetHeight(), sway: sway * 57.29578, perMs: perMs, perInv: 1 / perMs, ph: ph }
end function

sub aqDrawDecor(screen as object, list as object, ox as float, ms as dynamic)
    for each d in list
        aqDrawDecorOne(screen, d, ox, ms)
    end for
end sub

sub aqDrawDecorOne(screen as object, d as object, ox as float, ms as dynamic)
    x = ox + d.cx
    if x + d.w > -40 and x - d.w < 1960
        if d.sway > 0
            u = (ms mod d.perMs) * d.perInv + d.ph
            rot = d.sway * -Cos(6.2831853 * u)
            aqDrawPivot(screen, d.r, x, d.baseY, d.pu, d.pv, rot, d.sx, d.sy, 0)
        else
            ' a mirrored one (sx < 0) extends left of where it's drawn
            if d.sx < 0 then x = x + d.w / 2 else x = x - d.w / 2
            screen.DrawScaledObject(Int(x), Int(d.baseY - d.h), d.sx, d.sy, d.r)
        end if
    end if
end sub

' ---------------------------------------------------------------- mid layer

sub aqBuildMid(aq as object)
    ' Fish that can pass behind the plants and rocks.
    back = aq.midBack
    aqAddSchool(aq, back, "neon_tetra", 14, 180, 760, [400, 1600], [4, 10])
    aqAddFish(aq, back, "angelfish", 180, 700)
    aqAddFish(aq, back, "discus", 250, 760)
    aqAddFish(aq, back, "guppy", 150, 650)
    aqAddFish(aq, back, "guppy", 150, 650)

    ' Back-row decor is drawn before the gravel, so the gravel buries their bases.
    aq.backDecor = []
    for each d in [[250, "vallisneria", 980, 1.0, false, 0.03], [330, "vallisneria", 990, 0.85, true, 0.035], [2400, "vallisneria", 980, 1.05, false, 0.03], [2470, "vallisneria", 988, 0.9, true, 0.04], [2950, "amazon_sword", 985, 1.0, false, 0.015], [3400, "moss_rock", 985, 1.0, false, 0], [3950, "rock_medium", 985, 1.0, false, 0], [4400, "java_fern", 985, 1.0, false, 0.02], [4800, "vallisneria", 980, 0.95, false, 0.035], [5600, "vallisneria", 990, 1.0, true, 0.03]]
        piece = aqDecor(aq, d[1], d[0], d[2], d[3], d[4], d[5])
        if piece <> invalid then aq.backDecor.Push(piece)
    end for

    ' Front-row pieces stand on the gravel, each over a soft contact shadow;
    ' small pieces would be buried behind the gravel, so they sit on it.
    aq.grounded = []
    sh = aq.bm["shadow.png"]
    for each d in [[900, "driftwood_large", 1020, false], [1750, "rock_large", 1030, false], [5400, "driftwood_small", 1015, false], [1300, "anubias", 1012, false], [2080, "rock_cluster", 1018, false], [3620, "anubias", 1015, true], [5050, "rock_cluster", 1020, true]]
        w = aq.meta.decor[d[1]].w * 1.05
        if sh <> invalid then aq.grounded.Push({ x: d[0] - w / 2, y: d[2] - 14, sx: w / sh.GetWidth(), sy: 40 / sh.GetHeight(), w: w })
        piece = aqDecor(aq, d[1], d[0], d[2], 1.0, d[3], 0)
        if piece <> invalid then aq.grounded.Push(piece)
    end for

    ' An air stone: a stream of small bubbles wobbling up to the surface. Each
    ' rises over perMs; its fade (in fast, then slowly out) is a lookup table of
    ' rgba by rise fraction, built once.
    aq.bubbles = []
    for i = 1 to 18
        b = { s: aqRand(3, 9) / 32, jx: aqRand(-3, 3), wob: aqRand(4, 10), ph: aqRand(0, 6.28), perMs: Int(aqRand(1.8, 3.0) * 1000), phi: Rnd(0) }
        b.perInv = 1 / b.perMs
        aq.bubbles.Push(b)
    end for
    aq.bubbleX = 2700
    aq.bubbleY = 975
    aq.bubbleA = []
    for i = 0 to 127
        u = (i + 0.5) / 128
        if u < 0.05
            op = 16 * u
        else if u < 0.9
            op = 0.8 - 0.2 * (u - 0.05) / 0.85
        else
            op = 6 * (1 - u)
        end if
        aq.bubbleA.Push(aqRgbaAlpha(op))
    end for

    ' Light from the rippling surface playing over the substrate and rock faces;
    ' two rows drifting opposite ways, one tile per loop, make it shimmer. The
    ' texture is only the part that is drawn (it fades in at its top), laid with
    ' its top at y 840.
    aq.caustics = [{ a: aqRgbaAlpha(0.12), perMs: 18000, perInv: 1 / 18000, dir: 1, ph: Rnd(0) }, { a: aqRgbaAlpha(0.10), perMs: 29000, perInv: 1 / 29000, dir: -1, ph: Rnd(0) }]

    ' Fish in front of everything in this layer. (The corydoras and the pleco,
    ' bottom dwellers barely noticed on screen, were dropped; their ~11 MB went
    ' to the clown loach's 12 frames and mirrored sheet. Their sources stay in
    ' aquarium/ to bring them back.)
    front = aq.midFront
    aqAddSchool(aq, front, "clown_loach", 4, 640, 900, [300, 1200], [5, 12])
    aqAddFish(aq, front, "angelfish", 180, 700)
    aqAddFish(aq, front, "betta", 150, 600)
    aqAddFish(aq, front, "guppy", 150, 650)
end sub

sub aqDrawMidScenery(aq as object, screen as object, ox as float, ms as dynamic)
    aqDrawDecor(screen, aq.backDecor, ox, ms)

    gr = aq.bm["gravel.png"]
    if gr <> invalid
        tileStep = aq.meta.gravel.w - 1
        x = Int(-ox / tileStep) * tileStep
        while x < aq.midW and x + ox < 1920
            screen.DrawObject(Int(ox + x), aq.k.GRAVEL_Y, gr)
            x = x + tileStep
        end while
    end if

    sh = aq.bm["shadow.png"]
    shA = aqRgbaAlpha(0.55)
    for each d in aq.grounded
        if d.r = invalid
            if ox + d.x + d.w > 0 and ox + d.x < 1920 then screen.DrawScaledObject(Int(ox + d.x), Int(d.y), d.sx, d.sy, sh, shA)
        else
            aqDrawDecorOne(screen, d, ox, ms)
        end if
    end for

    bx = ox + aq.bubbleX
    bub = aq.bm["bubble.png"]
    if bx > -40 and bx < 1960 and bub <> invalid
        y0 = aq.bubbleY
        lut = aq.bubbleA
        for each b in aq.bubbles
            u = (ms mod b.perMs) * b.perInv + b.phi
            if u >= 1 then u = u - 1
            ' rising speeds up a little as the bubble climbs
            screen.DrawScaledObject(Int(bx + b.jx + Sin(b.ph + u * 12) * b.wob * u), Int(y0 - (y0 - 20) * (u * 0.6 + u * u * 0.4)), b.s, b.s, bub, lut[Int(u * 128)])
        end for
    end if

    ca = aq.bm["caustics_strip.png"]
    if ca = invalid then return
    tile = ca.GetWidth()
    for each c in aq.caustics
        u = (ms mod c.perMs) * c.perInv + c.ph
        off = (u - Int(u)) * tile
        if c.dir > 0 then off = -off else off = off - tile
        ' off is within a tile left of 0, so the first tile that can reach
        ' the screen is the one at or left of its edge
        x = Int(-ox / tile) * tile
        while x < aq.midW + tile and x + ox + off < 1920
            if x + ox + off + tile > 0 then screen.DrawObject(Int(ox + x + off), 840, ca, c.a)
            x = x + tile
        end while
    end for
end sub

' Species given a whole mirrored copy of their sheet at load (aqSheet): the
' small, fast-beating ones in numbers, whose per-fish mirror cells would be
' re-made several times a frame. Texture memory decides the list (see
' CLAUDE.md): with the four clown loaches (the biggest mirror-copy load,
' 12 frames each) about 12 MB.
function aqPreMirrored() as object
    return ["neon_tetra", "guppy", "clown_loach"]
end function

' ---------------------------------------------------------------- foreground

sub aqBuildNear(aq as object)
    ' Big, dark, out-of-focus plants right against the glass; bases below the
    ' frame. The blur and darkening are baked into the "_near" textures. The fish
    ' swim behind the plants: those are right against the glass.
    g = aq.nearFish
    aqAddFish(aq, g, "discus", 260, 780)
    aqAddFish(aq, g, "angelfish", 200, 760)
    aq.nearDecor = []
    for each p in [[180, "vallisneria", 1.35], [2050, "java_fern", 1.3], [3900, "vallisneria", 1.5], [5900, "amazon_sword", 1.2]]
        piece = aqDecor(aq, p[1] + "_near", p[0], 1160, p[2], Rnd(0) < 0.5, 0.025)
        if piece <> invalid then aq.nearDecor.Push(piece)
    end for
end sub

' ---------------------------------------------------------------- frame

' Advance everything by dt seconds (the frame's whole-ms step). A fish more than
' 400 px outside its layer's view updates on one frame in four, with the time
' it has saved up, and doesn't choose a sheet row: nobody sees it, and it is
' back at full rate well before it can be on screen. The rest steer on one
' frame in three (aqSteer).
sub aqUpdate(aq as object, ms as dynamic, dt as float)
    aqUpdateSchools(aq, dt)
    if aq.demo <> invalid then aqDemoStep(aq, ms, dt)
    ' one shared AA, reused: a new one every frame is garbage the collector
    ' has to sweep, which shows as an occasional dropped frame on the device
    fr = aq.fr
    fr.bob = 6.2831853 * ((ms mod 3000) * (1 / 3000))
    aq.frame = aq.frame + 1
    n3 = aq.frame mod 3
    n4 = aq.frame mod 4
    cam = aqCam(aq, ms)
    for each g in aq.groups
        lo = cam * g.p - 400
        hi = lo + 2720
        for each f in g.fish
            if f.x < lo or f.x > hi
                f.slowDt = f.slowDt + dt
                if f.slot = n4
                    sdt = f.slowDt
                    if sdt > 0.25 then sdt = 0.25
                    aqUpdateFish(f, fr, sdt, true, false)
                    f.slowDt = 0
                end if
            else
                if f.slowDt > 0
                    ' just came into range: catch up the saved time first
                    aqUpdateFish(f, fr, f.slowDt, false, false)
                    f.slowDt = 0
                end if
                aqUpdateFish(f, fr, dt, f.tick = n3, true)
            end if
        end for
    end for
end sub

sub aqDraw(aq as object, screen as object, ms as dynamic)
    cam = aqCam(aq, ms)
    ' per-fish mirror copies allowed this frame (aqMirrored): the same per
    ' second at 30 fps as at 60, or the blended swim frames go stale there.
    ' The near fish, drawn last but the most visible, get one more on top, so
    ' the far and mid ones can't use up their budget (holding one of the three
    ' back for them starved the others: up to 21 skips/s, measured).
    if aq.half then aq.mirLeft = 6 else aq.mirLeft = 3

    ' the background tiles cover the whole screen at every pan position, so
    ' they replace a Clear, and are drawn opaque (no blending)
    ox = -cam * aq.pBg
    screen.SetAlphaEnable(false)
    for each tl in aq.tiles
        screen.DrawScaledObject(Int(ox + tl.x), 0, tl.sx, tl.sy, tl.r)
    end for
    screen.SetAlphaEnable(true)
    aqLap(aq, "bg")

    aqDrawFish(aq, screen, aq.far, -cam * aq.far.p)
    aqLap(aq, "fishFar")

    ox = -cam
    aqDrawFish(aq, screen, aq.midBack, ox)
    aqLap(aq, "fishMid")
    aqDrawMidScenery(aq, screen, ox, ms)
    aqLap(aq, "mid")
    aqDrawFish(aq, screen, aq.midFront, ox)
    aqLap(aq, "fishMid")

    ox = -cam * aq.nearFish.p
    if aq.half then aq.mirLeft = aq.mirLeft + 2 else aq.mirLeft = aq.mirLeft + 1
    aqDrawFish(aq, screen, aq.nearFish, ox)
    aqLap(aq, "fishNear")
    aqDrawDecor(screen, aq.nearDecor, ox, ms)
    aqLap(aq, "near")

    for each v in aq.vig
        screen.DrawScaledObject(v.x, v.y, v.sx, v.sy, v.r)
    end for
    aqLap(aq, "vignette")
    d = aq.demo
    if d <> invalid and d.font <> invalid and d.show > 0
        screen.DrawText(d.label, 62, 52, &h000000C0, d.font)
        screen.DrawText(d.label, 60, 50, &hFFFFFFFF, d.font)
    end if
end sub

' ---------------------------------------------------------------- dart demo

' A dev aid for judging the darting: when aqDartDemo() is true (make preview
' DARTDEMO=1, or make install DARTDEMO=1), random darts are off and every few
' seconds the next species in turn darts (schools all together): the on-screen
' one nearest the middle, nearer layers first, named at the top left.
function aqDartDemo() as boolean
    return false
end function

sub aqDemoStep(aq as object, ms as dynamic, dt as float)
    d = aq.demo
    if d.show > 0 then d.show = d.show - dt
    d.wait = d.wait - dt
    if d.wait > 0 then return
    d.wait = 0.5   ' nothing could dart: try again shortly
    cam = aqCam(aq, ms)
    kinds = d.kinds
    for t = 0 to kinds.Count() - 1
        name = kinds[(d.i + t) mod kinds.Count()]
        best = invalid
        bestG = invalid
        bestD = 1e9
        for gi = aq.groups.Count() - 1 to 0 step -1
            g = aq.groups[gi]
            for each f in g.fish
                if f.name = name and f.dartT <= 0 and f.glideT <= 0 and not f.dartPend
                    sx = f.x - cam * g.p
                    if sx > 300 and sx < 1620 and Abs(sx - 960) < bestD
                        best = f
                        bestG = g
                        bestD = Abs(sx - 960)
                    end if
                end if
            end for
            if best <> invalid then exit for
        end for
        ok = false
        if best <> invalid
            if best.school <> invalid
                ok = aqSchoolDart(best.school)
            else
                ok = aqLoneDart(best)
            end if
        end if
        if ok
            label = "dart: " + name
            if best.school <> invalid then label = label + " (school)"
            d.label = label + ", " + bestG.name + " layer"
            print "aquarium dart demo: " + d.label
            d.show = 4
            d.wait = 6
            d.i = (d.i + t + 1) mod kinds.Count()
            return
        end if
    end for
end sub

' Dev aid: per-section frame time, printed every 5 s on the debug console when
' aqProfile() is true. Each lap adds the ms since the previous lap to its key.
function aqProfile() as boolean
    return false
end function

sub aqLap(aq as object, key as string)
    p = aq.prof
    if p = invalid then return
    now = p.clock.TotalMilliseconds()
    if p.ms[key] = invalid then p.ms[key] = 0
    p.ms[key] = p.ms[key] + now - p.last
    p.last = now
end sub

' Print and reset the section times (average ms per frame over n frames).
sub aqProfileReport(aq as object, n as integer)
    p = aq.prof
    if p = invalid or n = 0 then return
    line = "aquarium ms/frame:"
    total = 0
    for each k in ["sim", "bg", "fishFar", "fishMid", "mid", "fishNear", "near", "vignette", "swap"]
        v = 0
        if p.ms[k] <> invalid then v = p.ms[k]
        total = total + v
        line = line + " " + k + " " + Str(Int(v * 10 / n) / 10).Trim()
    end for
    print line + " = " + Str(Int(total * 10 / n) / 10).Trim()
    p.ms = {}
end sub
