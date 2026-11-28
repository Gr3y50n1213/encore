sub init()
    onShape()
    onPlaying()
end sub

sub onShape()
    full = m.top.barWidth
    p = m.top.progress
    if p < 0 then p = 0
    if p > 1 then p = 1
    at = Int(p * (full - 8))
    m.top.FindNode("clip").clippingRect = [0, 0, at, 32]
    m.top.FindNode("flat").width = at
    m.top.FindNode("thumb").translation = [at, -1]
    rest = m.top.FindNode("rest")
    gap = at + 18
    rest.translation = [gap, 13]
    if full > gap then rest.width = full - gap else rest.width = 0
end sub

sub onPlaying()
    playing = m.top.playing
    m.top.FindNode("wave").visible = playing
    m.top.FindNode("flat").visible = not playing
    slide = m.top.FindNode("slide")
    if playing then slide.control = "start" else slide.control = "stop"
end sub
