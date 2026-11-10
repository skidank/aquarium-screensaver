' The Aquarium screensaver's scene, drawn with the 2D API (roScreen): every frame
' is redrawn back to front from closed-form functions of the time t, so nothing
' here keeps state beyond the random seeds picked in aqCreate.
'
' Screen is 1920x1080. The camera travels CAM px of the mid (parallax 1.0) layer
' and back over PAN_SECONDS; a layer with parallax p is offset by -cam * p, so it
' is 1920 + CAM * p wide. Draw order (aqDraw):
'
'   bg tiles (light rays and haze baked in) | far fish | mid: back fish, back-row decor,
'   gravel, grounded decor, bubbles, caustics, front fish (with shadows) |
'   near fish | near plants | vignette
'
' On the device (4660X) the frame is bound by fill: every full-screen pass costs
' about 2.6 ms, opaque or blended, scaled or not, so the scene keeps whole-screen
' passes to a minimum. The light rays and the water haze are baked into the
' background tiles at load (render to texture) instead of drawn every frame, the background is drawn
' opaque with no Clear under it, and the vignette is drawn as its four edge
' bands only. Fish, decor and bubbles are cheap by comparison.
'
' Two emulator facts shape the draw calls (they cost nothing on the device):
' an rgba with RGB <> FFFFFF re-tints the whole bitmap on the CPU, so only
' alpha is ever passed (aqRgbaAlpha); and scaled draws are nearest-neighbour
' unless the region has SetScaleMode(1), so every texture is wrapped in one.

function aqConstants() as object
    return {
        SCREEN_W: 1920
        CAM: 3840
        PAN_SECONDS: 260    ' one full left-right-left cycle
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
        fr: {}
    }
    aq.prof = invalid
    if aqProfile() then aq.prof = { clock: CreateObject("roTimespan"), last: 0, ms: {} }
    for each n in ["gravel.png", "caustics_strip.png", "bubble.png", "ray.png", "shadow.png", "vignette.png"]
        aq.bm[n] = aqRegion(k.IMG + n)
    end for
    for each name in aq.meta.sheets
        pre = false
        for each n in aqPreMirrored()
            if n = name then pre = true
        end for
        aq.sheets[name] = aqSheet(aq.meta.sheets[name], k.IMG + "sheet_" + name + ".png", pre)
    end for

    ' layers: parallax and width
    aq.pBg = (aq.meta.bg.w - k.SCREEN_W) / k.CAM
    aq.far = aqGroup(aq, 0.78, 0.7, invalid)
    aq.far.alphaK = 1 - (aqHaze() and 255) / 255   ' behind the haze
    aq.midBack = aqGroup(aq, 1.0, 1.0, invalid)
    aq.midFront = aqGroup(aq, 1.0, 1.0, k.GRAVEL_Y + 90)
    aq.nearFish = aqGroup(aq, 1.2, 1.2, invalid)
    aq.midW = k.SCREEN_W + k.CAM

    aqBuildBackground(aq)
    aqBuildVignette(aq)
    aqPopulateFar(aq, aq.far)
    aqBuildMid(aq)
    aqBuildNear(aq)
    return aq
end function

' A texture as a full-size region with bilinear scaling.
function aqRegion(uri as string) as object
    b = CreateObject("roBitmap", uri)
    r = CreateObject("roRegion", b, 0, 0, b.GetWidth(), b.GetHeight())
    r.SetScaleMode(1)
    return r
end function

' A group of fish inside a parallax layer p, each drawn at scale fishS (smaller
' further back). shadowY: fish cast a blob on the gravel there.
function aqGroup(aq as object, p as float, fishS as float, shadowY as dynamic) as object
    g = { p: p, w: aq.k.SCREEN_W + aq.k.CAM * p, fishS: fishS, shadowY: shadowY, fish: [], alphaK: 1 }
    aq.groups.Push(g)
    return g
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
    ray = aq.bm["ray.png"]
    aq.tiles = []
    for i = 0 to bg.tiles - 1
        w = bg.tileW
        if i = bg.tiles - 1 then w = bg.w - bg.tileW * i - bg.overlap
        ' tiles carry a few px of overlap so no seam opens between them; they
        ' are stored at half resolution (blurred anyway) and drawn full size
        src = CreateObject("roBitmap", aq.k.IMG + "bg_" + i.ToStr() + ".jpg")
        r = aqBakeTile(src, bg.tileW * i, (w + bg.overlap) / src.GetWidth(), bg.h / src.GetHeight(), rays, ray, aqHaze())
        aq.tiles.Push({ r: r, x: bg.tileW * i, sx: (w + bg.overlap) / src.GetWidth(), sy: bg.h / src.GetHeight() })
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
    return &h2A667033
end function

' A copy of one background tile with the light rays and then the haze painted
' over it, drawn once on the GPU (as full-screen passes every frame they cost
' ~3.7 ms on the device). tileX is the tile's place in the layer and (kx, ky)
' its layer px per texel; ray positions are in layer px. The far fish drawn
' over the tiles fade by the haze's amount (aqDrawFish).
function aqBakeTile(src as object, tileX as float, kx as float, ky as float, rays as object, ray as object, haze as integer) as object
    b = CreateObject("roBitmap", { width: src.GetWidth(), height: src.GetHeight(), AlphaEnable: true })
    b.DrawObject(0, 0, src)
    for each r in rays
        aqDrawPivot(b, ray, (r.x - tileX) / kx, -40 / ky, 80, 0, r.rot, r.sx / kx, 1150 / 540 / ky, aqRgbaAlpha(r.a))
    end for
    b.DrawRect(0, 0, src.GetWidth(), src.GetHeight(), haze)
    b.Finish()
    ' the gravel is opaque below screen y 940 and always covers the rest
    r = CreateObject("roRegion", b, 0, 0, b.GetWidth(), Int(b.GetHeight() * 940 / 1080) + 1)
    r.SetScaleMode(1)
    return r
end function

' The vignette as four edge bands (regions of the half-size texture), leaving
' out the middle, where its alpha is under 8/255: a quarter of a full-screen
' pass saved, with no visible edge.
sub aqBuildVignette(aq as object)
    b = aq.bm["vignette.png"].GetBitmap()
    w = b.GetWidth()
    h = b.GetHeight()
    top = Int(h * 144 / 540)
    bot = Int(h * 140 / 540)
    side = Int(w * 228 / 960)
    aq.vig = []
    for each q in [[0, 0, w, top], [0, h - bot, w, bot], [0, top, side, h - top - bot], [w - side, top, side, h - top - bot]]
        r = CreateObject("roRegion", b, q[0], q[1], q[2], q[3])
        r.SetScaleMode(1)
        aq.vig.Push({ r: r, x: q[0] * 1920 / w, y: q[1] * 1080 / h, sx: 1920 / w, sy: 1080 / h })
    end for
end sub

' ---------------------------------------------------------------- decor

' A decor piece standing with its base centre at (cx, baseY) in its layer. Plants
' (sway > 0, radians) lean gently around that base.
function aqDecor(aq as object, name as string, cx as float, baseY as float, scale as float, mirror as boolean, sway as float) as object
    a = aq.meta.decor[name]
    ' mirrored textures rather than negative scale, which isn't a documented flip
    uri = aq.k.IMG + "decor_" + name
    if mirror then uri = uri + "_l"
    key = uri + ".png"
    if aq.bm[key] = invalid then aq.bm[key] = aqRegion(key)
    r = aq.bm[key]
    w = a.w * scale
    h = a.h * scale
    ' "_near" textures are stored at half size; meta keeps the full size
    return { r: r, cx: cx, baseY: baseY, w: w, h: h, sx: w / r.GetWidth(), sy: h / r.GetHeight(), pu: r.GetWidth() / 2, pv: r.GetHeight(), sway: sway * 57.29578, per: aqRand(6, 11), ph: Rnd(0) }
end function

sub aqDrawDecor(screen as object, list as object, ox as float, t as float)
    for each d in list
        aqDrawDecorOne(screen, d, ox, t)
    end for
end sub

sub aqDrawDecorOne(screen as object, d as object, ox as float, t as float)
    x = ox + d.cx
    if x + d.w > -40 and x - d.w < 1960
        if d.sway > 0
            u = t / d.per + d.ph
            rot = d.sway * -Cos(6.2831853 * u)
            aqDrawPivot(screen, d.r, x, d.baseY, d.pu, d.pv, rot, d.sx, d.sy, 0)
        else
            screen.DrawScaledObject(Int(x - d.w / 2), Int(d.baseY - d.h), d.sx, d.sy, d.r)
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
        aq.backDecor.Push(aqDecor(aq, d[1], d[0], d[2], d[3], d[4], d[5]))
    end for

    ' Front-row pieces stand on the gravel, each over a soft contact shadow;
    ' small pieces would be buried behind the gravel, so they sit on it.
    aq.grounded = []
    sh = aq.bm["shadow.png"]
    for each d in [[900, "driftwood_large", 1020, false], [1750, "rock_large", 1030, false], [5400, "driftwood_small", 1015, false], [1300, "anubias", 1012, false], [2080, "rock_cluster", 1018, false], [3620, "anubias", 1015, true], [5050, "rock_cluster", 1020, true]]
        w = aq.meta.decor[d[1]].w * 1.05
        aq.grounded.Push({ x: d[0] - w / 2, y: d[2] - 14, sx: w / sh.GetWidth(), sy: 40 / sh.GetHeight(), w: w })
        aq.grounded.Push(aqDecor(aq, d[1], d[0], d[2], 1.0, d[3], 0))
    end for

    ' An air stone: a stream of small bubbles wobbling up to the surface.
    aq.bubbles = []
    for i = 1 to 28
        aq.bubbles.Push({ s: aqRand(3, 9) / 32, jx: aqRand(-3, 3), wob: aqRand(4, 10), ph: aqRand(0, 6.28), per: aqRand(1.8, 3.0), phi: Rnd(0) })
    end for
    aq.bubbleX = 2700
    aq.bubbleY = 975

    ' Light from the rippling surface playing over the substrate and rock faces;
    ' two rows drifting opposite ways, one tile per loop, make it shimmer.
    aq.caustics = [{ a: aqRgbaAlpha(0.12), per: 18, dir: 1, ph: Rnd(0) }, { a: aqRgbaAlpha(0.10), per: 29, dir: -1, ph: Rnd(0) }]
    if aqCausticSheets() < 2 then aq.caustics = [{ a: aqRgbaAlpha(0.16), per: 18, dir: 1, ph: Rnd(0) }]
    ' The tile fades in over its top 60 rows (under 1 % once drawn) and only 300
    ' rows reach the screen bottom, so only rows 60..300 are drawn: GPU fill is
    ' the device's limit.
    b = aq.bm["caustics_strip.png"].GetBitmap()
    aq.caustRegion = CreateObject("roRegion", b, 0, 60, b.GetWidth(), 240)

    ' Fish in front of everything in this layer, including the bottom dwellers.
    front = aq.midFront
    aqAddSchool(aq, front, "clown_loach", 4, 640, 900, [300, 1200], [5, 12])
    aqAddSchool(aq, front, "corydoras", 5, 915, 965, [200, 900], [8, 20])
    aqAddFish(aq, front, "angelfish", 180, 700)
    aqAddFish(aq, front, "betta", 150, 600)
    aqAddFish(aq, front, "guppy", 150, 650)
    aqAddFish(aq, front, "pleco", 935, 965)
end sub

sub aqDrawMidScenery(aq as object, screen as object, ox as float, t as float)
    aqDrawDecor(screen, aq.backDecor, ox, t)

    gr = aq.bm["gravel.png"]
    tileStep = aq.meta.gravel.w - 1
    x = Int(-ox / tileStep) * tileStep
    while x < aq.midW and x + ox < 1920
        screen.DrawObject(Int(ox + x), aq.k.GRAVEL_Y, gr)
        x = x + tileStep
    end while

    sh = aq.bm["shadow.png"]
    shA = aqRgbaAlpha(0.55)
    for each d in aq.grounded
        if d.r = invalid
            if ox + d.x + d.w > 0 and ox + d.x < 1920 then screen.DrawScaledObject(Int(ox + d.x), Int(d.y), d.sx, d.sy, sh, shA)
        else
            aqDrawDecorOne(screen, d, ox, t)
        end if
    end for

    bx = ox + aq.bubbleX
    if bx > -40 and bx < 1960
        bub = aq.bm["bubble.png"]
        y0 = aq.bubbleY
        for each b in aq.bubbles
            u = t / b.per + b.phi
            u = u - Int(u)
            ' rising speeds up a little as the bubble climbs; fades in, then out
            if u < 0.05
                op = 16 * u
            else if u < 0.9
                op = 0.8 - 0.2 * (u - 0.05) / 0.85
            else
                op = 6 * (1 - u)
            end if
            screen.DrawScaledObject(Int(bx + b.jx + Sin(b.ph + u * 12) * b.wob * u), Int(y0 - (y0 - 20) * (u * 0.6 + u * u * 0.4)), b.s, b.s, bub, aqRgbaAlpha(op))
        end for
    end if

    ca = aq.caustRegion
    tile = ca.GetWidth()
    for each c in aq.caustics
        u = t / c.per + c.ph
        off = (u - Int(u)) * tile
        if c.dir > 0 then off = -off else off = off - tile
        x = (Int(-ox / tile) - 1) * tile
        while x < aq.midW + tile and x + ox + off < 1920
            screen.DrawObject(Int(ox + x + off), 840, ca, c.a)
            x = x + tile
        end while
    end for
end sub

' Species given a whole mirrored copy of their sheet at load (aqSheet): the
' small, fast-beating schools, whose per-fish mirror cells would be re-made
' several times a frame. Texture memory decides the list: the device's pool is
' 120 MB and the scene left ~9 MB free; these two cost ~5.3 MB.
function aqPreMirrored() as object
    return ["neon_tetra", "guppy"]
end function

' Caustic sheets over the substrate: 2 drift opposite ways and shimmer; 1 is a
' single sliding sheet that saves ~0.75 ms of GPU per frame on the device.
function aqCausticSheets() as integer
    return 2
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
        aq.nearDecor.Push(aqDecor(aq, p[1] + "_near", p[0], 1160, p[2], Rnd(0) < 0.5, 0.025))
    end for
end sub

' ---------------------------------------------------------------- frame

sub aqUpdate(aq as object, t as float, dt as float)
    aqUpdateSchools(aq, t)
    ' values every fish shares this frame; each fish steers on one frame in three
    k = dt * 2
    if k > 1 then k = 1
    ' one shared AA, reused: a new one every frame is garbage the collector
    ' has to sweep, which shows as an occasional dropped frame on the device
    fr = aq.fr
    fr.t = t
    fr.dt = dt
    fr.ease = k
    fr.bob = 6.2831853 * t / 3
    aq.frame = (aq.frame + 1) mod 3
    n = aq.frame
    for each g in aq.groups
        for each f in g.fish
            aqUpdateFish(f, fr, f.tick = n)
        end for
    end for
end sub

sub aqDraw(aq as object, screen as object, t as float)
    k = aq.k
    cam = (1 - Cos(6.2831853 * t / k.PAN_SECONDS)) / 2 * k.CAM

    ' the background tiles cover the whole screen at every pan position, so
    ' they replace a Clear, and are drawn opaque (no blending)
    ox = -cam * aq.pBg
    screen.SetAlphaEnable(false)
    for each tl in aq.tiles
        screen.DrawScaledObject(Int(ox + tl.x), 0, tl.sx, tl.sy, tl.r)
    end for
    screen.SetAlphaEnable(true)
    aqLap(aq, "bg")

    aqDrawFish(aq, screen, aq.far, -cam * aq.far.p, t)
    aqLap(aq, "fishFar")


    ox = -cam
    aqDrawFish(aq, screen, aq.midBack, ox, t)
    aqLap(aq, "fishMid")
    aqDrawMidScenery(aq, screen, ox, t)
    aqLap(aq, "mid")
    aqDrawFish(aq, screen, aq.midFront, ox, t)
    aqLap(aq, "fishMid")

    ox = -cam * aq.nearFish.p
    aqDrawFish(aq, screen, aq.nearFish, ox, t)
    aqLap(aq, "fishNear")
    aqDrawDecor(screen, aq.nearDecor, ox, t)
    aqLap(aq, "near")

    for each v in aq.vig
        screen.DrawScaledObject(v.x, v.y, v.sx, v.sy, v.r)
    end for
    aqLap(aq, "vignette")
end sub

' Dev aid: per-section frame time, printed every 5 s on the debug console when
' aqProfile() is true. Each lap adds the ms since the previous lap to its key.
function aqProfile() as boolean
    return true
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
