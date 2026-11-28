sub init()
    m.labels = []
    for i = 0 to 4
        m.labels.Push(m.top.FindNode("l" + i.ToStr()))
    end for
    m.at = -2
end sub

sub onLines()
    m.at = -2
    onPosition()
end sub

sub onPosition()
    lines = m.top.lines
    if lines = invalid then return
    at = LineAt(lines, m.top.position)
    if at = m.at then return
    m.at = at
    for i = 0 to 4
        n = at - 2 + i
        ' A blank keeps the line being sung in the middle at the song's start and end.
        text = " "
        if n >= 0 and n < lines.Count() then text = Words(lines[n], "text")
        if text = "" then text = " "
        m.labels[i].text = text
    end for
end sub
