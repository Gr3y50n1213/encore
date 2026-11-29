sub init()
    for each id in ["art", "coverGround", "cover", "title", "by", "bar", "elapsed", "length", "previous", "toggle", "next", "like", "shuffle", "queue", "sleep", "lyrics", "after", "note"]
        m[id + "Node"] = m.top.FindNode(id)
    end for
    m.lines = []
    m.artFrom = ""
    m.rounded = ""
    ' Where the remote is: "controls" (previous, play, next) or "top" (queue, Sleep mode).
    m.row = "controls"
    m.column = "toggle"
    m.top.ObserveField("focusedChild", "onShape")
    m.top.ObserveField("visible", "onPlaying")
    onShape()
end sub

sub onSong()
    s = m.top.song
    m.titleNode.text = Words(s, "title")
    by = Words(s, "artist")
    album = Words(s, "album")
    if by <> "" and album <> "" then by = by + " · " + album else by = by + album
    m.byNode.text = by
    ShowCover(Words(s, "art"))
end sub

' The cover is shown once its round copy is made (RoundCover); the plain one if it can't be.
sub ShowCover(from as String)
    if from = m.artFrom then return
    m.artFrom = from
    m.coverNode.uri = ""
    if from = "" then return
    m.rounding = CreateObject("roSGNode", "RoundCover")
    m.rounding.source = from
    ' The copy before this one is no longer needed.
    m.rounding.old = m.rounded
    m.rounding.ObserveField("result", "onRounded")
    m.rounding.control = "RUN"
end sub

sub onRounded(event as Object)
    result = event.GetData()
    if result.source <> m.artFrom then return
    if result.path = "" then
        m.coverNode.uri = result.source
    else
        m.rounded = result.path
        m.coverNode.uri = result.path
    end if
end sub

sub onInfo()
    m.lines = LyricLines(m.top.info)
    m.lyricsNode.lines = m.lines
    after = ""
    following = invalid
    info = m.top.info
    if info <> invalid then
        if info.DoesExist("next") then following = info.next
    end if
    if following <> invalid then
        after = "Next: " + Words(following, "title")
        if Words(following, "artist") <> "" then after = after + " · " + Words(following, "artist")
    end if
    m.afterNode.text = after
    onShape()
end sub

function HasQueue() as Boolean
    info = m.top.info
    if info = invalid then return false
    if not info.DoesExist("queue") then return false
    if GetInterface(info.queue, "ifArray") = invalid then return false
    return info.queue.Count() > 1
end function

' Places everything for the layout in use and shows only what works.
sub onShape()
    hasWords = m.lines.Count() > 0
    if hasWords then
        Place(m.artNode, 153, 82)
        Size(480)
        wide = 594
        Text(m.titleNode, 96, 588, wide, "left")
        Text(m.byNode, 96, 654, wide, "left")
        Bar(96, 706, wide)
        centre = 96 + wide / 2 : row = 870
    else
        Place(m.artNode, 730, 62)
        Size(460)
        Text(m.titleNode, 360, 546, 1200, "center")
        Text(m.byNode, 360, 612, 1200, "center")
        Bar(560, 668, 800)
        centre = 960 : row = 832
    end if
    m.lyricsNode.visible = hasWords
    m.afterNode.visible = not hasWords

    skip = m.top.canSkip
    m.previousNode.visible = skip
    m.nextNode.visible = skip
    Place(m.toggleNode, centre - 84, row - 56)
    Place(m.previousNode, centre - 84 - 28 - 88, row - 44)
    Place(m.nextNode, centre + 84 + 28, row - 44)
    own = m.top.canLike
    m.likeNode.visible = own
    m.shuffleNode.visible = own
    Place(m.likeNode, centre - 84 - 28 - 88 - 20 - 88, row - 44)
    Place(m.shuffleNode, centre + 84 + 28 + 88 + 20, row - 44)

    m.queueNode.visible = HasQueue() and skip
    Place(m.sleepNode, 1824 - 272, 82)
    Place(m.queueNode, 1824 - 272 - 20 - 190, 82)
    if not m[m.column + "Node"].visible then
        m.row = "controls" : m.column = "toggle"
    end if
    Ring()
end sub

sub Place(node as Object, x as Float, y as Float)
    node.translation = [x, y]
end sub

sub Size(side as Integer)
    m.coverGroundNode.width = side : m.coverGroundNode.height = side
    m.coverNode.width = side : m.coverNode.height = side
end sub

sub Text(node as Object, x as Float, y as Float, wide as Float, align as String)
    node.translation = [x, y]
    node.width = wide
    node.horizAlign = align
end sub

' `y` is the top of the bar's old 32 px band; the bar's handle reaches 8 px above it.
sub Bar(x as Float, y as Float, wide as Float)
    Place(m.barNode, x, y - 8)
    m.barNode.barWidth = wide
    Place(m.elapsedNode, x, y + 46)
    Place(m.lengthNode, x + wide - 200, y + 46)
    m.lengthNode.width = 200
end sub

sub onPlaying()
    ' The wave runs only where it can be seen (it is redrawn every frame).
    m.barNode.playing = m.top.playing and m.top.visible and not m.top.covered
    if m.top.playing then m.toggleNode.icon = "pause" else m.toggleNode.icon = "play"
end sub

sub onTime()
    d = m.top.duration
    p = m.top.position
    m.barNode.duration = d
    if d > 0 then m.barNode.progress = p / d else m.barNode.progress = 0
    m.elapsedNode.text = Clock(p)
    if d > 0 then m.lengthNode.text = Clock(d) else m.lengthNode.text = ""
    m.lyricsNode.position = p
end sub

sub onLiked()
    if m.top.liked then m.likeNode.icon = "heart_on" else m.likeNode.icon = "heart"
end sub

sub onNote()
    m.noteNode.text = m.top.note
end sub

sub Ring()
    focused = m.top.IsInFocusChain()
    for each id in ["like", "previous", "toggle", "next", "shuffle", "queue", "sleep"]
        m[id + "Node"].focused = focused and id = m.column
    end for
end sub

' The remote: left and right along a row, up and down between the rows, OK presses.
function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if key = "OK" then
        m.top.action = m.column
        return true
    end if
    rows = { controls: ["like", "previous", "toggle", "next", "shuffle"], top: ["queue", "sleep"] }
    if key = "up" and m.row = "controls" then
        m.row = "top" : m.column = "sleep"
    else if key = "down" and m.row = "top" then
        m.row = "controls" : m.column = "toggle"
    else if key = "left" or key = "right" then
        shown = []
        for each id in rows[m.row]
            if m[id + "Node"].visible then shown.Push(id)
        end for
        at = 0
        for i = 0 to shown.Count() - 1
            if shown[i] = m.column then at = i
        end for
        if key = "left" and at > 0 then at = at - 1
        if key = "right" and at < shown.Count() - 1 then at = at + 1
        m.column = shown[at]
    else
        return false
    end if
    Ring()
    return true
end function
