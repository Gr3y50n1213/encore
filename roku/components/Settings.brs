sub init()
    holder = m.top.FindNode("lines")
    m.linesNode = holder
    m.typingNode = m.top.FindNode("typing")
    m.typedNode = m.top.FindNode("typed")
    m.keyboardNode = m.top.FindNode("keyboard")
    m.keyboardNode.ObserveField("text", "onTyped")
    m.keyboardNode.ObserveField("action", "onKeyboard")
    m.settings = [
        { key: "opens", name: "When Encore opens", about: "Show Home, or play what you had last", values: ["home", "playing"], words: ["Home", "Now Playing"] },
        { key: "sleepafter", name: "Sleep mode by itself", about: "While music plays and the remote is untouched", values: ["0", "2", "5", "15"], words: ["Off", "After 2 minutes", "After 5 minutes", "After 15 minutes"] },
        { key: "moving", name: "Moving background", about: "Turn off if the TV feels slow", values: ["on", "off"], words: ["On", "Off"] },
        { key: "quality", name: "Sound quality", about: "Smaller uses less of a slow network", values: ["original", "smaller"], words: ["Original", "Smaller"] },
        { key: "encore", name: "Listening history and mixes", about: "", values: [], words: [] },
        { key: "encoreaddress", name: "Type the Encore server's address", about: "For a server the search doesn't find", values: [], words: [] },
        { key: "signout", name: "Sign out", about: "", values: [], words: [] }
    ]
    m.pool = []
    for i = 0 to m.settings.Count() - 1
        row = holder.CreateChild("Group")
        ground = row.CreateChild("Poster")
        ground.uri = "pkg:/images/ui/round_32.9.png"
        ground.width = 1200 : ground.height = 114
        name = Line(row, "SemiBold", 30, 16, "0xF1EEFAFF")
        about = Line(row, "Regular", 22, 66, "0xC3BED6FF")
        value = Line(row, "SemiBold", 26, 40, "0xEBE3FFFF")
        value.translation = [760, 40]
        value.width = 400
        value.horizAlign = "right"
        if m.settings[i].key = "encore" then
            ' Room for what the server says, on two lines.
            name.translation = [40, 10]
            about.translation = [40, 48]
            about.lineSpacing = 0
            about.wrap = true
            about.maxLines = 2
        end if
        m.pool.Push({ row: row, ground: ground, name: name, about: about, value: value })
    end for
    m.cursor = 0
    m.top.ObserveField("focusedChild", "Draw")
end sub

function Line(parent as Object, weight as String, size as Integer, y as Integer, colour as String) as Object
    label = parent.CreateChild("Label")
    label.translation = [40, y]
    label.width = 700
    label.color = colour
    font = CreateObject("roSGNode", "Font")
    font.uri = "pkg:/fonts/Inter-" + weight + ".ttf"
    font.size = size
    label.font = font
    return label
end function

sub onActive()
    if m.top.active then
        m.cursor = 0
        if m.typingNode.visible then ShowRows()
        Draw()
    end if
end sub

sub onEncore()
    if m.pool = invalid then return
    ' Connected meanwhile: the remote doesn't stay on a row that has gone.
    if not Offered(m.cursor) then m.cursor = m.cursor - 1
    Draw()
end sub

' Whether a row is there: typing an address is offered only while no server is connected.
function Offered(i as Integer) as Boolean
    if m.settings[i].key <> "encoreaddress" then return true
    says = m.top.encore
    if says = invalid then return true
    if not says.DoesExist("linked") then return true
    return says.linked <> true
end function

' --- Typing the Encore server's address. ---

sub TypeAddress()
    says = m.top.encore
    suggest = ""
    if says <> invalid then
        if says.DoesExist("suggest") then suggest = says.suggest
    end if
    m.linesNode.visible = false
    m.typingNode.visible = true
    m.keyboardNode.text = suggest
    m.typedNode.text = suggest
    m.keyboardNode.SetFocus(true)
end sub

sub ShowRows()
    m.typingNode.visible = false
    m.linesNode.visible = true
    if m.keyboardNode.IsInFocusChain() then
        m.keyboardNode.SetFocus(false)
        m.top.SetFocus(true)
    end if
end sub

sub onTyped()
    m.typedNode.text = m.keyboardNode.text
end sub

sub onKeyboard()
    if m.keyboardNode.action <> "done" then return
    address = m.keyboardNode.text.Trim()
    if address = "" then return
    ' Back to the server's own row, which says what it finds there.
    m.cursor = m.cursor - 1
    ShowRows()
    Draw()
    m.top.address = address
    m.top.action = "encoreaddress"
end sub

function Chosen(setting as Object) as Integer
    now = Saved(setting.key, setting.values[0])
    for i = 0 to setting.values.Count() - 1
        if setting.values[i] = now then return i
    end for
    return 0
end function

sub Draw()
    focused = m.top.HasFocus()
    y = 0
    for i = 0 to m.settings.Count() - 1
        setting = m.settings[i]
        row = m.pool[i]
        row.row.visible = Offered(i)
        if row.row.visible then
            row.row.translation = [0, y]
            y = y + 122
        end if
        row.name.text = setting.name
        row.about.text = setting.about
        if setting.key = "signout" then
            row.about.text = "Signed in to " + Saved("servername", "your server") + " as " + Saved("username")
            row.value.text = ""
        else if setting.key = "encore" then
            says = m.top.encore
            if says <> invalid then
                if says.DoesExist("value") then
                    row.about.text = says.about
                    row.value.text = says.value
                end if
            end if
        else if setting.key = "encoreaddress" then
            row.value.text = ""
        else
            row.value.text = setting.words[Chosen(setting)]
        end if
        if focused and i = m.cursor then row.ground.blendColor = "0x463B78FF" else row.ground.blendColor = "0xECE9F516"
    end for
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if m.typingNode.visible then
        ' The keyboard has the arrows; what it passes on stays here.
        if key = "back" then
            ShowRows()
            Draw()
        end if
        return true
    end if
    if key = "left" then
        m.top.action = "rail"
        return true
    else if key = "up" then
        wanted = m.cursor - 1
        if wanted >= 0 then
            if not Offered(wanted) then wanted = wanted - 1
            m.cursor = wanted
        end if
    else if key = "down" then
        wanted = m.cursor + 1
        if wanted < m.settings.Count() then
            if not Offered(wanted) then wanted = wanted + 1
            m.cursor = wanted
        end if
    else if key = "OK" then
        setting = m.settings[m.cursor]
        if setting.key = "signout" then
            m.top.action = "signout"
            return true
        else if setting.key = "encore" then
            m.top.action = "encore"
            return true
        else if setting.key = "encoreaddress" then
            TypeAddress()
            return true
        end if
        at = (Chosen(setting) + 1) mod setting.values.Count()
        Keep(setting.key, setting.values[at])
        m.top.action = "changed"
    else
        return key = "right"
    end if
    Draw()
    return true
end function
