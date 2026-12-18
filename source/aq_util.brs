' Small maths helpers for the Aquarium screensaver (aq_*.brs). Everything is
' prefixed "aq" (a habit from when this shared one scope with the host app's
' main.brs; kept so the code can be dropped into another channel safely).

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

' A region of bmp with bilinear scaling, or invalid if bmp is invalid or the
' region can't be made (both mean texture memory ran short).
function aqSubRegion(bmp as dynamic, x as integer, y as integer, w as integer, h as integer) as dynamic
    if bmp = invalid then return invalid
    r = CreateObject("roRegion", bmp, x, y, w, h)
    if r <> invalid then r.SetScaleMode(1)
    return r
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

