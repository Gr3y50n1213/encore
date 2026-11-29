' A phone's session on the TV (ADR android-0010), part of MainScene. The phone owns the
' queue and says what to play; a TV signed in to the same server plays its own copy, so
' the music goes on if the phone leaves. When the phone can't be reached the TV takes
' the queue over, and a phone can take control of music the TV started.

sub StartPhone()
    m.control = ""
    ' The item the TV is playing from its own sign-in for a phone ("" : through the phone).
    m.own = ""
    ' The phone's queue as songs this TV can play, for taking over.
    m.shadow = []
    m.phoneSong = invalid
    m.told = []
    m.waitNode.ObserveField("fire", "GoOnAlone")
end sub

' A song from the phone.
sub FromPhone(c as Object)
    ctl = Words(c, "ctl")
    if not PhoneAddress(ctl) then ctl = ""
    ReleaseOther(ctl)
    StopReporting()
    m.waitNode.control = "stop"
    m.local = false
    m.control = ctl
    m.phoneSong = c
    m.own = OwnItem(Words(c, "own"))
    song = Copied(c)
    if m.own <> "" then song.url = SongUrl(m.own)
    PlaySong(song)
    if m.own <> "" then Tell("own") else Tell("relay")
    if m.page <> "playing" then Go("playing")
    AskForInfo(Words(c, "info"))
end sub

' A phone's remote address: on the home network only.
function PhoneAddress(url as String) as Boolean
    home = CreateObject("roRegex", "^http://(10\.|127\.|169\.254\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)[0-9.]+:[0-9]+/[^ ?#]+$", "")
    return home.IsMatch(url)
end function

function ValidId(id as String) as Boolean
    plain = CreateObject("roRegex", "^[0-9A-Za-z-]{2,64}$", "")
    return plain.IsMatch(id)
end function

' The item to play from here, from "<server>:<item>": only for this TV's own server.
function OwnItem(own as String) as String
    if not SignedIn() or Saved("serverid") = "" then return ""
    parts = own.Split(":")
    if parts.Count() <> 2 then return ""
    if parts[0] <> Saved("serverid") or not ValidId(parts[1]) then return ""
    return parts[1]
end function

function Copied(a as Object) as Object
    b = {}
    for each key in a
        b[key] = a[key]
    end for
    return b
end function

' Another phone's session ends when a different one takes the TV.
sub ReleaseOther(ctl as String)
    if m.local or m.control = "" or m.control = ctl then return
    Tell("release")
end sub

' A message to the phone (GET <ctl>/<what>); `callback` hears whether it arrived.
sub Tell(what as String, callback = "" as String)
    if m.control = "" then return
    TellAt(m.control + "/" + what, callback)
end sub

sub TellAt(url as String, callback = "" as String)
    task = CreateObject("roSGNode", "Fetch")
    task.url = url
    if callback <> "" then task.ObserveField("result", callback)
    ' A task is kept while it runs.
    m.told.Push(task)
    if m.told.Count() > 8 then m.told.Shift()
    task.control = "RUN"
end sub

' What the screen's buttons and the remote ask for. On its own the TV does it; in a
' phone's session the phone does.
sub Command(what as String)
    if m.local then
        LocalCommand(what)
    else
        Tell(what, "onCommandSent")
    end if
end sub

sub onCommandSent(event as Object)
    result = event.GetData()
    if result.ok or m.local or m.control = "" then return
    ' Nothing about a session that has since ended.
    if Instr(1, result.url, m.control + "/") <> 1 then return
    what = Mid(result.url, Len(m.control) + 2)
    ' The phone has gone: the TV does it itself.
    if not TakeOver() then return
    if Left(what, 4) = "add?" then
        AddSongs(m.adding.songs, m.adding.how)
    else
        LocalCommand(what)
    end if
end sub

' The song ended. The phone sends the next one; without a phone the TV goes on.
sub PhoneSongEnded()
    if m.own = "" then return
    m.waitNode.control = "stop"
    m.waitNode.control = "start"
    Tell("finished", "onEndTold")
end sub

sub onEndTold(event as Object)
    result = event.GetData()
    if not result.ok then GoOnAlone()
end sub

sub GoOnAlone()
    m.waitNode.control = "stop"
    if m.local or m.playerNode.state <> "finished" then return
    if TakeOver() then LocalState("finished")
end sub

' The TV's own copy wouldn't play: back to the phone's, where it was.
function BackToRelay() as Boolean
    if m.local or m.own = "" or m.phoneSong = invalid then return false
    c = Copied(m.phoneSong)
    c.Delete("paused")
    c.pos = Int(m.reported * 1000).ToStr()
    m.own = ""
    PlaySong(c)
    Tell("relay")
    AskForInfo(Words(c, "info"))
    return true
end function

' The TV takes charge of the phone's queue as it last heard it. False when it can't play
' by itself (the music was coming through the phone).
function TakeOver() as Boolean
    if m.local or m.own = "" then return false
    at = -1
    for i = 0 to m.shadow.Count() - 1
        if m.shadow[i].id = m.own then
            at = i
            exit for
        end if
    end for
    if at < 0 then
        m.shadow = [PlayingAlone()]
        at = 0
    end if
    m.lines = LyricLines(m.info)
    m.waitNode.control = "stop"
    m.control = ""
    m.own = ""
    m.local = true
    m.songs = m.shadow
    m.shadow = []
    m.at = at
    m.nowPlayingNode.canSkip = true
    m.nowPlayingNode.canLike = true
    m.sleepNode.canSkip = true
    m.nowPlayingNode.liked = m.songs[at].favourite
    LocalInfo()
    Remember()
    if m.playerNode.state = "playing" then Report("start")
    print "[encore] the TV carries on by itself"
    return true
end function

' The song playing, when the phone's queue never arrived.
function PlayingAlone() as Object
    c = m.phoneSong
    return { kind: "song", id: m.own, key: "t0", title: Words(c, "title"), artist: Words(c, "artist"), subtitle: Words(c, "artist"), album: Words(c, "album"), albumId: "", artistId: "", ms: Int(Val(Words(c, "ms"))), art: CoverUrl(m.own, 600), favourite: false }
end function

' The phone's queue (from its details) as songs of this TV's server; the server then
' fills in their covers and albums.
sub Shadow()
    info = m.info
    if m.local or info = invalid or not SignedIn() then return
    if Words(info, "server") <> Saved("serverid") then return
    if not info.DoesExist("queue") or GetInterface(info.queue, "ifArray") = invalid then return
    songs = []
    ids = []
    for each entry in info.queue
        item = Words(entry, "item")
        if ValidId(item) then
            artist = Words(entry, "artist")
            ms = 0
            if entry.DoesExist("ms") then ms = entry.ms
            songs.Push({ kind: "song", id: item, key: Words(entry, "id"), title: Words(entry, "title"), artist: artist, subtitle: artist, album: "", albumId: "", artistId: "", ms: ms, art: CoverUrl(item, 600), favourite: false })
            ids.Push(item)
        end if
    end for
    m.shadow = songs
    if ids.Count() > 0 then Ask("/Items?" + Me() + "&Ids=" + ids.Join(","), "onShadow", m.songNumber.ToStr())
end sub

sub onShadow(event as Object)
    result = event.GetData()
    if m.local or Val(result.tag) <> m.songNumber then return
    full = {}
    for each song in TilesIn(result.data)
        full[song.id] = song
    end for
    for i = 0 to m.shadow.Count() - 1
        entry = m.shadow[i]
        if full.DoesExist(entry.id) then
            song = Copied(full[entry.id])
            song.key = entry.key
            m.shadow[i] = song
        end if
    end for
end sub

' A phone asks to control what this TV is playing. The answer is the queue, as the
' server's item numbers, and where in it the TV is; "none" when it has nothing it can
' hand over.
sub Attach(c as Object)
    ctl = Words(c, "ctl")
    if not PhoneAddress(ctl) then return
    can = SignedIn() and Saved("serverid") <> "" and m.hasSong and (m.local or m.own <> "")
    if not can then
        TellAt(ctl + "/state?none=1")
        return
    end if
    if m.local then
        StopReporting()
        m.shadow = m.songs
        m.own = CurrentSong().id
        at = m.at
        m.phoneSong = invalid
    else
        ReleaseOther(ctl)
        if m.shadow.Count() = 0 then m.shadow = [PlayingAlone()]
        at = 0
        for i = 0 to m.shadow.Count() - 1
            if m.shadow[i].id = m.own then at = i
        end for
        m.phoneSong = invalid
    end if
    m.local = false
    m.control = ctl
    m.nowPlayingNode.canLike = false
    first = at - 10
    if first < 0 then first = 0
    ids = []
    for i = first to m.shadow.Count() - 1
        if ids.Count() = 60 then exit for
        ids.Push(m.shadow[i].id)
    end for
    playing = "0"
    if m.playerNode.state = "playing" or m.playerNode.state = "buffering" then playing = "1"
    where = "&at=" + (at - first).ToStr() + "&ms=" + Int(m.reported * 1000).ToStr() + "&playing=" + playing
    Tell("state?server=" + Saved("serverid") + where + "&ids=" + ids.Join(","))
    Tell("own")
    print "[encore] a phone takes control"
end sub

' The phone's session is over: nothing more is its.
sub EndPhone()
    m.waitNode.control = "stop"
    m.control = ""
    m.own = ""
    m.shadow = []
    m.phoneSong = invalid
end sub
