' Small maths helpers for the Aquarium screensaver (aq_*.brs). Every source/
' file compiles into the NVR app's scope too, so everything here is prefixed
' "aq" to stay clear of main.brs.

' Angle of (x, y) in radians, -pi..pi (BrightScript has only Atn).
function aqAtan2(y as float, x as float) as float
    if x > 0 then return Atn(y / x)
    if x < 0
        if y >= 0 then return Atn(y / x) + 3.1415927
        return Atn(y / x) - 3.1415927
    end if
    if y > 0 then return 1.5707963
    if y < 0 then return -1.5707963
    return 0
end function

function aqClamp(v as float, lo as float, hi as float) as float
    if v < lo then return lo
    if v > hi then return hi
    return v
end function

function aqRand(lo as float, hi as float) as float
    return lo + Rnd(0) * (hi - lo)
end function

' An rgba that leaves the colour alone and only scales alpha (0..1). Never
' pass a tint with RGB <> FFFFFF: the emulator re-tints the whole bitmap on
' the CPU for it. Alpha is quantised to steps of 0.05, so the emulator's
' per-bitmap copy (one per distinct rgba value) is made rarely.
function aqRgbaAlpha(a as float) as integer
    q = Int(a * 20 + 0.5)
    if q < 0 then q = 0
    if q > 20 then q = 20
    return &hFFFFFF00 + Int(q * 255 / 20)
end function

' An angle in radians brought into -pi..pi.
function aqWrapPi(a as float) as float
    while a > 3.1415927
        a = a - 6.2831853
    end while
    while a < -3.1415927
        a = a + 6.2831853
    end while
    return a
end function

' Draw region `src` scaled by (sx, sy) and rotated theta degrees (CCW positive)
' about the point (pu, pv) of the unscaled source, with that point landing at
' screen (px, py). DrawTransformedObject rotates about the top-left corner, so
' the corner is placed to put the pivot where it belongs. rgba = 0 means none.
sub aqDrawPivot(screen as object, src as object, px as float, py as float, pu as float, pv as float, theta as float, sx as float, sy as float, rgba as integer)
    c = Cos(theta * 0.017453293)
    sn = Sin(theta * 0.017453293)
    u = pu * sx
    v = pv * sy
    x = px - (u * c + v * sn)
    y = py - (v * c - u * sn)
    if rgba = 0
        screen.DrawTransformedObject(x, y, theta, sx, sy, src)
    else
        screen.DrawTransformedObject(x, y, theta, sx, sy, src, rgba)
    end if
end sub

' How this platform places a DrawTransformedObject with a negative x-scale (a
' mirrored fish) and a non-zero angle. The Roku 4660X puts the mirrored box
' above its rotation corner, (-w, -h) in the rotated frame (measured on the
' device: a fish mirrored at 30 or 90 degrees lands a body height off), while
' brs-engine puts it below, (-w, +h), as both do at exactly 0 degrees. The
' device reads back zeros from GetByteArray on drawn bitmaps, so this can only
' prove the brs-engine placement: it draws a 16x8 block mirrored at 1 degree
' into a scratch bitmap and looks below the corner. True = the device's way
' (anything but a readable brs-engine result).
function aqFlipProbe() as boolean
    src = CreateObject("roBitmap", { width: 16, height: 8, AlphaEnable: false })
    src.Clear(&hFFFFFFFF)
    dst = CreateObject("roBitmap", { width: 64, height: 64, AlphaEnable: true })
    dst.Clear(&h00000000)
    dst.DrawTransformedObject(32, 32, 1, -1, 1, src)
    dst.Finish()
    below = dst.GetByteArray(24, 36, 1, 1)
    down = below <> invalid and below.Count() >= 4 and below[3] > 128
    return not down
end function
