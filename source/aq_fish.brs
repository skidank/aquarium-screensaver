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
' the other half of the circle is the same views mirrored. Between two views the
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
' Speed eases toward a target speed set by the fish's temperament and mood (lone
' fish) or by keeping up with its school, and the tail beat follows the speed.
' Nothing is segmented, and every visible quantity is continuous: heading and
' pitch turn with eased angular velocity (accelerations are capped), speed and
' tail-beat rate ease, and target or school changes only move what the fish
' steers toward.

' Per-species swim behaviour. speed is px/s at fish scale 1; stopChance is the
' chance per target that a lone fish pauses for a rest; turnT sets the top turn
' rate (pi / (2 turnT); with the easing in and out a reversal takes about
' 2 turnT + 0.6 s: about 1.2 s for a neon, 2.3 s for an angelfish); drift is how fast a resting fish creeps forward (bottom dwellers sit
' still). maxPitch in degrees; zBand is the depth range; floor fish keep to the
' gravel, so they get no vertical perspective.
function aqSpecies() as object
    sp = {
        neon_tetra:  { speed: 110, freq: 4.0, pauseMin: 0, pauseMax: 1, stopChance: 0.05, turnT: 0.3, drift: 7 }
        guppy:       { speed: 80,  freq: 3.0, pauseMin: 0, pauseMax: 3, stopChance: 0.15, turnT: 0.38, drift: 6 }
        betta:       { speed: 35,  freq: 1.2, pauseMin: 2, pauseMax: 8, stopChance: 0.4, turnT: 0.75, drift: 4 }
        angelfish:   { speed: 45,  freq: 1.4, pauseMin: 1, pauseMax: 6, stopChance: 0.3, turnT: 0.85, drift: 5 }
        discus:      { speed: 40,  freq: 1.8, pauseMin: 1, pauseMax: 6, stopChance: 0.3, turnT: 0.8, drift: 4 }
        clown_loach: { speed: 70,  freq: 2.6, pauseMin: 0, pauseMax: 2, stopChance: 0.1, turnT: 0.5, drift: 6 }
        corydoras:   { speed: 30,  freq: 3.2, pauseMin: 1, pauseMax: 4, stopChance: 0.3, turnT: 0.45, drift: 1.5, maxPitch: 12, zBand: [-0.3, 0.3], floor: true }
        pleco:       { speed: 18,  freq: 1.0, pauseMin: 15, pauseMax: 45, stopChance: 0.6, turnT: 0.9, drift: 0, maxPitch: 12, zBand: [-0.3, 0.3], floor: true }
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
    end for
    return sp
end function

function aqDepthK() as float
    return 0.35
end function

' ---------------------------------------------------------------- sheets

' One species' sheet as regions, laid out as rows of yaw views by swim frames:
' cells[row * frames + f], row r showing yaw yaw0 + r * yawStep. A mirror sheet
' covers -90..90 and the engine flips it for the rest; a sheet too big for one
' texture comes as pages of whole rows (sheet_<name>.png, sheet_<name>_1.png,
' ...). Each region scales bilinearly; the fish's pivot is the cell centre.
function aqSheet(sh as object, uri as string, preMirror as boolean) as object
    if sh.yaws = invalid then return aqLegacySheet(sh, uri)
    r = { cw: sh.cw, ch: sh.ch, frames: sh.frames, yaws: sh.yaws, yawStep: sh.yawStep, yaw0: 0, mirror: sh.mirror = true, widths: sh.widths, scale: 1 }
    if sh.yaw0 <> invalid then r.yaw0 = sh.yaw0
    if sh.scale <> invalid then r.scale = sh.scale
    if r.yawStep = invalid then r.yawStep = 360 / r.yaws
    per = sh.yaws
    if sh.rowsPerPage <> invalid then per = sh.rowsPerPage
    base = Left(uri, Len(uri) - 4)
    bmps = []
    regions = {}
    r.cells = []
    for row = 0 to sh.yaws - 1
        k = Int(row / per)
        if bmps.Count() <= k
            u = uri
            if k > 0 then u = base + "_" + k.ToStr() + ".png"
            bmps.Push(CreateObject("roBitmap", u))
            regions = {}
        end if
        for f = 0 to sh.frames - 1
            r.cells.Push(aqCell(bmps[k], regions, sh, (row mod per) * sh.frames + f))
        end for
    end for
    ' A whole mirrored copy of the sheet (see aqMirrored for why mirroring is
    ' never done at draw time): cell (row, f) lands at column cols - 1 - f.
    r.mcells = invalid
    if preMirror and r.mirror
        r.mcells = []
        mbmps = []
        for each b in bmps
            m = CreateObject("roBitmap", { width: b.GetWidth(), height: b.GetHeight(), AlphaEnable: false })
            m.Clear(0)
            m.DrawScaledObject(b.GetWidth(), 0, -1, 1, b)
            m.Finish()
            mbmps.Push(m)
        end for
        for row = 0 to sh.yaws - 1
            k = Int(row / per)
            for f = 0 to sh.frames - 1
                i = (row mod per) * sh.frames + f
                reg = CreateObject("roRegion", mbmps[k], (sh.cols - 1 - (i mod sh.cols)) * sh.cw, Int(i / sh.cols) * sh.ch, sh.cw, sh.ch)
                reg.SetScaleMode(1)
                r.mcells.Push(reg)
            end for
        end for
    end if
    aqSheetDone(r)
    return r
end function

' Legacy sheet (swim right, swim left, turn right->head-on->left, turn back):
' rows 0 and 6 are the swim cycles, rows 1-5 still frames of the first turn at
' the matching angle, rows 7-11 repeat rows 5-1 (a fish heading away is shown
' heading toward us). TODO: delete with the SceneGraph fallback.
function aqLegacySheet(sh as object, uri as string) as object
    bmp = CreateObject("roBitmap", uri)
    regions = {}
    r = { cw: sh.cw, ch: sh.ch, frames: sh.swim, yaws: 12, yawStep: 30, yaw0: 0, mirror: false, widths: invalid, scale: 1, cells: [], mcells: invalid }
    for row = 0 to 11
        q = row
        if q > 6 then q = 12 - q
        for f = 0 to sh.swim - 1
            if q = 0
                i = f
            else if q = 6
                i = sh.swim + f
            else
                c = 1 - q * 30 / 90
                i = 2 * sh.swim + Int((sh.turn - 1) * aqAtan2(Sqr(1 - c * c), c) / 3.1415927 + 0.5)
            end if
            r.cells.Push(aqCell(bmp, regions, sh, i))
        end for
    end for
    aqSheetDone(r)
    return r
end function
' Derived fields: the half-cycle frame offset that makes a mirrored view match
' the unmirrored one at head-on and tail-on (the body wave and head sway both
' reverse half a beat on), and whether rows wrap round a full circle.
sub aqSheetDone(r as object)
    r.half = Int(r.frames / 2)
    r.full = not r.mirror
    r.last = r.yaws - 1
    if not r.mirror then r.widths = invalid   ' stretching is only for the 15 degree views
end sub

function aqCell(bmp as object, regions as object, sh as object, i as integer) as object
    key = i.ToStr()
    if regions[key] = invalid
        reg = CreateObject("roRegion", bmp, (i mod sh.cols) * sh.cw, Int(i / sh.cols) * sh.ch, sh.cw, sh.ch)
        reg.SetScaleMode(1)
        regions[key] = reg
    end if
    return regions[key]
end function

' ---------------------------------------------------------------- population

' yTop/yBot bound the fish's centre (at depth scale 1); speeds are per unit of
' fish scale.
function aqAddFish(aq as object, g as object, name as string, yTop as float, yBot as float) as object
    s = g.fishS
    sp = aq.spec[name]
    f = {
        sh: aq.sheets[name], c: sp, s: s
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
        row: 0, flip: false, stretch: 1, mirIdx: -1
    }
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
    g.fish.Push(f)
    return f
end function

' A school shares a goal that hops every few seconds; each member swims to the
' goal plus its own jitter, so the group stretches and regroups naturally.
sub aqAddSchool(aq as object, g as object, name as string, count as integer, yTop as float, yBot as float, hop as object, pauseRange as object)
    s = g.fishS
    sp = aq.spec[name]
    sc = {
        b: [300, yTop, g.w - 300, yBot]
        zLo: sp.zBand[0], zHi: sp.zBand[1]
        hop: [hop[0] * s, hop[1] * s], pauseRange: pauseRange, nextAt: aqRand(pauseRange[0], pauseRange[1])
        members: []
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

' Hop each school's goal when its pause is up. Members re-read the goal when
' they next pick a target, so a hop never interrupts anyone.
sub aqUpdateSchools(aq as object, t as float)
    for each sc in aq.schools
        if t >= sc.nextAt
            b = sc.b
            dir = 1
            if Rnd(0) < 0.5 then dir = -1
            x = sc.goal[0] + dir * aqRand(sc.hop[0], sc.hop[1])
            if x < b[0] or x > b[2] then x = sc.goal[0] - dir * aqRand(sc.hop[0], sc.hop[1])
            sc.goal = [aqClamp(x, b[0], b[2]), aqRand(b[1], b[3]), aqRand(sc.zLo, sc.zHi)]
            sc.nextAt = t + aqRand(sc.pauseRange[0], sc.pauseRange[1])
        end if
    end for
end sub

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
    f.tx = aqClamp(f.x + dx, b[0], b[2])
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
' it horizontally. On a mirror sheet a yaw past head-on or tail-on is the view
' reflected about 90 degrees, drawn flipped; the row coordinate is continuous
' through that reflection, so the flip lands between two identical views. The
' row changes where the two candidate rows need equally large stretches (with
' 4 % hysteresis), so the switch shows no jump in width.
sub aqView(f as object)
    sh = f.sh
    deg = f.yaw * 57.29578
    flip = false
    if sh.mirror
        if deg > 180 then deg = deg - 360
        if deg > 90
            deg = 180 - deg
            flip = true
        else if deg < -90
            deg = -180 - deg
            flip = true
        end if
    end if
    rp = (deg - sh.yaw0) / sh.yawStep
    row = f.row
    if sh.widths = invalid
        ' full circle of views, no stretch: nearest row, 5 degrees of hysteresis
        d = rp - row
        if d > sh.yaws / 2 then d = d - sh.yaws
        if d < -sh.yaws / 2 then d = d + sh.yaws
        if row < 0 or Abs(d) > 0.5 + 5 / sh.yawStep then row = Int(rp + 0.5) mod sh.yaws
        f.stretch = 1
    else
        if rp < 0 then rp = 0
        if rp > sh.last then rp = sh.last
        lo = Int(rp)
        if lo >= sh.last then lo = sh.last - 1
        ws = sh.widths
        wl = ws[lo]
        w = wl + (ws[lo + 1] - wl) * (rp - lo)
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
        f.stretch = w / ws[row]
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
    if f.idle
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
        ' level out and keep the heading
        f.yawWant = f.yaw
        f.pitchWant = 0
        f.turnDir = 0
    else
        dx = f.tx - f.x
        dz = (f.tz - f.z) * ZPX
        yw = aqAtan2(dz, dx)
        if yw < 0 then yw = yw + 6.2831853
        f.yawWant = yw
        p = aqAtan2(f.y - f.ty, Sqr(dx * dx + dz * dz))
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
                f.turnDir = 1
                if f.cy < 0 then f.turnDir = -1
                if Rnd(0) >= 0.6 then f.turnDir = -f.turnDir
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

' One frame of one fish (design section 4.4, steps 3-9). fr holds the frame's
' shared values: t, dt, the easing factor for the beat rate and the bob angle.
sub aqUpdateFish(f as object, fr as object, steer as boolean)
    dt = fr.dt
    f.modeT = f.modeT - dt
    if steer then aqSteer(f)
    c = f.c

    ' Turn toward the wanted heading: the wanted angular speed is proportional
    ' to the angle left (easing out), capped at the species rate, and reached
    ' with capped angular acceleration (easing in), so neither the heading nor
    ' its rate of change ever jumps. A reversal keeps to the arc it chose.
    dyaw = f.yawWant - f.yaw
    if dyaw > 3.1415927 then dyaw = dyaw - 6.2831853
    if dyaw < -3.1415927 then dyaw = dyaw + 6.2831853
    if f.turnDir > 0 and dyaw < 0 then dyaw = dyaw + 6.2831853
    if f.turnDir < 0 and dyaw > 0 then dyaw = dyaw - 6.2831853
    ad = Abs(dyaw)
    ww = dyaw * 2.5
    if ww > c.yawRate then ww = c.yawRate
    if ww < -c.yawRate then ww = -c.yawRate
    dw = ww - f.w
    a = c.yawAcc * dt
    if dw > a then dw = a
    if dw < -a then dw = -a
    f.w = f.w + dw
    f.yaw = f.yaw + f.w * dt
    if f.yaw >= 6.2831853 then f.yaw = f.yaw - 6.2831853
    if f.yaw < 0 then f.yaw = f.yaw + 6.2831853
    ww = (f.pitchWant - f.pitch) * 2
    if ww > c.pitchRate then ww = c.pitchRate
    if ww < -c.pitchRate then ww = -c.pitchRate
    dw = ww - f.wp
    a = c.pitchAcc * dt
    if dw > a then dw = a
    if dw < -a then dw = -a
    f.wp = f.wp + dw
    f.pitch = f.pitch + f.wp * dt

    ' speed eases toward the target (about 1 s from rest), slowing into turns
    want = f.vT
    if ad > 0.3 then want = want * (1 - 0.13 * ad)
    dv = 0.8 * f.speedS * dt
    if f.v < want - dv
        f.v = f.v + dv
    else if f.v > want + dv
        f.v = f.v - dv
    else
        f.v = want
    end if

    ' integrate along the heading; a fish further back covers fewer px. The
    ' trig is kept for the draw.
    f.cy = Cos(f.yaw)
    f.sy = Sin(f.yaw)
    cp = Cos(f.pitch)
    vk = f.v * (1 + 0.35 * f.z) * dt   ' 0.35 = aqDepthK()
    f.x = f.x + cp * f.cy * vk
    f.y = f.y - Sin(f.pitch) * vk
    f.z = f.z + cp * f.sy * vk / 600
    ' resting fish bob gently; the bob fades in and out rather than starting dead
    if f.idle and f.driftS > 0
        if f.bobK < 1 then f.bobK = f.bobK + dt
    else if f.bobK > 0
        f.bobK = f.bobK - dt
    end if
    if f.bobK > 0 then f.y = f.y + 6 * f.bobK * Sin(fr.bob + f.bobPh) * dt * f.s

    ' tail beat follows the speed; a resting fish fans slowly
    if f.idle
        beat = 0.4
    else
        beat = f.v / f.speedS
        if beat < 0.4 then beat = 0.4
        if beat > 1.6 then beat = 1.6
    end if
    f.beat = f.beat + (c.freq * beat * f.beatK - f.beat) * fr.ease
    f.phase = f.phase + f.beat * dt
    if f.phase >= 1 then f.phase = f.phase - Int(f.phase)

    aqView(f)
end sub

' ---------------------------------------------------------------- draw

' The mirror image of sheet cell idx, for a fish facing the other half of the
' circle. Never drawn with a negative scale at an angle: on the Roku 4660X a
' DrawTransformedObject with negative scaleX and theta <> 0 turns the sprite
' 180 degrees (an upside-down fish) instead of mirroring it, while brs-engine
' mirrors it; at theta = 0 both mirror correctly. So each mirrored fish keeps a
' small bitmap holding the mirror image of its current cell, made at theta 0
' (with alpha off, a straight copy) whenever the cell changes, and is drawn
' from it with positive scales like any other fish. Species with many fast-
' beating fish (aqPreMirrored) have a whole mirrored sheet instead: re-making
' cells for a school of neons cost the device about 3 ms a frame.
function aqMirrored(f as object, sh as object, idx as integer) as object
    if f.mirIdx = idx then return f.mir
    if f.mirBmp = invalid
        f.mirBmp = CreateObject("roBitmap", { width: sh.cw, height: sh.ch, AlphaEnable: false })
        f.mir = CreateObject("roRegion", f.mirBmp, 0, 0, sh.cw, sh.ch)
        f.mir.SetScaleMode(1)
    end if
    f.mirBmp.Clear(0)
    f.mirBmp.DrawScaledObject(sh.cw, 0, -1, 1, sh.cells[idx])
    f.mirIdx = idx
    return f.mir
end function

' One group's fish, back to front, ox = the layer's offset. Pitch shows as a
' screen rotation of profile views, bank (leaning into the turn) as a rotation
' of head-on and tail-on views; g blends the two by how side-on the fish is.
sub aqDrawFish(aq as object, screen as object, g as object, ox as float, t as float)
    list = g.fish
    list.SortBy("z")
    shadowY = g.shadowY
    if shadowY <> invalid then shadowBm = aq.bm["shadow.png"]
    dk = aqDepthK()
    ak = g.alphaK
    for each f in list
        fx = f.x + ox
        if fx > -300 and fx < 2220
            sh = f.sh
            k = 1 + dk * f.z
            s = f.s * k / sh.scale
            sy = f.y
            if not f.c.floor then sy = 480 + (sy - 480) * k

            if shadowY <> invalid
                ' a soft blob on the gravel, darker the closer the fish swims to it
                w = 0.8 * sh.cw * s
                h = 0.18 * sh.cw * s
                a = 0.45 * aqClamp(1 - (shadowY - sy) / 650, 0.08, 1)
                screen.DrawScaledObject(Int(fx - w / 2 + 8 * f.s), Int(shadowY - h / 2), w / 256, h / 64, shadowBm, aqRgbaAlpha(a))
            end if

            gp = 1.5 * f.cy
            if gp > 1 then gp = 1
            if gp < -1 then gp = -1
            bank = 12 * f.w / f.c.yawRate
            theta = f.pitch * 57.29578 * gp + bank * f.sy * (1 - Abs(gp))

            ' one opaque fish: the row's view, stretched along its length to the
            ' true angle; for the mirrored half, the mirror image of the cell
            ' half a beat on (so the mirror of the cycle matches at the switch)
            fr = Int(f.phase * sh.frames)
            if f.flip
                if sh.mcells <> invalid
                    cell = sh.mcells[f.row * sh.frames + (fr + sh.half) mod sh.frames]
                else
                    cell = aqMirrored(f, sh, f.row * sh.frames + (fr + sh.half) mod sh.frames)
                end if
            else
                cell = sh.cells[f.row * sh.frames + fr]
            end if
            sx = s * f.stretch
            hw = sh.cw * sx / 2
            hh = sh.ch * s / 2
            c = Cos(theta * 0.017453293)
            sn = Sin(theta * 0.017453293)
            x = Int(fx - (hw * c + hh * sn))
            y = Int(sy - (hh * c - hw * sn))
            ' fades a little into the water toward the back of its layer, in
            ' steps of 1/40 (too fine to see; they bound the emulator's copies)
            ' (and the far layer by the haze in front of it)
            if f.z < -0.04 or ak < 1
                a = ak
                if f.z < 0 then a = a * (1 + 0.3 * f.z)
                screen.DrawTransformedObject(x, y, theta, sx, s, cell, &hFFFFFF00 + Int(Int(a * 40 + 0.5) * 6.375))
            else
                screen.DrawTransformedObject(x, y, theta, sx, s, cell)
            end if
        end if
    end for
end sub
