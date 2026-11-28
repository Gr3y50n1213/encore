sub init()
    m.tick = m.top.FindNode("tick")
    m.tick.ObserveField("fire", "onTick")
end sub

sub onControl()
    c = m.top.control
    if c = "play" then
        if m.top.content <> invalid then
            ' For the test to read: the address the song would stream from, without its key.
            print "[encore] stream "; m.top.content.url.Split("&ApiKey=")[0]
        end if
        m.top.duration = 30
        m.top.position = 0
        m.top.state = "playing"
        m.tick.control = "start"
    else if c = "pause" then
        m.top.state = "paused"
    else if c = "resume" then
        m.top.state = "playing"
    else if c = "stop" then
        m.tick.control = "stop"
        m.top.state = "stopped"
    end if
end sub

sub onSeek()
    m.top.position = m.top.seek
end sub

sub onTick()
    if m.top.state <> "playing" then return
    m.top.position = m.top.position + 0.5
    if m.top.position >= m.top.duration then
        m.tick.control = "stop"
        m.top.state = "finished"
    end if
end sub
