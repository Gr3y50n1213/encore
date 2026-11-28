sub init()
    m.posters = [m.top.FindNode("a"), m.top.FindNode("b")]
    m.front = 0
    m.fade = m.top.FindNode("fade")
    for each p in m.posters
        p.ObserveField("loadStatus", "onLoaded")
    end for
    onMoving()
end sub

sub onUri()
    if m.top.uri = "" then return
    back = m.posters[1 - m.front]
    if back.uri = m.top.uri then
        show()
    else
        back.uri = m.top.uri
    end if
end sub

sub onLoaded()
    back = m.posters[1 - m.front]
    if back.loadStatus = "ready" and back.uri = m.top.uri then show()
end sub

' Fade the waiting poster in over the one showing.
sub show()
    incoming = 1 - m.front
    m.top.FindNode("fadeIn").fieldToInterp = m.posters[incoming].id + ".opacity"
    outgoing = m.top.FindNode("fadeOut")
    outgoing.fieldToInterp = m.posters[m.front].id + ".opacity"
    if m.posters[m.front].uri = "" then outgoing.keyValue = [0.0, 0.0] else outgoing.keyValue = [1.0, 0.0]
    m.front = incoming
    m.fade.control = "start"
end sub

sub onMoving()
    drift = m.top.FindNode("drift")
    if m.top.moving then drift.control = "start" else drift.control = "stop"
end sub
