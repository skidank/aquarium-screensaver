' Screensaver entry point: the Roku calls this (not Main) when Aquarium is the
' chosen screensaver and the device has been idle (or on Settings → Theme →
' Screensavers → Preview). The package has no Main (Roku OS 16 requires that).
'
' The engine is the 2D API (source/aq_*.brs): one double-buffered roScreen,
' every frame drawn by this loop, fish moving in 3D (DESIGN-3D.md).
'
' Each frame: draw, advance the fish for the next frame while the GPU works
' through the queued draws (the simulation overlaps the GPU's fill time
' instead of adding to it), then swap. Any remote key exits.
'
' Time is whole milliseconds: each frame's step (stepMs) comes from the difference of
' two roTimespan readings (an Integer that wraps after ~24 days; the
' difference of two wrapped readings is still right) and is added to a
' LongInteger count, which never wraps and never loses precision. dt is that
' step in seconds, capped at 0.1 so a stall doesn't teleport the fish. The
' scene (camera pan, sway, bubbles, fish) runs on sceneMs, the same capped
' steps, so after a stall the scenery doesn't jump ahead of the fish; ms, the
' wall clock, is kept for pacing only.
sub RunScreenSaver()
    screen = CreateObject("roScreen", true, 1920, 1080)   ' double-buffered
    screen.SetAlphaEnable(true)
    port = CreateObject("roMessagePort")
    screen.SetMessagePort(port)
    aq = aqCreate()
    clock = CreateObject("roTimespan")
    last = clock.TotalMilliseconds()
    ms = 0&
    sceneMs = 0&
    frames = 0
    ' frame steps seen this report, in ms: up to 15, 16-17, 18-33, over 33
    ' (at 60 fps an even step is 16 or 17; spread says the swap isn't landing
    ' steadily on vsync)
    steps = [0, 0, 0, 0]
    reportLeft = 5000
    ' Pacing: 60 fps while the frames keep up. If more than 5 % of frames miss
    ' a vsync in three 2 s windows running, an uneven ~45-58 fps judders worse
    ' than a steady rate, so the loop drops to 30 fps: every frame on a fixed
    ' 33.3 ms schedule (sleeping to just before each slot; the swap then lands
    ' on the next vsync). After 30 s it tries 60 fps again, so a busy stretch of
    ' the pan doesn't hold it at 30 for good. One stall (a screenshot, a GC)
    ' never trips it. Motion is dt-based: speeds are the same at either rate.
    half = false
    halfLeft = 0          ' ms left at 30 fps before trying 60 again
    slots = 0             ' 30 fps slots since halfStart
    halfStart = 0&
    slow = 0
    badWindows = 0
    windowLeft = 2000
    lastSwap = 0&
    while true
        msg = port.GetMessage()   ' non-blocking; never Wait(0) here
        if type(msg) = "roUniversalControlEvent" then return
        now = clock.TotalMilliseconds()
        stepMs = now - last
        last = now
        if stepMs < 1 then stepMs = 1
        ms = ms + stepMs
        if stepMs <= 15
            steps[0] = steps[0] + 1
        else if stepMs <= 17
            steps[1] = steps[1] + 1
        else if stepMs <= 33
            steps[2] = steps[2] + 1
        else
            steps[3] = steps[3] + 1
        end if
        if stepMs > 100 then stepMs = 100   ' after a stall, no teleporting
        sceneMs = sceneMs + stepMs
        dt = stepMs / 1000

        aqLap(aq, "idle")
        aq.half = half
        aqDraw(aq, screen, sceneMs)
        aqUpdate(aq, sceneMs, dt)
        aqLap(aq, "sim")
        if half
            slots = slots + 1
            nextAt = halfStart + (slots * 100) \ 3
            hold = nextAt - (ms + (clock.TotalMilliseconds() - now)) - 2
            if hold > 0
                Sleep(Int(hold))
            else if hold < -33
                ' more than a slot behind (a stall): restart the schedule from
                ' here rather than running unpaced until it catches up
                halfStart = ms + (clock.TotalMilliseconds() - now)
                slots = 0
            end if
        end if
        screen.SwapBuffers()
        aqLap(aq, "swap")
        swapAt = ms + (clock.TotalMilliseconds() - now)

        if half
            halfLeft = halfLeft - stepMs
            if halfLeft <= 0
                half = false
                badWindows = 0
                slow = 0
                windowLeft = 2000
                print "aquarium: trying 60 fps again"
            end if
        else
            if swapAt - lastSwap > 20 then slow = slow + 1
            windowLeft = windowLeft - stepMs
            if windowLeft <= 0
                if slow > 6 and ms > 4000 then badWindows = badWindows + 1 else badWindows = 0
                if badWindows >= 3
                    half = true
                    halfLeft = 30000
                    halfStart = swapAt
                    slots = 0
                    print "aquarium: frames not keeping up (" + slow.ToStr() + " slow in 2 s, 3 windows running), pacing to 30 fps"
                end if
                slow = 0
                windowLeft = 2000
            end if
        end if
        lastSwap = swapAt

        ' dev aid: frame rate (and with aqProfile() section times) on the debug
        ' console: port 8087 (the screensaver's own context)
        frames = frames + 1
        reportLeft = reportLeft - stepMs
        if reportLeft <= 0
            print "aquarium fps " + Str(frames / 5) + "  fish on screen" + Str(Int(aq.drawn / frames)) + "  mirror copies/s" + Str(aq.mirCopy / 5) + "  skipped/s" + Str(aq.mirSkip / 5) + "  steps ms <=15/16-17/18-33/>33 " + steps[0].ToStr() + "/" + steps[1].ToStr() + "/" + steps[2].ToStr() + "/" + steps[3].ToStr()
            steps = [0, 0, 0, 0]
            aq.drawn = 0
            aq.mirCopy = 0
            aq.mirSkip = 0
            aqProfileReport(aq, frames)
            frames = 0
            reportLeft = reportLeft + 5000
        end if
    end while
end sub
