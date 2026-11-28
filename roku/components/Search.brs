sub init()
    for each id in ["typed", "keyboard", "results", "note", "pause"]
        m[id + "Node"] = m.top.FindNode(id)
    end for
    m.keyboardNode.ObserveField("text", "onTyped")
    m.keyboardNode.ObserveField("action", "onKeyboard")
    m.resultsNode.ObserveField("action", "onResults")
    m.pauseNode.ObserveField("fire", "onPause")
    m.top.ObserveField("focusedChild", "onFocus")
    m.list = []
    m.request = 0
    m.inResults = false
end sub

sub onActive()
    if m.top.active then m.inResults = false
end sub

sub onFocus()
    if not m.top.HasFocus() then return
    if m.inResults and m.list.Count() > 0 then m.resultsNode.SetFocus(true) else m.keyboardNode.SetFocus(true)
end sub

sub onTyped()
    text = m.keyboardNode.text
    if text = "" then
        m.typedNode.text = "Search your music"
        m.typedNode.color = "0xC3BED6FF"
    else
        m.typedNode.text = text
        m.typedNode.color = "0xF6F3FDFF"
    end if
    m.pauseNode.control = "stop"
    m.pauseNode.control = "start"
end sub

sub onPause()
    text = m.keyboardNode.text.Trim()
    m.request = m.request + 1
    if text = "" then
        m.list = []
        m.resultsNode.items = []
        m.noteNode.text = ""
        return
    end if
    path = "/Items?" + Me() + "&Recursive=true&IncludeItemTypes=MusicArtist%2CMusicAlbum%2CAudio&Limit=40&SearchTerm=" + Escaped(text)
    Ask(path, "onFound", m.request.ToStr())
end sub

sub onFound(event as Object)
    result = event.GetData()
    if Val(result.tag) <> m.request then return
    found = TilesIn(result.data)
    kinds = { song: "Song", album: "Album", artist: "Artist", playlist: "Playlist" }
    for each item in found
        if item.kind <> "artist" and item.subtitle <> "" then
            item.subtitle = kinds[item.kind] + " · " + item.subtitle
        else
            item.subtitle = kinds[item.kind]
        end if
    end for
    m.list = found
    m.resultsNode.items = found
    m.noteNode.text = ""
    if found.Count() = 0 then
        if result.ok then m.noteNode.text = "Nothing matches." else m.noteNode.text = "The music server didn't answer."
    end if
end sub

sub onKeyboard()
    a = m.keyboardNode.action
    if a = "left" then
        m.top.action = "rail"
    else if (a = "right" or a = "done") and m.list.Count() > 0 then
        m.inResults = true
        m.resultsNode.SetFocus(true)
    end if
end sub

sub onResults()
    a = m.resultsNode.action
    if a = "left" then
        m.inResults = false
        m.keyboardNode.SetFocus(true)
        return
    end if
    if a <> "chosen" and a <> "menu" then return
    item = m.resultsNode.chosen
    m.top.chosen = item
    if a = "menu" then
        m.top.action = "menu"
    else if item.kind = "song" then
        m.top.songs = [item]
        m.top.index = 0
        m.top.action = "songs"
    else
        m.top.action = "open"
    end if
end sub
