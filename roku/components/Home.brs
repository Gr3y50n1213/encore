sub init()
    for each id in ["page", "greeting", "jump", "jumpRing", "jumpArt", "jumpTitle", "jumpBy", "shelves", "empty", "glide", "glideStep"]
        m[id + "Node"] = m.top.FindNode(id)
    end for
    m.names = ["Made for you", "Recently added", "Favourite albums", "Playlists"]
    m.shelves = []
    for i = 0 to m.names.Count() - 1
        shelf = m.shelvesNode.CreateChild("Group")
        shelf.visible = false
        label = shelf.CreateChild("Label")
        label.text = m.names[i]
        label.color = "0xF1EEFAFF"
        font = CreateObject("roSGNode", "Font")
        font.uri = "pkg:/fonts/Inter-ExtraBold.ttf"
        font.size = 30
        label.font = font
        grid = shelf.CreateChild("Grid")
        grid.translation = [0, 56]
        grid.columns = 6
        grid.rows = 1
        grid.ObserveField("action", "onGrid")
        m.shelves.Push({ group: shelf, grid: grid, filled: false })
    end for
    ' Where the remote is: -1 is Jump back in, else a shelf.
    m.at = -1
    m.resume = invalid
    m.loaded = false
    m.failed = false
    m.waiting = 0
    onMixes()
    m.top.ObserveField("focusedChild", "onFocus")
end sub

sub onActive()
    if not m.top.active then return
    hour = CreateObject("roDateTime")
    hour.ToLocalTime()
    h = hour.GetHours()
    greeting = "Good evening"
    if h >= 4 and h < 12 then greeting = "Good morning"
    if h >= 12 and h < 18 then greeting = "Good afternoon"
    m.greetingNode.text = greeting
    if not m.loaded then Reload()
end sub

sub onStale()
    m.loaded = false
    m.resume = invalid
    m.at = -1
    m.jumpNode.visible = false
    m.emptyNode.visible = true
    m.emptyNode.text = "Loading your music…"
    for each shelf in m.shelves
        shelf.filled = false
        shelf.group.visible = false
    end for
    onMixes()
end sub

' The profile's mixes, from the Encore server; none without one.
sub onMixes()
    if m.shelves = invalid then return
    shelf = m.shelves[0]
    mixes = m.top.mixes
    shelf.filled = mixes <> invalid and mixes.Count() > 0
    if shelf.filled then shelf.grid.items = mixes
    if not m.loaded then
        shelf.group.visible = false
        return
    end if
    held = shelf.grid.IsInFocusChain()
    Arrange()
    if held and not shelf.filled then
        shelf.grid.SetFocus(false)
        Go(-1)
    end if
end sub

sub Reload()
    m.loaded = true
    m.waiting = 4
    base = "/Items?" + Me() + "&Recursive=true"
    Ask(base + "&IncludeItemTypes=Audio&Filters=IsPlayed&SortBy=DatePlayed&SortOrder=Descending&Limit=1", "onResume")
    Ask(base + "&IncludeItemTypes=MusicAlbum&SortBy=DateCreated%2CSortName&SortOrder=Descending&Limit=18", "onShelf", "1")
    Ask(base + "&IncludeItemTypes=MusicAlbum&Filters=IsFavorite&SortBy=SortName&Limit=40", "onShelf", "2")
    Ask(base + "&IncludeItemTypes=Playlist&SortBy=SortName&Limit=40", "onShelf", "3")
end sub

sub onResume(event as Object)
    result = event.GetData()
    songs = TilesIn(result.data)
    if songs.Count() > 0 then
        m.resume = songs[0]
        m.jumpArtNode.uri = m.resume.art
        title = m.resume.album
        if title = "" then title = m.resume.title
        m.jumpTitleNode.text = title
        m.jumpByNode.text = m.resume.artist
        m.jumpNode.visible = true
    end if
    Arrived(result.ok)
end sub

sub onShelf(event as Object)
    result = event.GetData()
    shelf = m.shelves[Int(Val(result.tag))]
    tiles = TilesIn(result.data)
    shelf.filled = tiles.Count() > 0
    if shelf.filled then shelf.grid.items = tiles
    Arrived(result.ok)
end sub

sub Arrived(ok as Boolean)
    m.waiting = m.waiting - 1
    if not ok then m.failed = true
    Arrange()
    if m.waiting > 0 then return
    any = m.resume <> invalid
    for each shelf in m.shelves
        if shelf.filled then any = true
    end for
    m.emptyNode.visible = not any
    if not any then
        if m.failed = true then
            m.emptyNode.text = "The music server didn't answer. Check that it's running, then open Home again."
            m.loaded = false
        else
            m.emptyNode.text = "There's no music on this server yet."
        end if
    end if
    m.failed = false
    if m.top.IsInFocusChain() then onFocus()
end sub

' The shelves with something in them, stacked; the one in use near the top.
sub Arrange()
    any = false
    y = 0
    positions = []
    for each shelf in m.shelves
        shelf.group.visible = shelf.filled
        positions.Push(y)
        if shelf.filled then
            shelf.group.translation = [0, y]
            y = y + 390
            any = true
        end if
    end for
    if any then m.emptyNode.visible = false
    top = 184
    if m.resume <> invalid then top = 420
    shift = 0
    if m.at >= 0 then shift = positions[m.at]
    ' The shelf above the one in use, if any.
    above = -1
    if m.at >= 0 then above = Following(m.at, -1)
    if above >= 0 and above <> m.at then
        ' Deeper shelves take the whole screen.
        m.greetingNode.visible = false
        m.jumpNode.visible = false
        Glide([320, 90 - shift + positions[above]])
    else
        m.greetingNode.visible = true
        m.jumpNode.visible = m.resume <> invalid
        Glide([320, top])
    end if
end sub

' The shelves move to where they are wanted rather than jumping there.
sub Glide(wanted as Object)
    here = m.shelvesNode.translation
    m.glideNode.control = "stop"
    if m.waiting > 0 or (here[0] = wanted[0] and here[1] = wanted[1]) then
        m.shelvesNode.translation = wanted
        return
    end if
    m.glideStepNode.keyValue = [here, wanted]
    m.glideNode.control = "start"
end sub

sub onFocus()
    if not m.top.HasFocus() then
        m.jumpRingNode.visible = m.at = -1 and m.top.HasFocus()
        return
    end if
    Go(m.at)
end sub

' Puts the remote on Jump back in (-1) or a shelf, skipping what isn't there.
sub Go(want as Integer)
    if want = -1 and m.resume = invalid then want = Following(-1, 1)
    m.at = want
    Arrange()
    m.jumpRingNode.visible = m.at = -1 and m.resume <> invalid
    if m.at >= 0 then
        if m.shelves[m.at].filled then
            m.shelves[m.at].grid.SetFocus(true)
            return
        end if
    end if
    m.top.SetFocus(true)
end sub

function Following(from as Integer, direction as Integer) as Integer
    i = from + direction
    while i >= 0 and i < m.shelves.Count()
        if m.shelves[i].filled then return i
        i = i + direction
    end while
    if direction < 0 then return -1
    return from
end function

sub onGrid(event as Object)
    grid = event.GetRoSGNode()
    a = event.GetData()
    if a = "left" then
        m.top.action = "rail"
    else if a = "up" then
        want = Following(m.at, -1)
        if want = -1 and m.resume = invalid then return
        m.jumpRingNode.visible = false
        if want = -1 then
            m.at = -1
            grid.SetFocus(false)
            m.top.SetFocus(true)
            Arrange()
            m.jumpRingNode.visible = true
        else
            Go(want)
        end if
    else if a = "down" then
        Go(Following(m.at, 1))
    else if a = "chosen" or a = "menu" then
        m.top.chosen = grid.chosen
        if a = "chosen" then m.top.action = "open" else m.top.action = "menu"
    end if
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if key = "left" then
        m.top.action = "rail"
    else if key = "down" and m.at = -1 then
        want = Following(-1, 1)
        if want >= 0 then
            m.jumpRingNode.visible = false
            Go(want)
        end if
    else if key = "OK" and m.at = -1 and m.resume <> invalid then
        m.top.chosen = m.resume
        m.top.action = "resume"
    else
        return key = "up" or key = "right"
    end if
    return true
end function
