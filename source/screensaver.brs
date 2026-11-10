' Screensaver entry point: the Roku calls this (not Main) when Aquarium is the
' chosen screensaver and the device has been idle.
'
' Two engines, picked by aqUseDraw2D():
'   true   the 2D-API engine (source/aq_*.brs): one roScreen, every frame drawn
'          by this loop, fish moving in 3D (aquarium/DESIGN-3D.md)
'   false  the SceneGraph Aquarium scene (components/aquarium/), the fallback if
'          roScreen turns out not to work inside a screensaver on the device
function aqUseDraw2D() as boolean
    return true
end function

sub RunScreenSaver()
    if aqUseDraw2D() then aqRun() else aqRunSceneGraph()
end sub

' Each frame: advance the fish by the real time elapsed, redraw, and let
' SwapBuffers pace the loop to the display. Any remote key exits.
sub aqRun()
    screen = CreateObject("roScreen", true, 1920, 1080)   ' double-buffered
    screen.SetAlphaEnable(true)
    port = CreateObject("roMessagePort")
    screen.SetMessagePort(port)
    aq = aqCreate()
    clock = CreateObject("roTimespan")
    last = 0
    frames = 0
    nextReport = 5
    ' Pacing: 60 fps while the frames keep up. If more than 5 % of frames miss
    ' a vsync in three 2 s windows running, an uneven ~45-58 fps judders worse
    ' than a steady rate, so the loop drops to 30 fps for good: each frame is
    ' held for two vsyncs (a fixed 33.3 ms schedule, sleeping to just before
    ' each slot; the swap then lands on the next vsync). One stall (a screenshot,
    ' a GC) never trips it. Motion is dt-based: speeds are the same at either rate.
    half = false
    slow = 0
    badWindows = 0
    windowEnd = 2
    lastSwap = 0
    nextAt = 0
    while true
        msg = port.GetMessage()   ' non-blocking; never Wait(0) here
        if type(msg) = "roUniversalControlEvent" then return
        t = clock.TotalMilliseconds() / 1000
        dt = t - last
        last = t
        if dt > 0.1 then dt = 0.1   ' after a stall, no teleporting
        if dt <= 0 then dt = 0.001
        ' Draw this frame first, then advance the fish for the next one while
        ' the GPU works through the queued draws, then swap: the simulation
        ' overlaps the GPU's fill time instead of adding to it.
        aqLap(aq, "idle")
        aqDraw(aq, screen, t)
        aqUpdate(aq, t, dt)
        aqLap(aq, "sim")
        if half
            ' a fixed 33.3 ms schedule (the swap doesn't reliably block on
            ' vsync, so holding relative to the last swap drifted to ~32 fps)
            nextAt = nextAt + 33.333
            now = clock.TotalMilliseconds()
            if nextAt < now then nextAt = now
            holdMs = Int(nextAt - now - 2)
            if holdMs > 0 then Sleep(holdMs)
        end if
        screen.SwapBuffers()
        aqLap(aq, "swap")
        now = clock.TotalMilliseconds()
        if not half
            if now - lastSwap > 20 then slow = slow + 1
            if now / 1000 >= windowEnd
                if slow > 6 and t > 4 then badWindows = badWindows + 1 else badWindows = 0
                if badWindows >= 3
                    half = true
                    print "aquarium: frames not keeping up (" + slow.ToStr() + " slow in 2 s, 3 windows running), pacing to 30 fps"
                end if
                slow = 0
                windowEnd = now / 1000 + 2
            end if
        end if
        lastSwap = now
        ' dev aid: frame rate (and with aqProfile() section times) on the debug
        ' console: port 8087 as a screensaver, 8085 when started through Main
        frames = frames + 1
        if t >= nextReport
            print "aquarium fps " + Str(frames / 5)
            aqProfileReport(aq, frames)
            frames = 0
            nextReport = t + 5
        end if
    end while
end sub

sub aqRunSceneGraph()
    screen = CreateObject("roSGScreen")
    port = CreateObject("roMessagePort")
    screen.SetMessagePort(port)
    screen.CreateScene("Aquarium")
    screen.Show()
    while true
        msg = Wait(0, port)
        if type(msg) = "roSGScreenEvent" and msg.IsScreenClosed() then return
    end while
end sub
