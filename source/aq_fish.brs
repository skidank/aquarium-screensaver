' Fish for the Aquarium screensaver: each one is a point moving in 3D within its
' layer, steered every frame toward a target, and drawn from a sprite sheet.
'
'   x, y     layer px (the centre of the fish at depth scale 1)
'   z        depth within the layer, -1 (back) .. 1 (front); scale 1 + DEPTH_K z
'   yaw      heading in the x-z plane: 0 = nose right, pi/2 = toward the camera,
'            pi = left, 3pi/2 = away
'   pitch    nose up positive
'
' Only yaw is baked into the sprites: one sheet row per view, 15 degrees apart
' over -90..90 (tail-on, right profile, head-on), the swim cycle along the row;
' the other half of the circle is the same views mirrored (aqMirrored). Between two views the
' nearer one is stretched horizontally to the width the fish has at its true
' angle (the sheet carries each view's measured width), so a turn is one solid
' fish narrowing and widening continuously, with no crossfade; views switch
' where the two stretched widths agree. Pitch is a draw-time rotation of
' profile views and bank a rotation of head-on/tail-on views (aqDrawFish), so
' one angle covers both. Depth scale, perspective and fog are per draw too.
'
' Behaviour per fish is two modes:
'   cruise  swim toward the target; on arrival pick the next one (lone fish may
'           stop for a rest instead); turns are the heading walking round at
'           the species' turn rate, so a target behind makes a 3D arc through
'           head-on or tail-on, never an in-place flip
'   idle    hang in the water, creeping forward with a slight bob, levelling out
'           (a lone guppy nose-up; discus and angelfish nudge their heading)
' Speed eases toward a target speed set by the fish's temperament and mood (lone
' fish) or by keeping up with its school, and the tail beat follows the speed.
' Nothing is segmented, and every visible quantity is continuous: heading and
' pitch turn with eased angular velocity (accelerations are capped), speed and
' tail-beat rate ease, and target or school changes only move what the fish
' steers toward.

' Per-species swim behaviour. speed is px/s at fish scale 1; stopChance is the
' chance per target that a lone fish pauses for a rest; turnT sets the top turn
' rate (pi / (2 turnT); with the easing in and out a reversal takes about
' 2 turnT + 0.6 s, about 1.2 s for a neon; an arcR fish cruising turns slower,
' in an arc); drift is
' how fast a resting fish creeps forward (bottom dwellers sit still); dart is
' [mean seconds between darts (per lone fish, or per school), peak px/s,
' burst seconds] (aqDart); mild: a gentle dart (betta, discus: slow fish by
' their rules) -- a small swerve, no sharper turn, the tail at its cruising
' rate. maxPitch in degrees; zBand is the depth range; floor fish keep to the
' gravel, so they get no vertical perspective. nudge: a resting fish adjusts
' its heading in small steps every few seconds (discus, angelfish: by their
' rules, else they hang frozen); restPitch: degrees nose-up a resting lone fish
' holds (the guppy hovers nose-up).
function aqSpecies() as object
    sp = {
        neon_tetra:  { speed: 110, freq: 4.0, pauseMin: 0, pauseMax: 1, stopChance: 0.05, turnT: 0.3, drift: 7, dart: [90, 480, 0.45] }
        guppy:       { speed: 80,  freq: 3.0, pauseMin: 0, pauseMax: 3, stopChance: 0.15, turnT: 0.38, drift: 6, blend: true, restPitch: 15, dart: [150, 380, 0.4] }
        betta:       { speed: 35,  freq: 1.2, pauseMin: 2, pauseMax: 8, stopChance: 0.4, turnT: 0.75, drift: 4, blend: true, xfade: true, arcR: 0.4, pivot: 0.15, dart: [400, 55, 0.45], mild: true }
        angelfish:   { speed: 45,  freq: 1.4, pauseMin: 1, pauseMax: 6, stopChance: 0.3, turnT: 0.85, drift: 5, xfade: true, arcR: 0.6, pivot: 0.12, nudge: true, dart: [300, 215, 0.5] }
        discus:      { speed: 40,  freq: 1.8, pauseMin: 1, pauseMax: 6, stopChance: 0.3, turnT: 0.8, drift: 4, blend: true, xfade: true, arcR: 0.6, pivot: 0.12, nudge: true, dart: [300, 60, 0.5], mild: true }
        clown_loach: { speed: 70,  freq: 2.6, pauseMin: 0, pauseMax: 2, stopChance: 0.1, turnT: 0.5, drift: 6, xfade: true, arcR: 0.4, pivot: 0.25, blend: true, dart: [120, 330, 0.5] }
    }
    for each name in sp
        c = sp[name]
        c.yawRate = 3.1415927 / (2 * c.turnT)
        c.yawAcc = c.yawRate / 0.4      ' full turn rate reached in 0.4 s
        c.pitchRate = c.yawRate * 0.6
        c.pitchAcc = c.pitchRate / 0.5
        if c.maxPitch = invalid then c.maxPitch = 30
        c.maxPitch = c.maxPitch * 0.017453293
        if c.zBand = invalid then c.zBand = [-1, 1]
        if c.floor = invalid then c.floor = false
        ' arcR: a cruising fish turns in an arc of at least this many body
        ' lengths (~200 px at scale 1) rather than pivoting at the species rate;
        ' pivot: the fraction of that rate it keeps at a standstill, so a
        ' hovering fish still turns, gently, nearly in place (as discus and
        ' angelfish do). Big near fish turning slowly in arcs also spread their
        ' view switches out (each one a visible step on the device otherwise).
        if c.arcR = invalid then c.arcR = 0
        if c.pivot = invalid then c.pivot = 1
        if c.mild = invalid then c.mild = false
        if c.nudge = invalid then c.nudge = false
        if c.restPitch = invalid then c.restPitch = 0
        c.restPitch = c.restPitch * 0.017453293
    end for
    return sp
end function

function aqDepthK() as float
    return 0.35
end function

' ---------------------------------------------------------------- sheets

' One species' sheet as regions: cells[row * frames + f], row r showing yaw
' yawList[r], ascending over -90..90 (the engine mirrors it for the other
' half); the views can crowd toward head-on and tail-on, where the outline
' changes fastest. rpAt[d] is the fractional row for yaw d - 90 degrees.
' Each row's cells are cropped tight to that row's extent (rows[r] = [w, h]);
' pivots[r] = [x, y] is where the fish's origin (the pivot) sits in them
' (older sheets, cropped about the centre, have none: the middle), and they are
' shelf-packed onto one or
' more pages (sheet_<name>.png, sheet_<name>_1.png, ...) at cells[i] = [page,
' x, y]; tools/fish3d/pack.py makes them. Each region scales
' bilinearly. Returns invalid if a page can't be loaded (texture memory short):
' that species is then left out rather than crashing the screensaver.
' Where the fish's origin is in a cell as drawn: a sheet cell (kind 0) is
' cropped to its own extent at off[i] = [ox, oy, w, h] inside its row's box,
' whose pivot is pivots[row]; a whole-mirrored-sheet cell (1) is that cell
' mirrored; a per-fish mirror slot (2) holds the whole row box mirrored.
function aqPivot(sh as object, row as integer, i as integer, kind as integer) as object
    pv = sh.pivots[row]
    if kind = 2 then return [sh.rows[row][0] - pv[0], pv[1]]
    o = sh.off[i]
    px = pv[0] - o[0]
    if kind = 1 then px = o[2] - px
    return [px, pv[1] - o[1]]
end function

function aqSheet(sh as object, uri as string, preMirror as boolean) as object
    r = { cw: sh.cw, ch: sh.ch, frames: sh.frames, yaws: sh.yaws, widths: sh.widths, scale: sh.scale, rows: sh.rows, pivots: sh.pivots, cells: [], mcells: invalid }
    if r.pivots = invalid
        ' sheets cropped about the cell centre: the pivot is the middle
        r.pivots = []
        for each q in sh.rows
            r.pivots.Push([q[0] / 2, q[1] / 2])
        end for
    end if
    r.rpAt = []
    ys = sh.yawList
    k = 0
    for d = 0 to 180
        deg = d - 90
        while k < sh.yaws - 2 and deg > ys[k + 1]
            k = k + 1
        end while
        r.rpAt.Push(k + (deg - ys[k]) / (ys[k + 1] - ys[k] + 0.0))
    end for
    base = Left(uri, Len(uri) - 4)
    bmps = []
    for k = 0 to sh.pages - 1
        u = uri
        if k > 0 then u = base + "_" + k.ToStr() + ".png"
        b = CreateObject("roBitmap", u)
        if b = invalid then return invalid
        bmps.Push(b)
    end for
    ' each cell's own crop in its row's box (older sheets: the whole box)
    r.off = []
    for i = 0 to sh.yaws * sh.frames - 1
        q = sh.cells[i]
        rw = sh.rows[Int(i / sh.frames)]
        if q.Count() > 3
            r.off.Push([q[5], q[6], q[3], q[4]])
        else
            r.off.Push([0, 0, rw[0], rw[1]])
        end if
        o = r.off[i]
        reg = aqSubRegion(bmps[q[0]], q[1], q[2], o[2], o[3])
        if reg = invalid then return invalid
        r.cells.Push(reg)
    end for
    ' A whole mirrored copy of the sheet (see aqMirrored for why mirroring is
    ' never done at draw time): a cell at x lands at pageWidth - x - w. Without
    ' the memory for it, the fish fall back to per-fish mirror cells.
    if preMirror
        mbmps = []
        for each b in bmps
            m = CreateObject("roBitmap", { width: b.GetWidth(), height: b.GetHeight(), AlphaEnable: false })
            if m = invalid then exit for
            m.Clear(0)
            m.DrawScaledObject(b.GetWidth(), 0, -1, 1, b)
            m.Finish()
            mbmps.Push(m)
        end for
        if mbmps.Count() = bmps.Count()
            mc = []
            for i = 0 to sh.yaws * sh.frames - 1
                q = sh.cells[i]
                o = r.off[i]
                reg = aqSubRegion(mbmps[q[0]], mbmps[q[0]].GetWidth() - q[1] - o[2], q[2], o[2], o[3])
                if reg = invalid then exit for
                mc.Push(reg)
            end for
            if mc.Count() = sh.yaws * sh.frames then r.mcells = mc
        end if
    end if
    ' the largest cell of any row, for per-fish mirror bitmaps
    r.mw = 0
    r.mh = 0
    for each q in sh.rows
        if q[0] > r.mw then r.mw = q[0]
        if q[1] > r.mh then r.mh = q[1]
    end for
    ' the half-cycle frame offset that makes a mirrored view match the
    ' unmirrored one at head-on and tail-on (the body wave and head sway both
    ' reverse half a beat on)
    r.half = Int(r.frames / 2)
    r.last = r.yaws - 1
    return r
end function

' ---------------------------------------------------------------- population

' yTop/yBot bound the fish's centre (at depth scale 1); speeds are per unit of
' fish scale.
function aqAddFish(aq as object, g as object, name as string, yTop as float, yBot as float) as object
    if aq.sheets[name] = invalid then return invalid   ' its sheet didn't load
    s = g.fishS
    sp = aq.spec[name]
    f = {
        sh: aq.sheets[name], c: sp, s: s, name: name
        speedS: sp.speed * s, driftS: sp.drift * s
        b: [150, yTop, g.w - 150, yBot]
        zLo: sp.zBand[0], zHi: sp.zBand[1]
        school: invalid
        ' lone fish each get a temperament (some individuals are just livelier)
        ' and wander between moods; schools keep to the species pace together
        temper: aqRand(0.8, 1.25), mood: 1, moodLeft: 0
        idle: false, modeT: 0, turnDir: 0
        pitch: 0, pitchWant: 0, w: 0, wp: 0, tick: Int(Rnd(0) * 3)
        phase: Rnd(0), beat: sp.freq, beatK: aqRand(0.85, 1.15), bobPh: aqRand(0, 6.28), bobK: 0
        row: 0, flip: false, stretch: 1, vw: 1, mirIdx: [-1, -1], mirRow: [-1, -1], mirBmps: invalid
        xfade: sp.xfade <> invalid, xT: 0, xRow: -1, xFlip: false
        ' coarse stepping in a coarse group, on only while the beat is fast
        ' (aqDrawFish); a resting fish's heading and next nudge (aqSteer)
        coarse: false, restYaw: 0, nudgeAt: 0
        ' off-screen fish update every 4th frame (aqUpdate): their slot and the
        ' time saved up since their last update
        slot: aq.fishCount mod 4, slowDt: 0
        ' darting (aqDart): burst and glide time left, the speed's rate of
        ' change meanwhile, a school dart still to start, the next lone dart
        dartT: 0, glideT: 0, dartEl: 0, dragK: 0, dartPend: false, dartWait: 0, dartYaw: 0
        dartIn: aqDartGap(sp)
    }
    aq.fishCount = aq.fishCount + 1
    f.speed = f.speedS * f.temper * aqRand(0.85, 1.15)
    f.v = f.speed
    f.vT = f.speed
    f.x = aqRand(f.b[0], f.b[2])
    f.y = aqRand(f.b[1], f.b[3])
    f.z = aqRand(f.zLo, f.zHi)
    ' the first update finds the fish "arrived" (modeT 0) and picks a target
    f.tx = f.x
    f.ty = f.y
    f.tz = f.z
    f.yaw = aqRand(0, 0.3)
    if Rnd(0) < 0.5 then f.yaw = f.yaw + 3.1415927
    aqFace(f)
    ' the fastest tail beat a dart may reach (x the species rate): the live
    ' frame rate kept under ~40/s where the species allows, never below the
    ' ordinary cruising cap of 1.6 (discus and neon already run ~50/s there)
    f.beatMax = 40 / (sp.freq * f.sh.frames * f.beatK)
    if f.beatMax > 2.5 then f.beatMax = 2.5
    if f.beatMax < 1.6 then f.beatMax = 1.6
    ' Slow beaters (blend: betta, discus; and guppy, clown loach, whose
    ' mirrored sheets make the blend's second cell free) blend each swim frame into
    ' the next (aqDrawFish) while their live frame rate (frames x beat) is
    ' under 24 a second; otherwise their picture steps every 40-300 ms, which
    ' reads as chunky on a big near fish (the discus, at 16 frames, when it
    ' hovers or swims slowly; seen on the device). Not the angelfish: its trailing filaments and see-through fins
    ' move far between frames, so the pair shows a double that snaps back to
    ' one at each frame change, a flicker worse than the stepping.
    f.blend = sp.blend <> invalid
    ' xfade: big fish whose turns showed each switch between views as a step
    ' on the device (discus, angelfish, clown loach, betta) fade the old view out over the new one
    ' (aqView, aqDrawFish). Only while switching, so a fish held between two
    ' views is still one clean picture, not a double exposure.
    ' A fish of a species without a whole mirrored sheet gets its own mirror
    ' bitmaps now, at load, while texture memory is easy to account for: one
    ' cell slot, or two for a blending fish (this frame and the next), each a
    ' bitmap of its own so clearing one never touches the other; if they can't
    ' be had, the fish is drawn unmirrored when it faces the other way.
    if f.sh.mcells = invalid
        slots = 1
        if f.blend or f.xfade then slots = 2
        bmps = []
        regsAll = []
        for k = 0 to slots - 1
            b = CreateObject("roBitmap", { width: f.sh.mw, height: f.sh.mh, AlphaEnable: false })
            if b = invalid then exit for
            b.Clear(0)
            regs = []
            for each q in f.sh.rows
                reg = aqSubRegion(b, 0, 0, q[0], q[1])
                if reg = invalid then exit for
                regs.Push(reg)
            end for
            if regs.Count() < f.sh.rows.Count() then exit for
            bmps.Push(b)
            regsAll.Push(regs)
        end for
        if bmps.Count() = slots
            f.mirBmps = bmps
            f.mirRegs = regsAll
        end if
    end if
    g.fish.Push(f)
    return f
end function

' A school shares a goal that hops every few seconds; each member swims to the
' goal plus its own jitter, so the group stretches and regroups naturally.
sub aqAddSchool(aq as object, g as object, name as string, count as integer, yTop as float, yBot as float, hop as object, pauseRange as object)
    if aq.sheets[name] = invalid then return   ' its sheet didn't load
    s = g.fishS
    sp = aq.spec[name]
    sc = {
        b: [300, yTop, g.w - 300, yBot]
        zLo: sp.zBand[0], zHi: sp.zBand[1]
        hop: [hop[0] * s, hop[1] * s], pauseRange: pauseRange, wait: aqRand(pauseRange[0], pauseRange[1])
        members: []
        dartIn: aqDartGap(sp)
    }
    sc.goal = [aqRand(sc.b[0], sc.b[2]), aqRand(sc.b[1], sc.b[3]), aqRand(sc.zLo, sc.zHi)]
    dir = aqRand(0, 0.1)
    if Rnd(0) < 0.5 then dir = dir + 3.1415927
    for i = 1 to count
        f = aqAddFish(aq, g, name, yTop, yBot)
        f.school = sc
        f.temper = 1
        f.speed = f.speedS * aqRand(0.85, 1.15)
        f.offset = [aqRand(-150, 150) * s, aqRand(-70, 70) * s, aqRand(-0.25, 0.25)]
        f.x = aqClamp(sc.goal[0] + f.offset[0], f.b[0], f.b[2])
        f.y = aqClamp(sc.goal[1] + f.offset[1], f.b[1], f.b[3])
        f.z = aqClamp(sc.goal[2] + f.offset[2], f.zLo, f.zHi)
        f.yaw = dir + aqRand(0, 0.2)
        aqFace(f)
        sc.members.Push(f)
    end for
    aq.schools.Push(sc)
end sub

' Hop each school's goal when its pause is up (a countdown of dt, so it is
' exact however long the screensaver runs). Members re-read the goal when they
' next pick a target, so a hop never interrupts anyone.
sub aqUpdateSchools(aq as object, dt as float)
    for each sc in aq.schools
        sc.wait = sc.wait - dt
        if sc.wait <= 0
            b = sc.b
            dir = 1
            if Rnd(0) < 0.5 then dir = -1
            x = sc.goal[0] + dir * aqRand(sc.hop[0], sc.hop[1])
            if x < b[0] or x > b[2] then x = sc.goal[0] - dir * aqRand(sc.hop[0], sc.hop[1])
            sc.goal = [aqClamp(x, b[0], b[2]), aqRand(b[1], b[3]), aqRand(sc.zLo, sc.zHi)]
            sc.wait = aqRand(sc.pauseRange[0], sc.pauseRange[1])
        end if
        sc.dartIn = sc.dartIn - dt
        if sc.dartIn <= 0 then aqSchoolDart(sc)
    end for
end sub

' ---------------------------------------------------------------- darting

' Now and then a fish, or a whole school at once, darts: a quick burst a little
' off its heading (a startle), then a glide with the tail still while it slows
' back to its pace. Seconds until the next dart: around the species' mean.
function aqDartGap(c as object) as float
    if aqDartDemo() then return 1e9   ' the demo picks every dart itself
    return c.dart[0] * aqRand(0.4, 1.6)
end function

' A refused dart (no room, a milling school) tries again this soon.
function aqDartRetry() as float
    if aqDartDemo() then return 1e9
    return aqRand(3, 8)
end function

' Which way to dart from heading yaw0: swerved off it to whichever side leaves
' the more room in the band, or -1 when neither side has room for most of it.
' The room is measured to the end point clamped into the band, and that point
' must still lie within about 1 rad of the heading (at an edge the clamp can
' leave room only sideways, which would make a 90-degree swerve).
function aqDartYaw(x as float, z as float, yaw0 as float, b as object, zLo as float, zHi as float, d as float, mild as boolean) as float
    off = aqRand(0.25, 0.8)
    if mild then off = aqRand(0.1, 0.35)
    if Rnd(0) < 0.5 then off = -off
    found = false
    best = 0
    bestD = 0.6 * d
    c0 = Cos(yaw0)
    s0 = Sin(yaw0)
    for each o in [off, -off]
        yw = yaw0 + o
        tx = aqClamp(x + Cos(yw) * d, b[0], b[2])
        tz = aqClamp(z + Sin(yw) * d / 600, zLo, zHi)
        dx = tx - x
        dz = (tz - z) * 600
        dd = Sqr(dx * dx + dz * dz)
        if dd > bestD and dx * c0 + dz * s0 > 0.54 * dd
            found = true
            best = yw
            bestD = dd
        end if
    end for
    if not found then return -1
    while best >= 6.2831853
        best = best - 6.2831853
    end while
    while best < 0
        best = best + 6.2831853
    end while
    return best
end function

' How far a dart carries: the burst plus the glide out of it.
function aqDartDist(f as object) as float
    return f.c.dart[1] * f.s * (f.c.dart[2] + 0.6)
end function

' Burst off along yaw at the species' dart speed for its burst time, then
' glide on to the end point and carry on from there.
sub aqDart(f as object, yaw as float)
    c = f.c
    b = f.b
    d = aqDartDist(f)
    f.idle = false
    f.turnDir = 0
    f.tx = aqClamp(f.x + Cos(yaw) * d, b[0], b[2])
    f.ty = aqClamp(f.y + aqRand(-0.15, 0.15) * d, b[1], b[3])
    f.tz = aqClamp(f.z + Sin(yaw) * d / 600, f.zLo, f.zHi)
    ' at least half again its current speed, so a dart from a brisk pace
    ' still shows as a burst
    f.vT = c.dart[1] * f.s
    if f.vT < f.v * 1.5 then f.vT = f.v * 1.5
    ' head for it now (aqSteer only runs one frame in three)
    f.yawWant = yaw
    ' (y moves at v but the run at v x depth scale: aqUpdateFish)
    kk = 1 + 0.35 * f.z
    if c.floor then kk = 1
    p = aqAtan2((f.y - f.ty) * kk, d)
    if p > c.maxPitch then p = c.maxPitch
    if p < -c.maxPitch then p = -c.maxPitch
    f.pitchWant = p
    f.dartT = c.dart[2]
    f.dartEl = 0
    f.glideT = 0
    f.modeT = c.dart[2] + 3
end sub

' A lone fish's dart, away from the edge of its band if it is near one.
' Refused (no room, or still darting), it tries again in a few seconds, so
' the species' mean interval holds.
function aqLoneDart(f as object) as boolean
    f.dartIn = aqDartRetry()
    if f.dartT > 0 or f.glideT > 0 then return false
    yw = aqDartYaw(f.x, f.z, f.yaw, f.b, f.zLo, f.zHi, aqDartDist(f), f.c.mild)
    if yw < 0 then return false
    aqDart(f, yw)
    f.dartIn = aqDartGap(f.c)
    return true
end function

' The whole school darts one way, the startle running through it over a
' fraction of a second; its goal moves on with it, so it regroups there.
function aqSchoolDart(sc as object) as boolean
    m = sc.members
    if m.Count() = 0 then return false
    f0 = m[0]
    sc.dartIn = aqDartRetry()   ' if refused, try again soon
    ' the school's mean heading
    cx = 0
    cz = 0
    for each f in m
        cx = cx + f.cy
        cz = cz + f.sy
    end for
    ' a milling school (no shared heading) doesn't dart this time
    if cx * cx + cz * cz < 0.25 * m.Count() * m.Count() then return false
    yaw0 = aqAtan2(cz, cx)
    if yaw0 < 0 then yaw0 = yaw0 + 6.2831853
    d = aqDartDist(f0)
    yw = aqDartYaw(sc.goal[0], sc.goal[2], yaw0, sc.b, sc.zLo, sc.zHi, d, f0.c.mild)
    if yw < 0 then return false
    ' members facing well away, or with no room of their own (a straggler at
    ' the band's edge), sit it out and catch up with the moved goal later
    cw = Cos(yw)
    sw = Sin(yw)
    n = 0
    for each f in m
        if f.cy * cw + f.sy * sw > 0.36 and f.dartT <= 0 and f.glideT <= 0
            tx = aqClamp(f.x + cw * d, f.b[0], f.b[2])
            tz = aqClamp(f.z + sw * d / 600, f.zLo, f.zHi)
            dx = tx - f.x
            dz = (tz - f.z) * 600
            if dx * cw + dz * sw > 0.5 * d
                f.dartPend = true
                f.dartWait = aqRand(0, 0.25)
                f.dartYaw = yw
                n = n + 1
            end if
        end if
    end for
    if n = 0 then return false
    sc.dartIn = aqDartGap(f0.c)
    sc.goal = [aqClamp(sc.goal[0] + Cos(yw) * d * 1.5, sc.b[0], sc.b[2]), sc.goal[1], aqClamp(sc.goal[2] + Sin(yw) * d * 1.5 / 600, sc.zLo, sc.zHi)]
    if sc.wait < 3 then sc.wait = 3
    return true
end function

' ---------------------------------------------------------------- behaviour

' A lone fish's pace for the next few targets: mostly an easy cruise, sometimes
' lazy or brisk, now and then a short dash.
sub aqPickMood(f as object)
    r = Rnd(0)
    if r < 0.25
        f.mood = aqRand(0.6, 0.8)
        f.moodLeft = Int(aqRand(2, 5))
    else if r < 0.75
        f.mood = aqRand(0.9, 1.1)
        f.moodLeft = Int(aqRand(2, 6))
    else if r < 0.95
        f.mood = aqRand(1.2, 1.45)
        f.moodLeft = Int(aqRand(1, 4))
    else
        f.mood = aqRand(1.6, 1.8)
        f.moodLeft = 1
    end if
end sub

' Where to swim next, and how fast.
sub aqRetarget(f as object)
    b = f.b
    s = f.s
    f.idle = false
    f.turnDir = 0
    if f.school <> invalid
        ' members shuffle around within the school instead of holding formation
        sc = f.school
        o = f.offset
        f.offset = [aqClamp(o[0] + aqRand(-40, 40) * s, -150 * s, 150 * s), aqClamp(o[1] + aqRand(-20, 20) * s, -70 * s, 70 * s), aqClamp(o[2] + aqRand(-0.1, 0.1), -0.25, 0.25)]
        f.tx = aqClamp(sc.goal[0] + f.offset[0], b[0], b[2])
        f.ty = aqClamp(sc.goal[1] + f.offset[1], b[1], b[3])
        f.tz = aqClamp(sc.goal[2] + f.offset[2], f.zLo, f.zHi)
        ' cruise speed drifts a little; stragglers hurry to catch up
        base = f.speedS
        if Abs(f.tx - f.x) > 500 * s then base = base * 1.4
        f.speed = aqClamp(f.speed * aqRand(0.92, 1.08) + (base - f.speed) * 0.2, f.speedS * 0.6, f.speedS * 1.6)
        f.vT = f.speed
        f.modeT = aqRand(2, 4)
        return
    end if
    ' a wander point, mostly nearby, sometimes far across the tank
    reach = 600 * s
    if Rnd(0) < 0.3 then reach = 2500 * s
    dx = aqRand(0.25, 1) * reach
    if Rnd(0) < 0.5 then dx = -dx
    ' an arcing fish keeps its targets an arc's width from the ends of its
    ' band, so a turn back at either end has room instead of running out
    m = f.c.arcR * 200 * s * 1.5
    if m > 0 and b[2] - b[0] > 4 * m
        f.tx = aqClamp(f.x + dx, b[0] + m, b[2] - m)
    else
        f.tx = aqClamp(f.x + dx, b[0], b[2])
    end if
    dx = Abs(f.tx - f.x)
    ' keep climbs and dives shallow enough to finish on the way there
    f.ty = aqClamp(f.y + aqRand(-0.5, 0.5) * (dx + 100 * s), b[1], b[3])
    ' half the traverses visibly change depth
    f.tz = aqRand(f.zLo, f.zHi)
    if Rnd(0) < 0.5
        n = 0
        while Abs(f.tz - f.z) < 0.4 and n < 8
            f.tz = aqRand(f.zLo, f.zHi)
            n = n + 1
        end while
    end if
    ' lone fish ease toward their current mood's pace target by target
    if f.moodLeft <= 0 then aqPickMood(f)
    f.moodLeft = f.moodLeft - 1
    v = f.speed * aqRand(0.94, 1.06) + (f.speedS * f.temper * f.mood - f.speed) * 0.5
    f.speed = aqClamp(aqClamp(v, f.speed * 0.85, f.speed * 1.2), f.speedS * 0.5, f.speedS * 1.9)
    f.vT = f.speed
    f.modeT = 30
end sub

' Rest: drift on slowly along the heading (bottom dwellers sit still).
sub aqIdle(f as object, seconds as float)
    f.idle = true
    f.modeT = seconds
    f.vT = f.driftS * aqRand(0.7, 1.3)
    f.yawWant = f.yaw
    f.restYaw = f.yaw
    f.nudgeAt = seconds - aqRand(0.8, 2)
end sub

' Reached the target (or gave up on it).
sub aqArrive(f as object)
    if f.school <> invalid
        ' a member at its spot hovers briefly, then looks for the school again
        if f.idle = false and Rnd(0) < 0.5
            aqIdle(f, aqRand(0.3, 0.8))
        else
            aqRetarget(f)
        end if
    else if f.idle
        ' setting off from rest is where a lone fish picks a fresh pace
        aqPickMood(f)
        f.speed = aqClamp(f.speedS * f.temper * f.mood * aqRand(0.95, 1.05), f.speedS * 0.5, f.speedS * 1.9)
        f.moodLeft = f.moodLeft + 1
        aqRetarget(f)
    else if Rnd(0) < f.c.stopChance
        aqIdle(f, aqRand(f.c.pauseMin, f.c.pauseMax) + 0.3)
    else
        aqRetarget(f)
    end if
end sub

' Point the fish along f.yaw (0..2pi) as it is placed.
sub aqFace(f as object)
    f.yawWant = f.yaw
    f.cy = Cos(f.yaw)
    f.sy = Sin(f.yaw)
    f.row = -1
    aqView(f)
end sub

' Which sheet row shows the fish's yaw, mirrored or not, and how much to stretch
' it horizontally. A yaw past head-on or tail-on is the view reflected about 90
' degrees, drawn mirrored; the row coordinate is continuous
' through that reflection, so the flip lands between two identical views. The
' row changes where the two candidate rows need equally large stretches (with
' 4 % hysteresis), so the switch shows no jump in width.
sub aqView(f as object)
    sh = f.sh
    deg = f.yaw * 57.29578
    flip = false
    if deg > 180 then deg = deg - 360
    if deg > 90
        deg = 180 - deg
        flip = true
    else if deg < -90
        deg = -180 - deg
        flip = true
    end if
    d = deg + 90
    if d < 0 then d = 0
    if d > 180 then d = 180
    i = Int(d)
    if i > 179 then i = 179
    rp = sh.rpAt[i] + (sh.rpAt[i + 1] - sh.rpAt[i]) * (d - i)
    if rp < 0 then rp = 0
    if rp > sh.last then rp = sh.last
    lo = Int(rp)
    if lo >= sh.last then lo = sh.last - 1
    ws = sh.widths
    wl = ws[lo]
    w = wl + (ws[lo + 1] - wl) * (rp - lo)
    row = f.row
    if row <> lo and row <> lo + 1
        row = lo
        if rp - lo > 0.5 then row = lo + 1
    end if
    other = lo + lo + 1 - row
    rc = w / ws[row]
    if rc < 1 then rc = 1 / rc
    ro = w / ws[other]
    if ro < 1 then ro = 1 / ro
    if ro * 1.04 < rc then row = other
    ' two views about as wide (the open pectorals set the width head-on and
    ' at the next view) never trip the width test, so the nearer one by
    ' angle wins, with a little hysteresis; else the end view is never drawn
    ' and the switch to the mirror at 90 degrees jumps a whole view
    if Abs(ws[lo + 1] - wl) < 0.06 * w
        if row = lo and rp - lo > 0.54 then row = lo + 1
        if row = lo + 1 and rp - lo < 0.46 then row = lo
    end if
    f.stretch = w / ws[row]
    f.vw = w
    ' (a fade in progress runs to the end: restarted, its top layer snapped to the
    ' next view at high alpha, a full view step just one view late)
    if f.xfade and f.xT <= 0 and f.row >= 0 and (row <> f.row or flip <> f.flip)
        f.xRow = f.row
        f.xFlip = f.flip
        f.xT = 1
    end if
    f.row = row
    f.flip = flip
end sub

' Where the fish wants to head (design section 4.4, steps 1-3), refreshed on
' every third frame (staggered across fish): the atan2s are the expensive part
' of a fish, and a heading 50 ms stale is invisible. Also where it arrives,
' rests, wakes, and gets held inside its band.
sub aqSteer(f as object)
    c = f.c
    s = f.s
    ZPX = 600   ' one depth unit is about this many px of travel
    if f.dartT > 0
        ' mid-burst: keep going whatever the target
    else if f.idle
        if f.modeT <= 0 then aqArrive(f)
    else
        dx = f.tx - f.x
        dy = f.ty - f.y
        dz = (f.tz - f.z) * ZPX
        d2 = dx * dx + dy * dy + dz * dz
        r = 60 * s
        if d2 < r * r or f.modeT <= 0
            aqArrive(f)
        else if d2 < 40000 * s * s and dx * f.cy + dz * f.sy < 0
            ' overshot close by: don't loop back for it
            aqArrive(f)
        end if
    end if

    if f.idle
        ' level out (or, a guppy, nose up) and keep the heading; a nudging
        ' species shifts it a little now and then, about where it came to rest
        ' (so the nudges wander round it, not away), at its slow pivot rate
        f.turnDir = 0
        if f.school = invalid
            f.pitchWant = c.restPitch
        else
            f.pitchWant = 0
        end if
        if not c.nudge
            f.yawWant = f.yaw
        else if f.modeT <= f.nudgeAt
            n = aqRand(0.15, 0.4)
            if Rnd(0) < 0.5 then n = -n
            y = f.restYaw + n
            if y < 0 then y = y + 6.2831853
            if y >= 6.2831853 then y = y - 6.2831853
            f.yawWant = y
            f.nudgeAt = f.modeT - aqRand(1.5, 3.5)
        end if
    else
        dx = f.tx - f.x
        dz = (f.tz - f.z) * ZPX
        yw = aqAtan2(dz, dx)
        if yw < 0 then yw = yw + 6.2831853
        f.yawWant = yw
        ' aim for the target: y moves at v but the run at v x depth scale
        ' (aqUpdateFish), so the climb is steepened by that scale
        kk = 1 + 0.35 * f.z
        if c.floor then kk = 1
        p = aqAtan2((f.y - f.ty) * kk, Sqr(dx * dx + dz * dz))
        if p > c.maxPitch then p = c.maxPitch
        if p < -c.maxPitch then p = -c.maxPitch
        f.pitchWant = p
        dyaw = yw - f.yaw
        if dyaw > 3.1415927 then dyaw = dyaw - 6.2831853
        if dyaw < -3.1415927 then dyaw = dyaw + 6.2831853
        ad = Abs(dyaw)
        if ad > 2.6 and f.turnDir = 0
            ' a reversal: the shorter arc, unless the target is about level in
            ' depth, when it mostly swings round toward the camera
            if Abs(dz) < 0.2 * ZPX
                ' swing round through whichever side has the depth to arc in
                ' (yaw rising swings a fish heading +x toward +z); with about
                ' as much either way, mostly toward the camera
                room = (f.zHi - f.z) - (f.z - f.zLo)
                side = 1
                if room < -0.2 or (room <= 0.2 and Rnd(0) >= 0.6) then side = -1
                f.turnDir = side
                if f.cy < 0 then f.turnDir = -side
            else if dyaw >= 0
                f.turnDir = 1
            else
                f.turnDir = -1
            end if
        else if ad < 0.5
            f.turnDir = 0
        end if
    end if

    ' targets lie inside the band, so steering brings an overshooting fish
    ' back; the hard clamp is only a last resort
    b = f.b
    if f.x < b[0] - 100 * s then f.x = b[0] - 100 * s
    if f.x > b[2] + 100 * s then f.x = b[2] + 100 * s
    if f.y < b[1] - 40 * s then f.y = b[1] - 40 * s
    if f.y > b[3] + 40 * s then f.y = b[3] + 40 * s
    if f.z < f.zLo - 0.15 then f.z = f.zLo - 0.15
    if f.z > f.zHi + 0.15 then f.z = f.zHi + 0.15
    if f.z < -1 then f.z = -1
    if f.z > 1 then f.z = 1
end sub

' One frame (or, off screen, four frames' worth) of one fish (design section
' 4.4, steps 3-9). fr holds the frame's shared values: the easing factor for
' the beat rate and the bob angle. view = false skips choosing the sheet row,
' which only matters once the fish is drawn. The hot fields are worked on in
' locals and written back once.
sub aqUpdateFish(f as object, fr as object, dt as float, steer as boolean, view as boolean)
    f.modeT = f.modeT - dt
    c = f.c
    if f.dartPend
        f.dartWait = f.dartWait - dt
        if f.dartWait <= 0
            f.dartPend = false
            if f.dartT <= 0 and f.glideT <= 0 then aqDart(f, f.dartYaw)
        end if
    else if f.school = invalid
        f.dartIn = f.dartIn - dt
        if f.dartIn <= 0 then aqLoneDart(f)
    end if
    ' a dart's burst, then its glide back down to the fish's own pace
    dart = false
    if f.dartT > 0
        dart = true
        f.dartT = f.dartT - dt
        f.dartEl = f.dartEl + dt
        if f.dartT <= 0
            ' thrust stops; water drag (~v^2) slows it: fast at first, then a
            ' long coast, back to its pace in about GLIDE s. k from
            ' v(t) = v0 / (1 + k v0 t), reaching the pace at t = GLIDE.
            GLIDE = 1.1
            f.vT = f.speed
            v0 = f.v
            if v0 > f.speed * 1.05
                f.glideT = 2.5   ' a backstop; the glide ends at the pace
                f.dragK = (v0 / f.speed - 1) / (v0 * GLIDE)
            end if
            dart = false   ' this frame already glides
        end if
    else if f.glideT > 0
        f.glideT = f.glideT - dt
    end if
    if steer then aqSteer(f)

    ' Turn toward the wanted heading: the wanted angular speed is proportional
    ' to the angle left (easing out), capped at the species rate, and reached
    ' with capped angular acceleration (easing in), so neither the heading nor
    ' its rate of change ever jumps. A reversal keeps to the arc it chose.
    yaw = f.yaw
    dyaw = f.yawWant - yaw
    if dyaw > 3.1415927 then dyaw = dyaw - 6.2831853
    if dyaw < -3.1415927 then dyaw = dyaw + 6.2831853
    if f.turnDir > 0 and dyaw < 0 then dyaw = dyaw + 6.2831853
    if f.turnDir < 0 and dyaw > 0 then dyaw = dyaw - 6.2831853
    ad = Abs(dyaw)
    ww = dyaw * 2.5
    rate = c.yawRate
    if c.arcR > 0
        rate = f.v / (c.arcR * 200 * f.s)
        if rate > c.yawRate then rate = c.yawRate
        if rate < c.yawRate * c.pivot then rate = c.yawRate * c.pivot
    end if
    a = c.yawAcc * dt
    if dart and not c.mild
        ' a startled fish swerves sharply (and, gliding, steadies as quickly);
        ' half as sharply for the xfade species, whose 150 ms view fades can't
        ' keep up with a faster turn (the views between would step). A mild
        ' darter turns as it does cruising.
        rate = c.yawRate * 2.5
        if f.xfade then rate = c.yawRate * 1.25
        ww = dyaw * 6
    end if
    if (dart or f.glideT > 0) and not c.mild then a = a * 4
    if ww > rate then ww = rate
    if ww < -rate then ww = -rate
    w = f.w
    dw = ww - w
    if dw > a then dw = a
    if dw < -a then dw = -a
    w = w + dw
    yaw = yaw + w * dt
    if yaw >= 6.2831853 then yaw = yaw - 6.2831853
    if yaw < 0 then yaw = yaw + 6.2831853
    f.w = w
    f.yaw = yaw
    pitch = f.pitch
    ww = (f.pitchWant - pitch) * 2
    rate = c.pitchRate
    if ww > rate then ww = rate
    if ww < -rate then ww = -rate
    wp = f.wp
    dw = ww - wp
    a = c.pitchAcc * dt
    if dw > a then dw = a
    if dw < -a then dw = -a
    wp = wp + dw
    pitch = pitch + wp * dt
    f.wp = wp
    f.pitch = pitch

    ' speed eases toward the target (about 1 s from rest), slowing into turns
    v = f.v
    if dart
        ' burst: thrust builds over the first ~60 ms (the body bending into
        ' the stroke), and drag rising with speed makes the speed close in on
        ' the peak exponentially (time constant 0.12 s) rather than hit it
        ramp = f.dartEl / 0.06
        if ramp > 1 then ramp = 1
        v = v + (f.vT - v) * (1 - Exp(-dt * ramp / 0.12))
    else if f.glideT > 0
        ' glide: exact drag step, until it is back to its own pace
        v = v / (1 + f.dragK * v * dt)
        ' (or its rest's drift, if it stopped to rest meanwhile)
        if v <= f.vT then f.glideT = 0
    else
        want = f.vT
        if ad > 0.3 then want = want * (1 - 0.13 * ad)
        dv = 0.8 * f.speedS * dt
        if v < want - dv
            v = v + dv
        else if v > want + dv
            v = v - dv
        else
            v = want
        end if
    end if
    f.v = v

    ' integrate along the heading; a fish further back covers fewer px. The
    ' trig is kept for the draw. y is in unscaled layer px: the draw scales it
    ' about the horizon by depth (aqDrawFish), so it moves at v, not v x depth
    ' scale (scaled twice, a near fish climbed steeper than it pointed and a far
    ' one shallower); floor fish get no vertical perspective, so theirs is here.
    cy = Cos(yaw)
    sy = Sin(yaw)
    f.cy = cy
    f.sy = sy
    cp = Cos(pitch)
    z = f.z
    vk = v * (1 + 0.35 * z) * dt   ' 0.35 = aqDepthK()
    f.x = f.x + cp * cy * vk
    if c.floor
        y = f.y - Sin(pitch) * vk
    else
        y = f.y - Sin(pitch) * v * dt
    end if
    f.z = z + cp * sy * vk / 600
    ' resting fish bob gently; the bob fades in and out rather than starting dead
    idle = f.idle
    bobK = f.bobK
    if idle and f.driftS > 0
        if bobK < 1 then bobK = bobK + dt
    else if bobK > 0
        bobK = bobK - dt
    end if
    if bobK > 0 then y = y + 6 * bobK * Sin(fr.bob + f.bobPh) * dt * f.s
    f.bobK = bobK
    f.y = y

    ' tail beat follows the speed; a resting fish fans slowly
    k = dt * 2
    if idle
        beat = 0.4
    else if dart and not c.mild
        ' the tail thrashes for the burst
        beat = f.beatMax
        k = dt * 10
    else if f.glideT > 0
        ' and is held still for the glide
        beat = 0.4
        k = dt * 4
    else
        beat = v / f.speedS
        if beat < 0.4 then beat = 0.4
        if beat > 1.6 then beat = 1.6
    end if
    if k > 1 then k = 1
    f.beat = f.beat + (c.freq * beat * f.beatK - f.beat) * k
    ph = f.phase + f.beat * dt
    if ph >= 1 then ph = ph - Int(ph)
    f.phase = ph

    if f.xT > 0 then f.xT = f.xT - dt / 0.15   ' a view switch fades over 150 ms
    if view then aqView(f)
end sub

' ---------------------------------------------------------------- draw

' The mirror image of sheet cell idx (of row `row`), for a fish facing the
' other half of the circle. Never drawn with a negative scale at an angle: on
' the Roku 4660X a DrawTransformedObject with negative scaleX and theta <> 0
' turns the sprite 180 degrees (an upside-down fish) instead of mirroring it,
' while brs-engine mirrors it; at theta = 0 both mirror correctly. So a fish
' keeps a small bitmap (allocated in aqAddFish) holding the mirror image of its
' current cell, made at theta 0 whenever the cell changes, and is drawn from it
' with positive scales like any other fish. Species with many fast-beating fish
' (aqPreMirrored) have a whole mirrored sheet instead.
' The bitmap is cleared and the cell copied with alpha off into its place in
' the row's box (each cell is cropped on its own, so it covers only part of
' that box). A blending fish
' has two slots, two bitmaps (this swim frame and the next); keep is the slot
' that must not be replaced (-1: any). Swim-frame changes are capped at aq.mirLeft copies per
' frame; a change of row always copies, so the cell shown always matches the
' row's stretch. Returns the slot holding cell idx; -2 - slot when capped and
' that slot holds an older frame of the same row (shown for a frame more); or
' -1 when the fish has no mirror bitmap (out of texture memory) and must be
' drawn unmirrored.
function aqMirrored(aq as object, f as object, sh as object, row as integer, idx as integer, keep as integer) as integer
    if f.mirBmps = invalid then return -1
    mi = f.mirIdx
    if mi[0] = idx then return 0
    if f.mirRegs.Count() > 1 and mi[1] = idx then return 1
    k = 0
    if keep = 0 then k = 1
    mr = f.mirRow
    if aq.mirLeft <= 0 and mr[k] = row
        aq.mirSkip = aq.mirSkip + 1
        return -2 - k
    end if
    aq.mirLeft = aq.mirLeft - 1
    aq.mirCopy = aq.mirCopy + 1
    b = f.mirBmps[k]
    ' the slot holds the row's whole box mirrored; each cell covers only its
    ' own crop of it, so clear what the last one left
    b.Clear(0)
    q = sh.rows[row]
    o = sh.off[idx]
    b.DrawScaledObject(q[0] - o[0], o[1], -1, 1, sh.cells[idx])
    mi[k] = idx
    mr[k] = row
    return k
end function

' One group's fish, back to front, ox = the layer's offset. Pitch shows as a
' screen rotation of profile views, bank (leaning into the turn) as a rotation
' of head-on and tail-on views; g blends the two by how side-on the fish is.
sub aqDrawFish(aq as object, screen as object, g as object, ox as float)
    list = g.fish
    list.SortBy("z")
    shadowY = g.shadowY
    if shadowY <> invalid
        shadowBm = aq.bm["shadow.png"]
        if shadowBm = invalid then shadowY = invalid   ' texture failed to load: no shadows
    end if
    dk = aqDepthK()
    ak = g.alphaK
    for each f in list
        fx = f.x + ox
        if fx > -300 and fx < 2220
            aq.drawn = aq.drawn + 1
            sh = f.sh
            k = 1 + dk * f.z
            s = f.s * k / sh.scale
            sy = f.y
            if not f.c.floor then sy = 480 + (sy - 480) * k

            if shadowY <> invalid
                ' a soft blob on the gravel, darker the closer the fish swims to it
                w = 0.8 * sh.cw * s
                h = 0.18 * sh.cw * s
                a = 1 - (shadowY - sy) / 650
                if a < 0.08 then a = 0.08
                if a > 1 then a = 1
                screen.DrawScaledObject(Int(fx - w / 2 + 8 * f.s), Int(shadowY - h / 2), w / 256, h / 64, shadowBm, &hFFFFFF00 + Int(Int(0.45 * a * 20 + 0.5) * 12.75))
            end if

            gp = 1.5 * f.cy
            if gp > 1 then gp = 1
            if gp < -1 then gp = -1
            bank = 12 * f.w / f.c.yawRate
            theta = f.pitch * 57.29578 * gp + bank * f.sy * (1 - Abs(gp))

            ' one opaque fish: the row's view, stretched along its length to the
            ' true angle; for the mirrored half, the mirror image of the cell
            ' half a beat on (so the mirror of the cycle matches at the switch)
            row = f.row
            p = f.phase * sh.frames
            fr = Int(p)
            ' small, distant fish (g.coarse) step through every other frame of a
            ' 16-frame cycle: invisible at their size, and it halves the mirror
            ' copies they ask for, which otherwise starve the near fish drawn
            ' after them (measured on the device: up to 85 copies/s skipped, a
            ' stutter). Not shorter cycles: 6 of a betta's 12 stepped visibly
            ' Only while the live frame rate is fast, though: a slow (resting)
            ' far angelfish or discus at every other frame showed 4-6 pictures a
            ' second. Slow, it asks for fewer mirror copies anyway. Hysteresis
            ' so a beat easing past the line doesn't flip it every frame.
            coarse = false
            if g.coarse and sh.frames >= 16
                lr = sh.frames * f.beat
                if f.coarse
                    f.coarse = lr >= 14
                else
                    f.coarse = lr >= 18
                end if
                coarse = f.coarse
            end if
            if coarse then fr = fr - (fr mod 2)
            ' the next swim frame, blended in on top (slow beaters only), at the
            ' fraction of the way to it in quarters; -1 = none
            idxB = -1
            u = 0
            xr = -1
            if f.xT > 0 and f.xRow >= 0
                ' a view switch fading out: the old view over the new, in eighths
                xr = f.xRow
                u = Int(f.xT * 8 + 0.999) / 8
                if u > 0.875 then u = 0.875   ' under 1: the pair's cover formula divides by 1 - au
            else if f.blend and not coarse and sh.frames * f.beat < 24
                u = Int((p - fr) * 4) / 4
                if u > 0 then idxB = row * sh.frames + (fr + 1) mod sh.frames
            end if
            cellB = invalid
            ' fading out a mirrored view: the slot still holding it is kept (the
            ' new view goes to the other one) and shown as it is, a frame or two
            ' stale for 150 ms, rather than re-copied every swim frame
            oldK = -1
            if xr >= 0 and f.xFlip and f.mirBmps <> invalid and sh.mcells = invalid
                if f.mirRow[0] = xr then oldK = 0
                if oldK < 0 and f.mirRow.Count() > 1 and f.mirRow[1] = xr then oldK = 1
            end if
            ' kind of each cell drawn, for where its pivot is (aqPivot): 0 a sheet
            ' cell, 1 a whole-mirrored-sheet cell, 2 a per-fish mirror slot
            kA = 0
            iA = row * sh.frames + fr
            if f.flip
                idx = row * sh.frames + (fr + sh.half) mod sh.frames
                if idxB >= 0 then idxB = row * sh.frames + (fr + 1 + sh.half) mod sh.frames
                iA = idx
                if sh.mcells <> invalid
                    cell = sh.mcells[idx]
                    if idxB >= 0 then cellB = sh.mcells[idxB]
                    kA = 1
                else
                    k = aqMirrored(aq, f, sh, row, idx, oldK)
                    kA = 2
                    if k >= 0
                        cell = f.mirRegs[k][row]
                        if idxB >= 0
                            kb = aqMirrored(aq, f, sh, row, idxB, k)
                            if kb >= 0 then cellB = f.mirRegs[kb][row]
                        end if
                    else if k <= -2
                        cell = f.mirRegs[-2 - k][row]   ' last frame's, for a frame more
                    else
                        cell = sh.cells[idx]           ' no mirror bitmap: unmirrored
                        kA = 0
                    end if
                end if
            else
                cell = sh.cells[iA]
                if idxB >= 0 then cellB = sh.cells[idxB]
            end if
            ' the next frame (same row, same kind of cell) or the old view's cell
            ' (same swim frame, or for a mirrored one the slot that still holds it)
            rB = row
            iB = idxB
            kB = kA
            if xr >= 0
                rB = xr
                iB = xr * sh.frames + fr
                kB = 0
                if f.xFlip
                    iB = xr * sh.frames + (fr + sh.half) mod sh.frames
                    if sh.mcells <> invalid
                        cellB = sh.mcells[iB]
                        kB = 1
                    else if oldK >= 0
                        cellB = f.mirRegs[oldK][xr]
                        kB = 2
                    end if
                else
                    cellB = sh.cells[iB]
                end if
            end if
            ' placed so the fish's origin (the pivot) lands on the fish
            pv = aqPivot(sh, row, iA, kA)
            sx = s * f.stretch
            hw = pv[0] * sx
            hh = pv[1] * s
            c = Cos(theta * 0.017453293)
            sn = Sin(theta * 0.017453293)
            x = Int(fx - (hw * c + hh * sn))
            y = Int(sy - (hh * c - hw * sn))
            ' fades a little into the water toward the back of its layer, in
            ' steps of 1/40 (too fine to see; they bound the emulator's copies)
            ' (and the far layer by the haze in front of it)
            a = ak
            if f.z < 0 then a = a * (1 + 0.3 * f.z)
            ' a faded fish blending in its next frame: the frame under it is
            ' faded to a(1-u)/(1-au), so the two together cover exactly a (at
            ' a = 1 that stays opaque); drawn at a, the pair covered more than a
            ' until the next frame took over, a flicker at the swim-frame rate
            ab = a
            if cellB <> invalid then ab = a * (1 - u) / (1 - a * u)
            if ab < 0.988
                screen.DrawTransformedObject(x, y, theta, sx, s, cell, &hFFFFFF00 + Int(Int(ab * 40 + 0.5) * 6.375))
            else
                screen.DrawTransformedObject(x, y, theta, sx, s, cell)
            end if
            ' the next swim frame fading in over this one (for an opaque fish the
            ' one under it stays opaque, so the fish never turns see-through)
            if cellB <> invalid
                ' placed by its own pivot (each cell is cropped on its own); the
                ' old view stretched to the same width
                if xr >= 0 then sx = s * f.vw / sh.widths[xr]
                pv = aqPivot(sh, rB, iB, kB)
                hw = pv[0] * sx
                hh = pv[1] * s
                x = Int(fx - (hw * c + hh * sn))
                y = Int(sy - (hh * c - hw * sn))
                screen.DrawTransformedObject(x, y, theta, sx, s, cellB, &hFFFFFF00 + Int(Int(a * u * 40 + 0.5) * 6.375))
            end if
        end if
    end for
end sub
