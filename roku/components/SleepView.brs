sub init()
    for each id in ["words", "plain", "lyrics", "now", "near", "about", "controls", "previous", "toggle", "next", "timer", "hide", "drift", "clock", "stopAfter"]
        m[id + "Node"] = m.top.FindNode(id)
    end for
    m.hideNode.ObserveField("fire", "onHide")
    m.driftNode.ObserveField("fire", "onDrift")
    m.clockNode.ObserveField("fire", "onClock")
    m.stopAfterNode.ObserveField("fire", "onStopAfter")
    m.offsets = [[0, 0], [16, -10], [-14, 12], [10, 16], [-16, -8]]
    m.offset = 0
    m.minutes = [0, 15, 30, 45, 60]
    m.chosen = 0
    m.column = "toggle"
    m.lines = []
end sub

sub onActive()
    if m.top.active then
        m.driftNode.control = "start"
        m.clockNode.control = "start"
        onHide()
        onWords()
    else
        m.driftNode.control = "stop"
        m.clockNode.control = "stop"
    end if
end sub

sub onWords()
    m.lines = LyricLines(m.top.info)
    About()
    synced = m.lines.Count() > 0
    m.plainNode.visible = not synced
    m.lyricsNode.visible = synced
    m.aboutNode.visible = synced
    ' Only while it can be seen: making the lines takes a moment.
    if not m.top.active then return
    if synced then
        m.lyricsNode.lines = m.lines
        m.lyricsNode.position = m.top.position
    else
        m.nowNode.text = Words(m.top.song, "title")
        m.nearNode.text = Words(m.top.song, "artist")
    end if
end sub

sub onPosition()
    if m.lines.Count() > 0 then m.lyricsNode.position = m.top.position
end sub

sub About()
    now = CreateObject("roDateTime")
    now.ToLocalTime()
    hour = now.GetHours()
    minute = now.GetMinutes()
    pad = ""
    if minute < 10 then pad = "0"
    clockText = hour.ToStr() + ":" + pad + minute.ToStr()
    m.aboutNode.text = Words(m.top.song, "title") + " · " + Words(m.top.song, "artist") + " · " + clockText
end sub

sub onClock()
    About()
end sub

sub onDrift()
    m.offset = (m.offset + 1) mod m.offsets.Count()
    m.wordsNode.translation = m.offsets[m.offset]
end sub

sub onPlaying()
    if m.top.playing then m.toggleNode.icon = "pause" else m.toggleNode.icon = "play"
end sub

sub onHide()
    m.controlsNode.visible = false
end sub

sub onStopAfter()
    m.chosen = 0
    m.timerNode.text = "Sleep timer off"
    m.top.action = "stopmusic"
end sub

sub Show()
    m.previousNode.visible = m.top.canSkip
    m.nextNode.visible = m.top.canSkip
    m.controlsNode.visible = true
    m.hideNode.control = "stop"
    m.hideNode.control = "start"
    for each id in ["previous", "toggle", "next", "timer"]
        m[id + "Node"].focused = id = m.column
    end for
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if key = "back" then
        m.top.action = "close"
        return true
    end if
    ' Play, rewind, forward and replay keep working as everywhere else.
    if key = "play" or key = "rewind" or key = "fastforward" or key = "replay" then return false
    if not m.controlsNode.visible then
        m.column = "toggle"
        Show()
        return true
    end if
    order = ["previous", "toggle", "next", "timer"]
    if not m.top.canSkip then order = ["toggle", "timer"]
    at = 0
    for i = 0 to order.Count() - 1
        if order[i] = m.column then at = i
    end for
    if key = "left" and at > 0 then at = at - 1
    if key = "right" and at < order.Count() - 1 then at = at + 1
    m.column = order[at]
    if key = "OK" then
        if m.column = "timer" then
            m.chosen = (m.chosen + 1) mod m.minutes.Count()
            m.stopAfterNode.control = "stop"
            if m.minutes[m.chosen] = 0 then
                m.timerNode.text = "Sleep timer off"
            else
                m.timerNode.text = "Stop in " + m.minutes[m.chosen].ToStr() + " min"
                m.stopAfterNode.duration = m.minutes[m.chosen] * 60
                m.stopAfterNode.control = "start"
            end if
        else
            m.top.action = m.column
        end if
    end if
    Show()
    return true
end function
