' 94.6 seconds as "1:34".
function Clock(seconds as Float) as String
    s = Int(seconds)
    if s < 0 then s = 0
    m2 = s \ 60
    r = s mod 60
    pad = ""
    if r < 10 then pad = "0"
    return m2.ToStr() + ":" + pad + r.ToStr()
end function

' A string field of an associative array, "" when it isn't there.
function Words(a as Dynamic, key as String) as String
    if a = invalid then return ""
    if not a.DoesExist(key) then return ""
    if a[key] = invalid then return ""
    return a[key].ToStr()
end function

' The synced lyric lines of a song's details, or an empty list.
function LyricLines(info as Dynamic) as Object
    if info = invalid then return []
    if not info.DoesExist("lyrics") then return []
    if GetInterface(info.lyrics, "ifArray") = invalid then return []
    return info.lyrics
end function

' Which line is being sung at `seconds`: the last one that has started, -1 before the first.
function LineAt(lines as Object, seconds as Float) as Integer
    ms = seconds * 1000
    at = -1
    for i = 0 to lines.Count() - 1
        if lines[i].ms <= ms then at = i else exit for
    end for
    return at
end function
