sub init()
    m.rows = m.top.FindNode("rows")
    m.shown = 7
    m.pool = []
    for i = 0 to m.shown - 1
        row = m.rows.CreateChild("Group")
        row.translation = [0, i * 112]
        ground = row.CreateChild("Poster")
        ground.uri = "pkg:/images/ui/round_32.9.png"
        ground.width = 660 : ground.height = 104
        title = Line(row, "SemiBold", 30, 28, 14, "0xF1EEFAFF")
        by = Line(row, "Regular", 22, 28, 60, "0xC3BED6FF")
        length = Line(row, "Regular", 22, 540, 38, "0xC3BED6FF")
        length.width = 92 : length.horizAlign = "right"
        m.pool.Push({ group: row, ground: ground, title: title, by: by, length: length })
    end for
    m.queue = []
    m.index = 0
    m.cursor = 0
    ' The song being moved or removed ("" : none).
    m.editing = ""
    m.top.ObserveField("visible", "onShown")
end sub

' Opened afresh: on the song playing.
sub onShown()
    m.editing = ""
    m.cursor = m.index
    Draw()
end sub

function Line(parent as Object, weight as String, size as Integer, x as Integer, y as Integer, colour as String) as Object
    label = parent.CreateChild("Label")
    label.translation = [x, y]
    label.width = 500
    label.color = colour
    font = CreateObject("roSGNode", "Font")
    font.uri = "pkg:/fonts/Inter-" + weight + ".ttf"
    font.size = size
    label.font = font
    return label
end function

sub onInfo()
    info = m.top.info
    m.queue = []
    m.index = 0
    if info <> invalid then
        if info.DoesExist("queue") and GetInterface(info.queue, "ifArray") <> invalid then m.queue = info.queue
        if info.DoesExist("index") then m.index = info.index
    end if
    if not m.top.visible then
        m.cursor = m.index
    else if m.editing <> "" then
        ' The song being moved is followed to where it went.
        found = false
        for i = 0 to m.queue.Count() - 1
            if Words(m.queue[i], "id") = m.editing then
                m.cursor = i
                found = true
            end if
        end for
        if not found then m.editing = ""
    end if
    if m.cursor > m.queue.Count() - 1 then m.cursor = m.queue.Count() - 1
    if m.cursor < 0 then m.cursor = 0
    Draw()
end sub

sub Draw()
    first = m.cursor - 2
    if first > m.queue.Count() - m.shown then first = m.queue.Count() - m.shown
    if first < 0 then first = 0
    m.first = first
    for i = 0 to m.shown - 1
        row = m.pool[i]
        n = first + i
        row.group.visible = n < m.queue.Count()
        if row.group.visible then
            song = m.queue[n]
            row.title.text = Words(song, "title")
            by = Words(song, "artist")
            if song.DoesExist("auto") then
                if song.auto = true then
                    if song.suggested = true then by = "Suggested · " + by else by = "Autoplay · " + by
                end if
            end if
            if n = m.index then by = "Playing now"
            if m.editing <> "" and n = m.cursor then by = "Up, down: move · Left: remove · OK: done"
            row.by.text = by
            row.length.text = ""
            if song.DoesExist("ms") and song.ms > 0 then row.length.text = Clock(song.ms / 1000)
            colour = "0xECE9F516"
            if n = m.cursor then colour = "0x463B78FF"
            if n = m.cursor and m.editing <> "" then colour = "0x6A54B4FF"
            row.ground.blendColor = colour
        end if
    end for
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if m.editing <> "" then return Edit(key)
    if key = "up" then
        if m.cursor > 0 then m.cursor = m.cursor - 1
    else if key = "down" then
        if m.cursor < m.queue.Count() - 1 then m.cursor = m.cursor + 1
    else if key = "OK" then
        if m.cursor < m.queue.Count() then
            song = m.queue[m.cursor]
            if song.DoesExist("id") then m.top.action = "jump/" + song.id.ToStr()
        end if
        return true
    else if key = "options" then
        ' Only a song still to come can be moved or removed.
        if m.cursor > m.index and m.cursor < m.queue.Count() then m.editing = Words(m.queue[m.cursor], "id")
    else if key = "back" or key = "left" then
        m.top.action = "close"
        return true
    else
        return key = "right"
    end if
    Draw()
    return true
end function

function Edit(key as String) as Boolean
    id = m.editing
    if key = "up" then
        if m.cursor > m.index + 1 then
            m.cursor = m.cursor - 1
            m.top.action = "move/" + id + "/up"
        end if
    else if key = "down" then
        if m.cursor < m.queue.Count() - 1 then
            m.cursor = m.cursor + 1
            m.top.action = "move/" + id + "/down"
        end if
    else if key = "left" then
        m.editing = ""
        m.top.action = "remove/" + id
    else if key = "OK" or key = "options" or key = "back" then
        m.editing = ""
    else
        return key = "right"
    end if
    Draw()
    return true
end function
