sub init()
    m.grid = m.top.FindNode("grid")
    m.tracks = m.top.FindNode("tracks")
    m.note = m.top.FindNode("note")
    holder = m.top.FindNode("tabs")
    m.names = ["Albums", "Artists", "Playlists", "Songs", "Favourites"]
    widths = [190, 190, 220, 180, 240]
    m.tabs = []
    x = 0
    for i = 0 to m.names.Count() - 1
        chip = holder.CreateChild("EncoreButton")
        chip.size = [widths[i], 72]
        chip.text = m.names[i]
        chip.translation = [x, 0]
        x = x + widths[i] + 24
        m.tabs.Push(chip)
    end for
    m.tab = 0
    m.shown = -1
    m.list = []
    m.more = false
    m.grid.ObserveField("action", "onGrid")
    m.tracks.ObserveField("action", "onTracks")
    m.top.ObserveField("focusedChild", "Paint")
    ' The remote is on the tabs or in the list.
    m.inList = false
end sub

sub onStale()
    m.shown = -1
    m.tab = 0
end sub

sub onActive()
    if m.top.active and m.shown <> m.tab then Load(m.tab)
end sub

function Query(which as Integer, from as Integer) as String
    base = "/Items?" + Me() + "&Recursive=true&Limit=96&StartIndex=" + from.ToStr()
    if which = 0 then return base + "&IncludeItemTypes=MusicAlbum&SortBy=SortName"
    if which = 1 then return "/Artists/AlbumArtists?" + Me() + "&SortBy=SortName&Limit=96&StartIndex=" + from.ToStr()
    if which = 2 then return base + "&IncludeItemTypes=Playlist&SortBy=SortName"
    if which = 3 then return base + "&IncludeItemTypes=Audio&SortBy=SortName"
    return base + "&IncludeItemTypes=MusicAlbum%2CAudio&Filters=IsFavorite&SortBy=SortName"
end function

sub Load(which as Integer)
    m.shown = which
    m.list = []
    m.more = false
    m.grid.items = []
    m.tracks.items = []
    m.grid.visible = which <> 3
    m.tracks.visible = which = 3
    m.note.text = "Loading…"
    m.loading = true
    Ask(Query(which, 0), "onList", which.ToStr())
    Paint()
end sub

sub onList(event as Object)
    result = event.GetData()
    if Val(result.tag) <> m.shown then return
    m.loading = false
    tiles = TilesIn(result.data)
    for each tile in tiles
        m.list.Push(tile)
    end for
    m.more = tiles.Count() = 96
    if m.shown = 3 then m.tracks.items = m.list else m.grid.items = m.list
    m.note.text = ""
    if m.list.Count() = 0 then
        if result.ok then m.note.text = "Nothing here yet." else m.note.text = "The music server didn't answer."
        if not result.ok then m.shown = -1
    end if
end sub

sub LoadMore()
    if not m.more or m.loading then return
    m.loading = true
    Ask(Query(m.shown, m.list.Count()), "onList", m.shown.ToStr())
end sub

sub Paint()
    mine = m.top.HasFocus()
    for i = 0 to m.tabs.Count() - 1
        if i = m.tab then m.tabs[i].kind = "primary" else m.tabs[i].kind = "plain"
        m.tabs[i].focused = mine and i = m.tab
    end for
end sub

sub EnterList()
    if m.list.Count() = 0 then return
    if m.shown = 3 then m.tracks.SetFocus(true) else m.grid.SetFocus(true)
    Paint()
end sub

sub onGrid()
    a = m.grid.action
    if a = "left" then
        m.top.action = "rail"
    else if a = "up" then
        m.grid.SetFocus(false)
        m.top.SetFocus(true)
        Paint()
    else if a = "end" then
        LoadMore()
    else if a = "chosen" or a = "menu" then
        m.top.chosen = m.grid.chosen
        if a = "chosen" then m.top.action = "open" else m.top.action = "menu"
    end if
end sub

sub onTracks()
    a = m.tracks.action
    if a = "left" then
        m.top.action = "rail"
    else if a = "up" then
        m.tracks.SetFocus(false)
        m.top.SetFocus(true)
        Paint()
    else if a = "end" then
        LoadMore()
    else if a = "chosen" then
        m.top.songs = m.list
        m.top.index = m.tracks.index
        m.top.action = "songs"
    else if a = "menu" then
        m.top.chosen = m.tracks.chosen
        m.top.action = "menu"
    end if
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if key = "left" then
        if m.tab = 0 then
            m.top.action = "rail"
        else
            m.tab = m.tab - 1
            Load(m.tab)
        end if
    else if key = "right" then
        if m.tab < m.tabs.Count() - 1 then
            m.tab = m.tab + 1
            Load(m.tab)
        end if
    else if key = "down" or key = "OK" then
        EnterList()
    else
        return key = "up"
    end if
    Paint()
    return true
end function
