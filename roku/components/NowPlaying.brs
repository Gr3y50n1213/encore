sub init()
    for each id in ["face", "art", "coverGround", "cover", "title", "by", "bar", "elapsed", "length", "previous", "toggle", "next", "like", "mode", "queue", "sleep", "lyrics", "after", "note", "fadeOut", "fadeOutStep", "fadeIn", "fadeInStep", "coverIn", "slide", "patience"]
        m[id + "Node"] = m.top.FindNode(id)
    end for
    m.lines = []
    ' The layout in use: with words (side) or without (middle).
    m.sideways = false
    m.placed = false
    ' The song on screen, and the one waiting to take its place.
    m.shown = invalid
    m.waiting = invalid
    m.waitingInfo = invalid
    ' "" at rest, "out" fading away, "wait" faded out until the new song is ready.
    m.step = ""
    m.late = false
    ' The cover wanted, whether it has loaded, and round copies already made.
    m.artFrom = ""
    m.coverReady = true
    m.rounds = {}
    m.roundOrder = []
    m.rounding = {}
    m.stale = []
    m.playMode = ""
    ' Where the remote is: "controls" (previous, play, next) or "top" (queue, Sleep mode).
    m.row = "controls"
    m.column = "toggle"
    m.fadeOutNode.ObserveField("state", "onFadedOut")
    m.patienceNode.ObserveField("fire", "onPatience")
    m.coverNode.ObserveField("loadStatus", "onCoverLoad")
    m.top.ObserveField("focusedChild", "Ring")
    m.top.ObserveField("visible", "onShown")
    onShape()
end sub

' Whether a change would be seen (and so should be smooth).
function Seen() as Boolean
    return m.top.visible and not m.top.covered
end function

' --- A new song. ---

sub onSong()
    s = m.top.song
    if s = invalid then return
    if m.waiting = invalid and m.shown <> invalid then
        ' The same song again (repeated, or its address changed): nothing to change.
        if Same(s, m.shown) then return
    end if
    m.waiting = s
    m.waitingInfo = invalid
    m.late = false
    if not Seen() or m.shown = invalid then
        m.step = "wait"
        m.fadeOutNode.control = "stop"
        m.faceNode.opacity = 0
        ShowCover(Words(s, "art"))
        m.patienceNode.control = "stop"
        m.patienceNode.control = "start"
        ' Nobody is watching: no need to wait for the cover.
        if not Seen() then
            m.late = true
            TryShow()
        end if
    else if m.step = "" then
        FadeAway()
    else if m.step = "wait" then
        ShowCover(Words(s, "art"))
        m.patienceNode.control = "stop"
        m.patienceNode.control = "start"
    end if
end sub

function Same(a as Object, b as Object) as Boolean
    for each key in ["title", "artist", "album", "art"]
        if Words(a, key) <> Words(b, key) then return false
    end for
    return true
end function

' From however bright it is now.
sub FadeAway()
    m.step = "out"
    m.fadeInNode.control = "stop"
    m.fadeOutStepNode.keyValue = [m.faceNode.opacity, 0.0]
    m.fadeOutNode.control = "start"
end sub

sub onFadedOut()
    if m.fadeOutNode.state <> "stopped" or m.step <> "out" then return
    m.step = "wait"
    ShowCover(Words(m.waiting, "art"))
    m.patienceNode.control = "stop"
    m.patienceNode.control = "start"
    TryShow()
end sub

sub onPatience()
    m.late = true
    TryShow()
end sub

function Known(info as Dynamic) as Boolean
    if info = invalid then return false
    if info.DoesExist("pending") then return info.pending <> true
    return true
end function

' Shows the waiting song once its cover and words are here (or it has waited enough).
sub TryShow()
    if m.step <> "wait" or m.waiting = invalid then return
    if not m.late and not (Known(m.waitingInfo) and m.coverReady) then return
    m.patienceNode.control = "stop"
    m.step = ""
    Fill()
    if Seen() then
        m.fadeInStepNode.keyValue = [0.0, 1.0]
        m.fadeInNode.control = "start"
    else
        m.faceNode.opacity = 1
    end if
end sub

' Puts the waiting song on screen (while it can't be seen).
sub Fill()
    s = m.waiting
    info = m.waitingInfo
    m.shown = s
    m.waiting = invalid
    m.waitingInfo = invalid
    m.titleNode.text = Words(s, "title")
    by = Words(s, "artist")
    album = Words(s, "album")
    if by <> "" and album <> "" then by = by + " · " + album else by = by + album
    m.byNode.text = by
    ShowCover(Words(s, "art"))
    ' Words still on their way: the layout stays as it was until they are known.
    sideways = m.sideways
    m.lines = []
    if Known(info) then
        m.lines = LyricLines(info)
        sideways = m.lines.Count() > 0
    end if
    m.lyricsNode.lines = m.lines
    Layout(sideways)
    Following(info)
    onTime()
end sub

' --- The queue, words and mode. ---

sub onInfo()
    info = m.top.info
    ShowMode(info)
    if m.waiting <> invalid then
        m.waitingInfo = info
        Buttons()
        TryShow()
        return
    end if
    if not Known(info) then
        Buttons()
        return
    end if
    lines = LyricLines(info)
    if m.shown <> invalid and (lines.Count() > 0) <> m.sideways and Seen() then
        ' The words arrived after the song was shown: change layout the same smooth way.
        m.waiting = m.shown
        m.waitingInfo = info
        m.late = false
        FadeAway()
        Buttons()
        return
    end if
    changed = lines.Count() <> m.lines.Count()
    if not changed and lines.Count() > 0 then changed = lines[0].text <> m.lines[0].text
    m.lines = lines
    if changed then
        m.lyricsNode.lines = lines
        m.lyricsNode.position = m.top.position
    end if
    Layout(lines.Count() > 0)
    Following(info)
end sub

sub Following(info as Dynamic)
    after = ""
    song = invalid
    if info <> invalid then
        if info.DoesExist("next") then song = info.next
    end if
    if song <> invalid then
        after = "Next: " + Words(song, "title")
        if Words(song, "artist") <> "" then after = after + " · " + Words(song, "artist")
    end if
    m.afterNode.text = after
end sub

' The mode button: shown when whoever plays says which mode it is in.
sub ShowMode(info as Dynamic)
    if info = invalid then return
    if info.DoesExist("mode") then
        m.playMode = Words(info, "mode")
    else if Known(info) then
        m.playMode = ""
    end if
    icon = "shuffle"
    if m.playMode = "smart" then icon = "smart_shuffle"
    if m.playMode = "one" then icon = "repeat_one"
    if m.playMode = "autoplay" then icon = "autoplay"
    kind = "plain"
    if m.playMode <> "" and m.playMode <> "off" then kind = "tonal"
    if m.modeNode.icon <> icon then m.modeNode.icon = icon
    if m.modeNode.kind <> kind then m.modeNode.kind = kind
end sub

function HasQueue() as Boolean
    info = m.top.info
    if info = invalid then return false
    if not info.DoesExist("queue") then return false
    if GetInterface(info.queue, "ifArray") = invalid then return false
    return info.queue.Count() > 1
end function

' --- Places. ---

sub onShape()
    Layout(m.sideways)
end sub

' Places the song's own parts (changed only while faded out, or when first shown) and
' glides the buttons to their places.
sub Layout(sideways as Boolean)
    changed = sideways <> m.sideways
    m.sideways = sideways
    if sideways then
        Place(m.artNode, 153, 82)
        Size(480)
        wide = 594
        Text(m.titleNode, 96, 588, wide, "left")
        Text(m.byNode, 96, 654, wide, "left")
        Bar(96, 706, wide)
    else
        Place(m.artNode, 730, 62)
        Size(460)
        Text(m.titleNode, 360, 546, 1200, "center")
        Text(m.byNode, 360, 612, 1200, "center")
        Bar(560, 668, 800)
    end if
    m.lyricsNode.visible = sideways
    m.afterNode.visible = not sideways
    Buttons(changed and m.placed and Seen())
    m.placed = true
end sub

sub Buttons(glide = false as Boolean)
    centre = 960 : row = 832
    if m.sideways then
        centre = 393 : row = 870
    end if
    skip = m.top.canSkip
    m.previousNode.visible = skip
    m.nextNode.visible = skip
    m.likeNode.visible = m.top.canLike
    m.modeNode.visible = m.playMode <> "" and skip
    m.slideNode.control = "stop"
    m.slideNode.RemoveChildrenIndex(m.slideNode.GetChildCount(), 0)
    Move(m.toggleNode, centre - 84, row - 56, glide)
    Move(m.previousNode, centre - 84 - 28 - 88, row - 44, glide)
    Move(m.nextNode, centre + 84 + 28, row - 44, glide)
    Move(m.likeNode, centre - 84 - 28 - 88 - 20 - 88, row - 44, glide)
    Move(m.modeNode, centre + 84 + 28 + 88 + 20, row - 44, glide)
    if glide then m.slideNode.control = "start"
    m.queueNode.visible = HasQueue() and skip
    Place(m.sleepNode, 1824 - 272, 82)
    Place(m.queueNode, 1824 - 272 - 20 - 190, 82)
    if not m[m.column + "Node"].visible then
        m.row = "controls" : m.column = "toggle"
    end if
    Ring()
end sub

sub Move(node as Object, x as Float, y as Float, glide as Boolean)
    if not glide then
        node.translation = [x, y]
        return
    end if
    glider = m.slideNode.CreateChild("Vector2DFieldInterpolator")
    glider.key = [0.0, 1.0]
    glider.keyValue = [node.translation, [x, y]]
    glider.fieldToInterp = node.id + ".translation"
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
    node.horizAlign = align
    node.boxWidth = wide
end sub

' `y` is the top of the bar's old 32 px band; the bar's handle reaches 8 px above it.
sub Bar(x as Float, y as Float, wide as Float)
    Place(m.barNode, x, y - 8)
    m.barNode.barWidth = wide
    Place(m.elapsedNode, x, y + 46)
    Place(m.lengthNode, x + wide - 200, y + 46)
    m.lengthNode.width = 200
end sub

' --- The cover. ---

' The cover is shown as its round copy (RoundCover); the plain one if that can't be made.
sub ShowCover(from as String)
    if from = m.artFrom then return
    m.artFrom = from
    m.coverReady = false
    m.coverInNode.control = "stop"
    m.coverNode.opacity = 0
    m.coverNode.uri = ""
    if from = "" then
        m.coverReady = true
    else if m.rounds.DoesExist(from) then
        Use(m.rounds[from])
    else
        MakeRound(from)
    end if
end sub

sub Use(path as String)
    m.coverNode.uri = path
    onCoverLoad()
end sub

sub onCoverLoad()
    status = m.coverNode.loadStatus
    if m.coverNode.uri = "" or (status <> "ready" and status <> "failed") then return
    first = not m.coverReady
    m.coverReady = true
    if first then
        ' Arriving on a song already on screen, it fades in; otherwise with the song.
        if m.step = "" and Seen() then m.coverInNode.control = "start" else m.coverNode.opacity = 1
    end if
    TryShow()
end sub

sub onUpcoming()
    from = m.top.upcoming
    if from <> "" and not m.rounds.DoesExist(from) then MakeRound(from)
end sub

sub MakeRound(from as String)
    if m.rounding.DoesExist(from) then return
    task = CreateObject("roSGNode", "RoundCover")
    task.source = from
    ' Copies no longer kept are deleted on the way.
    task.stale = m.stale
    m.stale = []
    task.ObserveField("result", "onRounded")
    m.rounding[from] = task
    task.control = "RUN"
end sub

sub onRounded(event as Object)
    result = event.GetData()
    m.rounding.Delete(result.source)
    path = result.source
    if result.path <> "" then
        path = result.path
        m.rounds[result.source] = path
        m.roundOrder.Push(result.source)
        ' A few are kept: the one showing, the next, and the ones just played.
        while m.roundOrder.Count() > 6
            old = m.roundOrder.Shift()
            if old <> m.artFrom and m.rounds.DoesExist(old) then
                m.stale.Push(m.rounds[old])
                m.rounds.Delete(old)
            end if
        end while
    end if
    if result.source = m.artFrom then Use(path)
end sub

' --- Playing. ---

sub onShown()
    if not m.top.visible and m.step <> "" then
        ' Left mid-change: finish it unseen.
        m.late = true
        m.step = "wait"
        m.fadeOutNode.control = "stop"
        TryShow()
    end if
    onPlaying()
end sub

sub onPlaying()
    ' The wave runs only where it can be seen (it is redrawn every frame).
    m.barNode.playing = m.top.playing and m.top.visible and not m.top.covered
    ' So do long names.
    m.titleNode.active = m.top.visible and not m.top.covered
    m.byNode.active = m.top.visible and not m.top.covered
    if m.top.playing then m.toggleNode.icon = "pause" else m.toggleNode.icon = "play"
end sub

sub onTime()
    ' The old song stays as it was while it fades away.
    if m.step = "out" then return
    d = m.top.duration
    p = m.top.position
    m.barNode.duration = d
    if d > 0 then m.barNode.progress = p / d else m.barNode.progress = 0
    at = Clock(p)
    if m.elapsedNode.text <> at then m.elapsedNode.text = at
    total = ""
    if d > 0 then total = Clock(d)
    if m.lengthNode.text <> total then m.lengthNode.text = total
    if m.step = "" then m.lyricsNode.position = p
end sub

sub onLiked()
    if m.top.liked then m.likeNode.icon = "heart_on" else m.likeNode.icon = "heart"
end sub

sub onNote()
    m.noteNode.text = m.top.note
end sub

sub Ring()
    focused = m.top.IsInFocusChain()
    for each id in ["like", "previous", "toggle", "next", "mode", "queue", "sleep"]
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
    rows = { controls: ["like", "previous", "toggle", "next", "mode"], top: ["queue", "sleep"] }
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
