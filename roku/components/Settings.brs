sub init()
    holder = m.top.FindNode("lines")
    m.settings = [
        { key: "opens", name: "When Encore opens", about: "Show Home, or play what you had last", values: ["home", "playing"], words: ["Home", "Now Playing"] },
        { key: "sleepafter", name: "Sleep mode by itself", about: "While music plays and the remote is untouched", values: ["0", "2", "5", "15"], words: ["Off", "After 2 minutes", "After 5 minutes", "After 15 minutes"] },
        { key: "moving", name: "Moving background", about: "Turn off if the TV feels slow", values: ["on", "off"], words: ["On", "Off"] },
        { key: "quality", name: "Sound quality", about: "Smaller uses less of a slow network", values: ["original", "smaller"], words: ["Original", "Smaller"] },
        { key: "encore", name: "Listening history and mixes", about: "", values: [], words: [] },
        { key: "signout", name: "Sign out", about: "", values: [], words: [] }
    ]
    m.pool = []
    for i = 0 to m.settings.Count() - 1
        row = holder.CreateChild("Group")
        row.translation = [0, i * 132]
        ground = row.CreateChild("Poster")
        ground.uri = "pkg:/images/ui/round_32.9.png"
        ground.width = 1200 : ground.height = 120
        name = Line(row, "SemiBold", 30, 20, "0xF1EEFAFF")
        about = Line(row, "Regular", 22, 70, "0xC3BED6FF")
        value = Line(row, "SemiBold", 26, 44, "0xEBE3FFFF")
        value.translation = [760, 44]
        value.width = 400
        value.horizAlign = "right"
        if m.settings[i].key = "encore" then
            ' Room for what the server says, on two lines.
            about.translation = [40, 58]
            about.wrap = true
            about.maxLines = 2
        end if
        m.pool.Push({ ground: ground, name: name, about: about, value: value })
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
        Draw()
    end if
end sub

sub onEncore()
    if m.pool <> invalid then Draw()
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
    for i = 0 to m.settings.Count() - 1
        setting = m.settings[i]
        row = m.pool[i]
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
        else
            row.value.text = setting.words[Chosen(setting)]
        end if
        if focused and i = m.cursor then row.ground.blendColor = "0x463B78FF" else row.ground.blendColor = "0xECE9F516"
    end for
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if key = "left" then
        m.top.action = "rail"
        return true
    else if key = "up" then
        if m.cursor > 0 then m.cursor = m.cursor - 1
    else if key = "down" then
        if m.cursor < m.settings.Count() - 1 then m.cursor = m.cursor + 1
    else if key = "OK" then
        setting = m.settings[m.cursor]
        if setting.key = "signout" then
            m.top.action = "signout"
            return true
        else if setting.key = "encore" then
            m.top.action = "encore"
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
