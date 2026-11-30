sub init()
    m.holder = m.top.FindNode("lines")
    m.pool = []
    m.list = []
    m.cursor = 0
    m.first = 0
    m.top.ObserveField("focusedChild", "Draw")
end sub

sub Build()
    wide = m.top.wide
    while m.pool.Count() < m.top.rows
        row = m.holder.CreateChild("Group")
        row.translation = [0, m.pool.Count() * 106]
        ground = row.CreateChild("Poster")
        ground.uri = "pkg:/images/ui/round_32.9.png"
        ground.width = wide : ground.height = 98
        title = Line(row, "SemiBold", 28, 12, wide - 200, "0xF1EEFAFF")
        by = Line(row, "Regular", 21, 56, wide - 200, "0xC3BED6FF")
        length = Line(row, "Regular", 22, 36, 120, "0xC3BED6FF")
        length.translation = [wide - 150, 36]
        length.horizAlign = "right"
        m.pool.Push({ group: row, ground: ground, title: title, by: by, length: length })
    end while
end sub

function Line(parent as Object, weight as String, size as Integer, y as Integer, wide as Integer, colour as String) as Object
    label = parent.CreateChild("Label")
    label.translation = [32, y]
    label.width = wide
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
    grown = m.list.Count() > 0 and items.Count() > m.list.Count()
    if grown then grown = items[0].id = m.list[0].id
    m.list = items
    if not grown then
        m.cursor = 0
        m.first = 0
    end if
    Build()
    Draw()
end sub

sub Draw()
    if m.pool.Count() = 0 then return
    shown = m.pool.Count()
    if m.cursor < m.first then m.first = m.cursor
    if m.cursor > m.first + shown - 1 then m.first = m.cursor - shown + 1
    focused = m.top.IsInFocusChain()
    for i = 0 to shown - 1
        row = m.pool[i]
        n = m.first + i
        row.group.visible = n < m.list.Count()
        if row.group.visible then
            song = m.list[n]
            row.title.text = song.title
            row.by.text = song.subtitle
            row.length.text = ""
            if song.DoesExist("ms") then
                if song.ms > 0 then row.length.text = Clock(song.ms / 1000)
            end if
            if focused and n = m.cursor then row.ground.blendColor = "0x463B78FF" else row.ground.blendColor = "0xECE9F516"
        end if
    end for
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    count = m.list.Count()
    if key = "up" then
        if m.cursor = 0 then
            m.top.action = "up"
            return true
        end if
        m.cursor = m.cursor - 1
    else if key = "down" then
        if m.cursor < count - 1 then m.cursor = m.cursor + 1
        if m.cursor >= count - 10 then m.top.action = "end"
    else if key = "left" then
        m.top.action = "left"
        return true
    else if key = "right" then
        return true
    else if key = "OK" or key = "options" then
        if m.cursor < count then
            m.top.index = m.cursor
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
