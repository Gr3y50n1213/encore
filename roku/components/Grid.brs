sub init()
    m.holder = m.top.FindNode("tiles")
    m.pool = []
    m.list = []
    m.cursor = 0
    m.first = 0
    m.size = 224
    ' Playlists' covers, once worked out.
    m.covers = {}
    m.top.ObserveField("focusedChild", "Draw")
end sub

sub Build()
    count = m.top.columns * m.top.rows
    while m.pool.Count() < count
        i = m.pool.Count()
        tile = m.holder.CreateChild("Group")
        tile.translation = [(i mod m.top.columns) * (m.size + 28), (i \ m.top.columns) * (m.size + 100)]
        ground = tile.CreateChild("Rectangle")
        ground.width = m.size : ground.height = m.size
        ground.color = "0x2A2738FF"
        note = tile.CreateChild("Poster")
        note.uri = "pkg:/images/ui/note.png"
        note.blendColor = "0x6C6590FF"
        note.width = 96 : note.height = 96
        note.translation = [(m.size - 96) / 2, (m.size - 96) / 2]
        art = tile.CreateChild("Poster")
        art.width = m.size : art.height = m.size
        art.loadWidth = m.size : art.loadHeight = m.size
        art.loadDisplayMode = "scaleToZoom"
        ' A playlist of four albums or more: their covers in quarters.
        quarters = []
        half = m.size / 2
        for q = 0 to 3
            quarter = tile.CreateChild("Poster")
            quarter.translation = [(q mod 2) * half, (q \ 2) * half]
            quarter.width = half : quarter.height = half
            quarter.loadWidth = half : quarter.loadHeight = half
            quarter.loadDisplayMode = "scaleToZoom"
            quarter.visible = false
            quarters.Push(quarter)
        end for
        ' Round corners: the ground's colour (MainScene's browsing ground) over them.
        corners = tile.CreateChild("Poster")
        corners.uri = "pkg:/images/ui/corners_224.png"
        corners.width = m.size : corners.height = m.size
        corners.blendColor = "0x14111CFF"
        ' Above the corners, so they don't bite into it.
        ring = tile.CreateChild("Poster")
        ring.uri = "pkg:/images/ui/ring_tile.9.png"
        ring.translation = [-9, -9]
        ring.width = m.size + 18 : ring.height = m.size + 18
        title = Line(tile, "SemiBold", 24, m.size + 14, "0xF1EEFAFF")
        by = Line(tile, "Regular", 20, m.size + 48, "0xC3BED6FF")
        m.pool.Push({ group: tile, ring: ring, art: art, quarters: quarters, title: title, by: by })
    end while
end sub

function Line(parent as Object, weight as String, size as Integer, y as Integer, colour as String) as Object
    label = parent.CreateChild("Label")
    label.translation = [0, y]
    label.width = m.size
    label.color = colour
    font = CreateObject("roSGNode", "Font")
    font.uri = "pkg:/fonts/Inter-" + weight + ".ttf"
    font.size = size
    label.font = font
    return label
end function

sub onItems()
    items = m.top.items
    if items = invalid then items = []
    ' More of the same list arriving keeps the remote where it is.
    grown = m.list.Count() > 0 and items.Count() > m.list.Count()
    if grown then grown = items[0].id = m.list[0].id
    m.list = items
    if not grown then
        m.cursor = 0
        m.first = 0
    end if
    Build()
    Draw()
    AskForCovers()
end sub

sub AskForCovers()
    wanted = []
    for each item in m.list
        if item.kind = "playlist" then
            if not m.covers.DoesExist(item.id) then wanted.Push(item.id)
        end if
    end for
    if wanted.Count() = 0 then return
    m.finding = CreateObject("roSGNode", "Mosaics")
    m.finding.ids = wanted
    m.finding.ObserveField("found", "onCovers")
    m.finding.control = "RUN"
end sub

sub onCovers(event as Object)
    found = event.GetData()
    m.covers[found.id] = found.covers
    Draw()
end sub

' One picture, or four in quarters; a playlist shows its note until its covers are known.
sub Picture(tile as Object, item as Object)
    covers = []
    if item.kind = "playlist" then
        if m.covers.DoesExist(item.id) then covers = m.covers[item.id]
    else
        covers = [item.art]
    end if
    whole = ""
    if covers.Count() > 0 and covers.Count() < 4 then whole = covers[0]
    if tile.art.uri <> whole then tile.art.uri = whole
    for q = 0 to 3
        quarter = tile.quarters[q]
        quarter.visible = covers.Count() = 4
        if covers.Count() = 4 then
            if quarter.uri <> covers[q] then quarter.uri = covers[q]
        end if
    end for
end sub

sub Draw()
    columns = m.top.columns
    rows = m.top.rows
    if m.pool.Count() = 0 then return
    if rows = 1 then
        ' Sideways: keep one tile of context before the cursor.
        if m.cursor < m.first + 1 then m.first = m.cursor - 1
        if m.cursor > m.first + columns - 2 then m.first = m.cursor - columns + 2
        if m.first > m.list.Count() - columns then m.first = m.list.Count() - columns
        if m.first < 0 then m.first = 0
    else
        row = m.cursor \ columns
        top = m.first \ columns
        if row < top then top = row
        if row > top + rows - 1 then top = row - rows + 1
        m.first = top * columns
    end if
    focused = m.top.IsInFocusChain()
    for i = 0 to m.pool.Count() - 1
        tile = m.pool[i]
        n = m.first + i
        tile.group.visible = n < m.list.Count() and i < columns * rows
        if tile.group.visible then
            item = m.list[n]
            tile.title.text = item.title
            tile.by.text = item.subtitle
            Picture(tile, item)
            tile.ring.visible = focused and n = m.cursor
        end if
    end for
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    columns = m.top.columns
    count = m.list.Count()
    column = m.cursor
    if m.top.rows > 1 then column = m.cursor mod columns
    if key = "left" then
        if column = 0 or count = 0 then
            m.top.action = "left"
            return true
        end if
        m.cursor = m.cursor - 1
    else if key = "right" then
        if m.top.rows > 1 and column = columns - 1 then return true
        if m.cursor < count - 1 then m.cursor = m.cursor + 1
    else if key = "up" then
        if m.top.rows = 1 or m.cursor < columns then
            m.top.action = "up"
            return true
        end if
        m.cursor = m.cursor - columns
    else if key = "down" then
        if m.top.rows = 1 then
            m.top.action = "down"
            return true
        end if
        if m.cursor + columns < count then
            m.cursor = m.cursor + columns
        else if m.cursor \ columns < (count - 1) \ columns then
            m.cursor = count - 1
        end if
        if m.cursor >= count - columns * 2 then m.top.action = "end"
    else if key = "OK" or key = "options" then
        if m.cursor < count then
            m.top.chosen = m.list[m.cursor]
            if key = "OK" then m.top.action = "chosen" else m.top.action = "menu"
        end if
        return true
    else
        return false
    end if
    Draw()
    return true
end function
