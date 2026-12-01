sub init()
    for each id in ["quarters", "cover", "title", "by", "play", "shuffle", "tracks", "albums", "note"]
        m[id + "Node"] = m.top.FindNode(id)
    end for
    m.tracksNode.ObserveField("action", "onTracks")
    m.albumsNode.ObserveField("action", "onAlbums")
    m.top.ObserveField("focusedChild", "onFocus")
    m.list = []
    m.column = "play"
    m.request = 0
end sub

sub onItem()
    item = m.top.item
    ' The remote leaves the list that is about to change.
    if m.tracksNode.IsInFocusChain() or m.albumsNode.IsInFocusChain() then
        m.tracksNode.SetFocus(false)
        m.albumsNode.SetFocus(false)
        m.top.SetFocus(true)
    end if
    ' A playlist's cover comes from its songs, once they're here.
    m.quartersNode.visible = false
    if item.kind = "playlist" or item.kind = "mix" then m.coverNode.uri = "" else m.coverNode.uri = item.art
    m.titleNode.text = item.title
    m.byNode.text = item.subtitle
    m.list = []
    m.tracksNode.items = []
    m.albumsNode.items = []
    artist = item.kind = "artist"
    m.tracksNode.visible = not artist
    m.albumsNode.visible = artist
    m.playNode.visible = not artist
    m.shuffleNode.visible = not artist
    m.noteNode.text = "Loading…"
    m.column = "play"
    m.request = m.request + 1
    if artist then
        path = "/Items?" + Me() + "&Recursive=true&IncludeItemTypes=MusicAlbum&AlbumArtistIds=" + item.id + "&SortBy=ProductionYear%2CSortName"
    else if item.kind = "mix" then
        path = "/Items?" + Me() + "&Ids=" + item.songIds.Join(",")
    else if item.kind = "playlist" then
        path = "/Playlists/" + item.id + "/Items?" + Me()
    else
        path = "/Items?" + Me() + "&ParentId=" + item.id + "&SortBy=ParentIndexNumber%2CIndexNumber%2CSortName"
    end if
    Ask(path, "onList", m.request.ToStr())
    Paint()
end sub

sub onList(event as Object)
    result = event.GetData()
    if Val(result.tag) <> m.request then return
    m.list = TilesIn(result.data)
    if m.top.item.kind = "mix" then m.list = InOrder(m.list, m.top.item.songIds)
    m.noteNode.text = ""
    if m.list.Count() = 0 then
        if result.ok then m.noteNode.text = "Nothing here yet." else m.noteNode.text = "The music server didn't answer."
        return
    end if
    if m.top.item.kind = "artist" then
        for each album in m.list
            album.subtitle = album.year
        end for
        m.albumsNode.items = m.list
        if m.top.IsInFocusChain() then m.albumsNode.SetFocus(true)
    else
        if m.top.item.kind = "playlist" or m.top.item.kind = "mix" then
            if m.top.item.kind = "mix" then covers = MixCovers(m.list) else covers = CoversOf(m.list)
            if covers.Count() = 4 then
                for q = 0 to 3
                    m.top.FindNode("q" + q.ToStr()).uri = covers[q]
                end for
                m.quartersNode.visible = true
            else if covers.Count() > 0 then
                m.coverNode.uri = covers[0]
            end if
        end if
        m.tracksNode.items = m.list
        seconds = 0
        for each song in m.list
            seconds = seconds + song.ms \ 1000
        end for
        count = m.list.Count().ToStr() + " songs"
        if m.list.Count() = 1 then count = "1 song"
        about = count + " · " + (seconds \ 60).ToStr() + " min"
        if m.top.item.subtitle <> "" and m.top.item.kind = "album" then about = m.top.item.subtitle + " · " + about
        m.byNode.text = about
    end if
end sub

' A mix's songs in the mix's order (the server lists them in its own).
function InOrder(songs as Object, ids as Object) as Object
    byId = {}
    for each song in songs
        byId[song.id] = song
    end for
    ordered = []
    for each id in ids
        if byId.DoesExist(id) then ordered.Push(byId[id])
    end for
    return ordered
end function

sub onFocus()
    ' The page may take the focus before it has been told what to show.
    if m.top.HasFocus() and Field(m.top.item, "kind") = "artist" then
        if m.list.Count() > 0 then m.albumsNode.SetFocus(true)
    end if
    Paint()
end sub

sub Paint()
    mine = m.top.HasFocus()
    m.playNode.focused = mine and m.column = "play"
    m.shuffleNode.focused = mine and m.column = "shuffle"
end sub

sub onTracks()
    a = m.tracksNode.action
    if a = "left" then
        m.tracksNode.SetFocus(false)
        m.top.SetFocus(true)
        Paint()
    else if a = "chosen" then
        m.top.songs = m.list
        m.top.index = m.tracksNode.index
        m.top.action = "songs"
    else if a = "menu" then
        m.top.chosen = m.tracksNode.chosen
        m.top.action = "menu"
    end if
end sub

sub onAlbums()
    a = m.albumsNode.action
    if a = "chosen" or a = "menu" then
        m.top.chosen = m.albumsNode.chosen
        if a = "chosen" then m.top.action = "open" else m.top.action = "menu"
    end if
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if m.top.item = invalid then return false
    if key = "left" then
        m.column = "play"
    else if key = "right" then
        if m.column = "play" then
            m.column = "shuffle"
        else if m.list.Count() > 0 then
            m.tracksNode.SetFocus(true)
        end if
    else if key = "up" then
        if m.list.Count() > 0 then m.tracksNode.SetFocus(true)
    else if key = "OK" then
        if m.list.Count() > 0 then
            m.top.songs = m.list
            m.top.index = 0
            if m.column = "play" then m.top.action = "songs" else m.top.action = "shuffle"
        end if
    else
        return false
    end if
    Paint()
    return true
end function
