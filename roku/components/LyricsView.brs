' One label per line, made when the song's lyrics arrive; a line change animates only the
' few that can be seen.

sub init()
    m.column = m.top.FindNode("column")
    m.glide = m.top.FindNode("glide")
    m.labels = []
    m.heights = []
    m.at = -2
end sub

function Style() as Object
    if m.top.look = "sleep" then
        ' Size of the line being sung; the others are drawn smaller.
        return { wide: 1540, size: 92, small: 0.58, gap: 46, centred: true, colour: "0x989286FF", past: [0.30, 0.0], coming: [0.46, 0.0] }
    end if
    return { wide: 1030, size: 54, small: 0.88, gap: 34, centred: false, colour: "0xFFFFFFFF", past: [0.34, 0.24], coming: [0.50, 0.28] }
end function

sub onLines()
    m.glide.control = "stop"
    m.column.RemoveChildrenIndex(m.column.GetChildCount(), 0)
    m.labels = []
    m.heights = []
    m.at = -2
    lines = m.top.lines
    if lines = invalid then return
    s = Style()
    font = CreateObject("roSGNode", "Font")
    font.uri = "pkg:/fonts/Inter-ExtraBold.ttf"
    font.size = s.size
    for i = 0 to lines.Count() - 1
        label = m.column.CreateChild("Label")
        label.id = "line" + i.ToStr()
        label.font = font
        label.color = s.colour
        label.width = s.wide
        label.wrap = true
        label.maxLines = 3
        if s.centred then label.horizAlign = "center"
        text = Words(lines[i], "text")
        if text = "" then text = " "
        label.text = text
        label.opacity = 0
        tall = label.BoundingRect().height
        if tall < s.size then tall = s.size * 1.25
        m.labels.Push(label)
        m.heights.Push(tall)
    end for
    onPosition()
end sub

sub onPosition()
    lines = m.top.lines
    if lines = invalid or m.labels.Count() = 0 then return
    ' A little ahead, so a line has glided into place as it is sung.
    at = LineAt(lines, m.top.position + 0.25)
    if at = m.at then return
    before = m.at
    m.at = at
    Move(before, at)
end sub

' Where each line near `at` belongs: its middle, its size and how bright it is. Before
' the first line (-1) the opening lines wait below the middle.
function PlacesFor(at as Integer) as Object
    s = Style()
    places = {}
    anchor = at
    if anchor < 0 then anchor = 0
    size = 1.0
    if at < 0 then size = s.small
    middle = 0.0
    if at < 0 then middle = m.heights[0] * s.small / 2 + s.gap
    places[anchor.ToStr()] = { middle: middle, scale: size, bright: Bright(anchor - at) }
    ' Down from the middle, then up.
    y = middle
    last = m.heights[anchor] * size
    for i = anchor + 1 to anchor + 3
        if i >= m.labels.Count() then exit for
        tall = m.heights[i] * s.small
        y = y + last / 2 + s.gap + tall / 2
        last = tall
        places[i.ToStr()] = { middle: y, scale: s.small, bright: Bright(i - at) }
    end for
    y = middle
    last = m.heights[anchor] * size
    first = anchor - 3
    for i = anchor - 1 to first step -1
        if i < 0 then exit for
        tall = m.heights[i] * s.small
        y = y - last / 2 - s.gap - tall / 2
        last = tall
        places[i.ToStr()] = { middle: y, scale: s.small, bright: Bright(i - at) }
    end for
    return places
end function

function Bright(away as Integer) as Float
    s = Style()
    if away = 0 then return 1.0
    shades = s.coming
    if away < 0 then shades = s.past
    far = Abs(away)
    if far > shades.Count() then return 0.0
    return shades[far - 1]
end function

' The label's settings for a place: it grows and shrinks about its own middle line.
function Settled(n as Integer, place as Object) as Object
    s = Style()
    x = 0.0
    pivot = 0.0
    if s.centred then
        x = -s.wide / 2
        pivot = s.wide / 2
    end if
    return { translation: [x, place.middle - m.heights[n] / 2], pivot: [pivot, m.heights[n] / 2], scale: [place.scale, place.scale], opacity: place.bright }
end function

sub Put(n as Integer, where as Object)
    label = m.labels[n]
    label.scaleRotateCenter = where.pivot
    label.translation = where.translation
    label.scale = where.scale
    label.opacity = where.opacity
end sub

sub Move(before as Integer, at as Integer)
    m.glide.control = "stop"
    m.glide.RemoveChildrenIndex(m.glide.GetChildCount(), 0)
    now = PlacesFor(at)
    ' A new song, or a jump across it: the lines are just there.
    jump = before = -2 or Abs(at - before) > 2
    old = {}
    if not jump then old = PlacesFor(before)
    for n = 0 to m.labels.Count() - 1
        key = n.ToStr()
        if now.DoesExist(key) then
            target = Settled(n, now[key])
            if jump then
                Put(n, target)
            else
                ' A line coming into view starts where it would have been.
                if not old.DoesExist(key) then
                    start = Settled(n, now[key])
                    shift = (at - before) * 120
                    start.translation = [start.translation[0], start.translation[1] + shift]
                    start.opacity = 0.0
                    Put(n, start)
                end if
                Slide(n, target)
            end if
        else if old.DoesExist(key) and not jump then
            ' Leaving: on the way it was going, fading out.
            label = m.labels[n]
            gone = { translation: [label.translation[0], label.translation[1] - (at - before) * 120], scale: label.scale, opacity: 0.0 }
            Slide(n, gone)
        else
            m.labels[n].opacity = 0
        end if
    end for
    if not jump then m.glide.control = "start"
end sub

sub Slide(n as Integer, target as Object)
    label = m.labels[n]
    if target.DoesExist("pivot") then label.scaleRotateCenter = target.pivot
    mover = m.glide.CreateChild("Vector2DFieldInterpolator")
    mover.key = [0.0, 1.0]
    mover.keyValue = [label.translation, target.translation]
    mover.fieldToInterp = label.id + ".translation"
    grow = m.glide.CreateChild("Vector2DFieldInterpolator")
    grow.key = [0.0, 1.0]
    grow.keyValue = [label.scale, target.scale]
    grow.fieldToInterp = label.id + ".scale"
    shine = m.glide.CreateChild("FloatFieldInterpolator")
    shine.key = [0.0, 1.0]
    shine.keyValue = [label.opacity, target.opacity]
    shine.fieldToInterp = label.id + ".opacity"
end sub
