' The geometry is Material's (LinearWavyProgressModifiers.kt) with the app's handle:
' see the XML. All numbers are screen pixels.

sub init()
    for each id in ["clip", "flat", "startCap", "endCap", "trackCap", "track", "stop", "handle", "ticker", "run"]
        m[id + "Node"] = m.top.FindNode(id)
    end for
    ' One picture for each of the wave's eight heights, all loaded from the start: a
    ' Roku loads a Poster's new picture a moment late, which would blink.
    m.waves = []
    for i = 1 to 8
        wave = m.clipNode.CreateChild("Poster")
        wave.width = 1120 : wave.height = 24
        wave.blendColor = "0xC3B2FFFF"
        wave.visible = false
        wave.uri = "pkg:/images/ui/wave_" + i.ToStr() + ".png"
        m.waves.Push(wave)
    end for
    m.tickerNode.AddField("phase", "float", false)
    m.top.FindNode("turn").fieldToInterp = "ticker.phase"
    m.tickerNode.ObserveField("phase", "onFrame")
    m.shift = 0.0
    ' The wave's height, 0 flat to 1 full, and its way from one to the other.
    m.height = 0.0
    m.from = 0.0
    m.to = 0.0
    m.changing = false
    m.change = CreateObject("roTimespan")
    m.since = CreateObject("roTimespan")
    m.level = 0
    onPlaying()
end sub

sub onShape()
    Draw()
end sub

sub onProgress()
    m.since.Mark()
    Draw()
end sub

sub onPlaying()
    target = 0.0
    if m.top.playing then target = 1.0
    if target <> m.to then
        m.from = m.height
        m.to = target
        m.changing = true
        m.change.Mark()
    end if
    m.since.Mark()
    if m.top.playing or m.changing then
        if m.runNode.state <> "running" then m.runNode.control = "start"
    end if
    Draw()
end sub

' A frame: the wave slides, its height eases toward playing or paused, the handle glides.
sub onFrame()
    if m.changing then
        ' Half a second, with Material's easing for growing and for flattening.
        t = m.change.TotalMilliseconds() / 500
        if t >= 1 then
            m.height = m.to
            m.changing = false
        else if m.to > m.from then
            m.height = m.from + (m.to - m.from) * Eased(t, 0.2, 0.0, 0.0, 1.0)
        else
            m.height = m.from + (m.to - m.from) * Eased(t, 0.3, 0.0, 0.8, 0.15)
        end if
    end if
    if not m.top.playing and not m.changing then m.runNode.control = "stop"
    ' One wavelength (80 px) per turn of the phase, toward the start.
    m.shift = m.tickerNode.phase * 80
    Draw()
end sub

' The cubic Bezier easing (x1, y1, x2, y2) at time t, found by halving.
function Eased(t as Float, x1 as Float, y1 as Float, x2 as Float, y2 as Float) as Float
    low = 0.0
    high = 1.0
    s = t
    for i = 1 to 16
        s = (low + high) / 2
        x = 3 * (1 - s) * (1 - s) * s * x1 + 3 * (1 - s) * s * s * x2 + s * s * s
        if x < t then low = s else high = s
    end for
    return 3 * (1 - s) * (1 - s) * s * y1 + 3 * (1 - s) * s * s * y2 + s * s * s
end function

' From 0 at t <= 0 to 1 at t >= 1, gently at both ends.
function Smooth(t as Float) as Float
    if t <= 0 then return 0
    if t >= 1 then return 1
    return t * t * (3 - 2 * t)
end function

' How far the line's middle is below the bar's middle at x along the wave.
function WaveAt(x as Float, peak as Float) as Float
    half = Int(x / 40)
    u = x / 40 - half
    y = 4 * peak * u * (1 - u)
    if half mod 2 = 1 then y = -y
    return y
end function

sub Draw()
    full = m.top.barWidth
    p = m.top.progress
    ' Between reports the handle runs on, as on the phone (never more than a report's gap).
    if m.top.playing and m.top.duration > 0 then
        ahead = m.since.TotalMilliseconds() / 1000
        if ahead > 0.3 then ahead = 0.3
        p = p + ahead / m.top.duration
    end if
    if p < 0 then p = 0
    if p > 1 then p = 1
    ' The handle's centre, kept clear of both ends.
    head = p * full
    if head < 8 then head = 8
    if head > full - 8 then head = full - 8
    m.handleNode.translation = [head - 4, 0]

    ' The played part runs from one round end (centre at 4) to the other, 4 px short of
    ' the handle. Under 20 px of it there is none: a dot or a stub reads as a fault.
    last = head - 12
    played = last >= 16
    ' The wave lies flat in a song's first moments, rises as the played part grows (from
    ' half a wavelength to two) and settles again before the end.
    risen = m.height * Smooth((last - 44) / 120) * Smooth((full - 8 - head) / 120)
    level = Int(risen * 8 + 0.5)
    waving = played and level > 0
    if m.level > 0 and (not waving or m.level <> level) then
        m.waves[m.level - 1].visible = false
        m.level = 0
    end if
    m.flatNode.visible = played and level = 0
    m.startCapNode.visible = played
    m.endCapNode.visible = played
    peak = 6.0 * level / 8
    shift = 0.0
    if level > 0 then shift = m.shift
    if waving then
        m.level = level
        m.clipNode.clippingRect = [4, 0, last - 4, 48]
        m.waves[level - 1].translation = [-shift, 12]
        m.waves[level - 1].visible = true
    end if
    if played then
        m.flatNode.translation = [4, 20]
        m.flatNode.width = last - 4
        m.startCapNode.translation = [0, 20 + WaveAt(4 + shift, peak)]
        m.endCapNode.translation = [last - 4, 20 + WaveAt(last + shift, peak)]
    end if

    ' The track: a round start 4 px after the handle, to the end, where the dot sits.
    first = head + 8
    tracked = first + 4 < full - 4
    m.trackCapNode.visible = tracked
    m.trackNode.visible = tracked
    if tracked then
        m.trackCapNode.translation = [first, 20]
        m.trackNode.translation = [first + 4, 20]
        m.trackNode.width = full - 4 - (first + 4)
    end if
    m.stopNode.visible = first <= full - 8
    m.stopNode.translation = [full - 8, 20]
end sub
