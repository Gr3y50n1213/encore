sub init()
    holder = m.top.FindNode("lines")
    m.pool = []
    for i = 0 to 6
        row = holder.CreateChild("Group")
        row.translation = [0, i * 96]
        ground = row.CreateChild("Poster")
        ground.uri = "pkg:/images/ui/round_32.9.png"
        ground.width = 660 : ground.height = 88
        label = row.CreateChild("Label")
        label.translation = [32, 0]
        label.width = 600 : label.height = 88
        label.vertAlign = "center"
        label.color = "0xF1EEFAFF"
        font = CreateObject("roSGNode", "Font")
        font.uri = "pkg:/fonts/Inter-SemiBold.ttf"
        font.size = 28
        label.font = font
        m.pool.Push({ group: row, ground: ground, label: label })
    end for
    m.choices = []
    m.cursor = 0
end sub

sub onItem()
    item = m.top.item
    m.top.FindNode("title").text = item.title
    m.top.FindNode("by").text = item.subtitle
    favourite = "Add to favourites"
    if item.favourite = true then favourite = "Remove from favourites"
    if item.kind = "song" then
        m.choices = [["playnext", "Play next"], ["queue", "Add to queue"], ["favourite", favourite]]
        if item.albumId <> "" then m.choices.Push(["album", "Go to album"])
        m.choices.Push(["mix", "Play similar songs"])
    else if item.kind = "artist" then
        m.choices = [["artist", "Open"], ["mix", "Play similar songs"], ["favourite", favourite]]
    else
        m.choices = [["play", "Play"], ["shuffle", "Shuffle"], ["playnext", "Play next"], ["queue", "Add to queue"], ["favourite", favourite]]
    end if
    m.cursor = 0
    Draw()
end sub

sub Draw()
    for i = 0 to m.pool.Count() - 1
        row = m.pool[i]
        row.group.visible = i < m.choices.Count()
        if row.group.visible then
            row.label.text = m.choices[i][1]
            if i = m.cursor then row.ground.blendColor = "0x463B78FF" else row.ground.blendColor = "0xECE9F516"
        end if
    end for
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if key = "up" then
        if m.cursor > 0 then m.cursor = m.cursor - 1
    else if key = "down" then
        if m.cursor < m.choices.Count() - 1 then m.cursor = m.cursor + 1
    else if key = "OK" then
        m.top.action = m.choices[m.cursor][0]
        return true
    else if key = "back" or key = "left" or key = "options" then
        m.top.action = "close"
        return true
    else
        return key = "right"
    end if
    Draw()
    return true
end function
