sub init()
    m.pages = ["home", "library", "search", "playing", "settings"]
    names = { home: "Home", library: "Library", search: "Search", playing: "Playing", settings: "Settings" }
    icons = { home: "home", library: "library", search: "search", playing: "note", settings: "settings" }
    holder = m.top.FindNode("items")
    m.grounds = []
    m.icons = []
    m.labels = []
    for i = 0 to m.pages.Count() - 1
        page = m.pages[i]
        item = holder.CreateChild("Group")
        item.translation = [0, i * 140]
        ground = item.CreateChild("Poster")
        ground.uri = "pkg:/images/ui/pill_72.9.png"
        ground.width = 170 : ground.height = 72
        icon = item.CreateChild("Poster")
        icon.uri = "pkg:/images/ui/" + icons[page] + ".png"
        icon.width = 40 : icon.height = 40
        icon.translation = [65, 16]
        label = item.CreateChild("Label")
        label.width = 170
        label.horizAlign = "center"
        label.translation = [0, 82]
        label.text = names[page]
        font = CreateObject("roSGNode", "Font")
        font.uri = "pkg:/fonts/Inter-SemiBold.ttf"
        font.size = 22
        label.font = font
        m.grounds.Push(ground)
        m.icons.Push(icon)
        m.labels.Push(label)
    end for
    m.cursor = 0
    m.top.ObserveField("focusedChild", "onFocus")
    Paint()
end sub

sub onFocus()
    ' Coming into the menu, the remote starts on the page shown.
    if m.top.HasFocus() then
        for i = 0 to m.pages.Count() - 1
            if m.pages[i] = m.top.current then m.cursor = i
        end for
    end if
    Paint()
end sub

sub Paint()
    focused = m.top.HasFocus()
    for i = 0 to m.pages.Count() - 1
        here = m.pages[i] = m.top.current
        ground = "0x00000000"
        ink = "0xC3BED6FF"
        if here then
            ground = "0x463B78FF"
            ink = "0xEBE3FFFF"
        end if
        if focused and i = m.cursor then
            ground = "0xC3B2FFFF"
            ink = "0x2A1A73FF"
        end if
        m.grounds[i].blendColor = ground
        m.grounds[i].visible = here or (focused and i = m.cursor)
        m.icons[i].blendColor = ink
        if focused and i = m.cursor then m.labels[i].color = "0xFFFFFFFF" else m.labels[i].color = "0xC3BED6FF"
    end for
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if key = "up" then
        if m.cursor > 0 then m.cursor = m.cursor - 1
    else if key = "down" then
        if m.cursor < m.pages.Count() - 1 then m.cursor = m.cursor + 1
    else if key = "OK" then
        m.top.action = m.pages[m.cursor]
        return true
    else if key = "right" then
        m.top.action = "right"
        return true
    else
        return false
    end if
    Paint()
    return true
end function
