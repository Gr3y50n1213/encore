sub init()
    onShape()
end sub

sub onShape()
    w = m.top.size[0]
    h = m.top.size[1]
    colours = {
        plain: ["0xECE9F522", "0xF1EEFAFF"],
        primary: ["0xC3B2FFFF", "0x2A1A73FF"],
        tonal: ["0x463B78FF", "0xEBE3FFFF"],
        dim: ["0x1A1916FF", "0x77716700"],
    }
    pair = colours.plain
    if colours.DoesExist(m.top.kind) then pair = colours[m.top.kind]
    ink = pair[1]
    if m.top.kind = "dim" then ink = "0x777167FF"

    ground = m.top.FindNode("ground")
    ring = m.top.FindNode("ring")
    if w = h then
        ground.uri = "pkg:/images/ui/circle.png"
        ring.uri = "pkg:/images/ui/ring_circle.png"
    else if h > 90 then
        ground.uri = "pkg:/images/ui/pill_112.9.png"
        ring.uri = "pkg:/images/ui/ring_132.9.png"
    else
        ground.uri = "pkg:/images/ui/pill_72.9.png"
        ring.uri = "pkg:/images/ui/ring_92.9.png"
    end if
    ground.blendColor = pair[0]
    ground.width = w
    ground.height = h
    if m.top.kind = "dim" then ring.blendColor = "0x8F887CFF" else ring.blendColor = "0xFFFFFFFF"
    ring.translation = [-10, -10]
    ring.width = w + 20
    ring.height = h + 20

    icon = m.top.FindNode("icon")
    label = m.top.FindNode("label")
    label.text = m.top.text
    label.color = ink
    iconSize = Int(h * 0.48)
    if h > 90 then iconSize = 56
    icon.visible = m.top.icon <> ""
    if m.top.icon <> "" then icon.uri = "pkg:/images/ui/" + m.top.icon + ".png"
    icon.blendColor = ink
    if m.top.text = "" then
        icon.width = iconSize
        icon.height = iconSize
        icon.translation = [(w - iconSize) / 2, (h - iconSize) / 2]
    else
        icon.width = 36
        icon.height = 36
        icon.translation = [28, (h - 36) / 2]
        x = 28
        if m.top.icon <> "" then x = 76
        label.translation = [x, 0]
        label.width = w - x - 16
        label.height = h
    end if
end sub

sub onFocused()
    m.top.FindNode("ring").visible = m.top.focused
end sub
