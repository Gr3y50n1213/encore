sub init()
    m.holder = m.top.FindNode("keys")
    m.cursor = 0
    m.top.ObserveField("focusedChild", "Paint")
    onMode()
end sub

sub onMode()
    ' An address has more keys and a wider card: ten to a row.
    m.columns = 6
    if m.top.mode = "address" then
        m.columns = 10
        keys = "1234567890.:/-abcdefghijklmnopqrstuvwxyz".Split("")
    else
        keys = "abcdefghijklmnopqrstuvwxyz1234567890".Split("")
    end if
    keys.Push("space")
    keys.Push("delete")
    keys.Push("done")
    m.keys = keys
    m.holder.RemoveChildrenIndex(m.holder.GetChildCount(), 0)
    m.grounds = []
    m.labels = []
    for i = 0 to keys.Count() - 1
        key = m.holder.CreateChild("Group")
        key.translation = [(i mod m.columns) * 84, (i \ m.columns) * 76]
        ground = key.CreateChild("Poster")
        ground.uri = "pkg:/images/ui/round_32.9.png"
        ground.width = 76 : ground.height = 68
        label = key.CreateChild("Label")
        label.width = 76 : label.height = 68
        label.horizAlign = "center" : label.vertAlign = "center"
        font = CreateObject("roSGNode", "Font")
        font.uri = "pkg:/fonts/Inter-SemiBold.ttf"
        shown = keys[i]
        font.size = 30
        if Len(shown) > 1 then
            font.size = 18
            if shown = "delete" then shown = "del"
        end if
        label.font = font
        label.text = shown
        m.grounds.Push(ground)
        m.labels.Push(label)
    end for
    m.cursor = 0
    Paint()
end sub

sub Paint()
    focused = m.top.IsInFocusChain()
    for i = 0 to m.keys.Count() - 1
        if focused and i = m.cursor then
            m.grounds[i].blendColor = "0xC3B2FFFF"
            m.labels[i].color = "0x2A1A73FF"
        else
            m.grounds[i].blendColor = "0xECE9F520"
            m.labels[i].color = "0xF1EEFAFF"
        end if
    end for
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    count = m.keys.Count()
    if key = "left" then
        if m.cursor mod m.columns = 0 then
            m.top.action = "left"
            return true
        end if
        m.cursor = m.cursor - 1
    else if key = "right" then
        if m.cursor mod m.columns = m.columns - 1 or m.cursor = count - 1 then
            m.top.action = "right"
            return true
        end if
        m.cursor = m.cursor + 1
    else if key = "up" then
        if m.cursor >= m.columns then m.cursor = m.cursor - m.columns
    else if key = "down" then
        if m.cursor + m.columns < count then
            m.cursor = m.cursor + m.columns
        else
            m.cursor = count - 1
        end if
    else if key = "OK" then
        chosen = m.keys[m.cursor]
        if chosen = "done" then
            m.top.action = "done"
        else if chosen = "delete" then
            if Len(m.top.text) > 0 then m.top.text = Left(m.top.text, Len(m.top.text) - 1)
        else if chosen = "space" then
            m.top.text = m.top.text + " "
        else
            m.top.text = m.top.text + chosen
        end if
    else if key = "replay" then
        if Len(m.top.text) > 0 then m.top.text = Left(m.top.text, Len(m.top.text) - 1)
    else
        return false
    end if
    Paint()
    return true
end function
