sub init()
    m.clipNode = m.top.FindNode("clip")
    m.labelNode = m.top.FindNode("label")
    m.glideNode = m.top.FindNode("glide")
    m.stepNode = m.top.FindNode("step")
    ' How far the name reaches past its room.
    m.over = 0
end sub

sub onFont()
    if m.top.fontUri = "" then return
    font = CreateObject("roSGNode", "Font")
    font.uri = m.top.fontUri
    font.size = m.top.fontSize
    m.labelNode.font = font
    onChanged()
end sub

' Measures the name and sets it in place, at its start.
sub onChanged()
    m.glideNode.control = "stop"
    m.over = 0
    m.labelNode.translation = [0, 0]
    ' With no width of its own, a label is as wide as its words.
    m.labelNode.horizAlign = "left"
    m.labelNode.width = 0
    m.labelNode.text = m.top.text
    room = m.top.boxWidth
    if room <= 0 then return
    wide = m.labelNode.BoundingRect().width
    if wide <= room then
        m.clipNode.clippingRect = [0, 0, 0, 0]
        m.labelNode.width = room
        m.labelNode.horizAlign = m.top.horizAlign
        return
    end if
    m.over = Int(wide - room + 1)
    m.clipNode.clippingRect = [0, 0, room, Int(m.top.fontSize * 1.6)]
    ' Two seconds still, to the end at 60 px a second, two seconds still, and back.
    seconds = m.over / 60
    if seconds < 1 then seconds = 1
    whole = 4 + 2 * seconds
    m.stepNode.key = [0.0, 2 / whole, (2 + seconds) / whole, (4 + seconds) / whole, 1.0]
    m.stepNode.keyValue = [[0, 0], [0, 0], [-m.over, 0], [-m.over, 0], [0, 0]]
    m.glideNode.duration = whole
    onActive()
end sub

sub onActive()
    if m.over > 0 and m.top.active then
        if m.glideNode.state <> "running" then m.glideNode.control = "start"
    else
        m.glideNode.control = "stop"
        m.labelNode.translation = [0, 0]
    end if
end sub
