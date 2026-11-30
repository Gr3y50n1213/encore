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
    ' Where the playing song is in `shadow` (a song can be in a queue twice).
    m.ownAt = 0
    m.phoneSong = invalid
    m.told = []
    ' The phone the TV went on without, and how often it has been told.
    m.lost = ""
    m.tries = 0
    ' A phone whose session the TV's own music replaced.
    m.released = ""
    ' The phone that had the TV while another is still taking it over.
    m.pending = ""
    ' The TV's own mode, handed to a phone taking control.
    m.modeWas = ""
    m.waitNode.ObserveField("fire", "GoOnAlone")
    m.reachNode.ObserveField("fire", "TellAlone")
end sub

' A song from the phone.
sub FromPhone(c as Object)
    ctl = Words(c, "ctl")
    if not PhoneAddress(ctl) then ctl = ""
    ' Sent before the phone heard that the TV's own music had replaced it.
    if ctl <> "" and ctl = m.released then return
    if Rejoins(c, ctl) then return
    ' A phone still waiting to be let go, when it isn't the one sending.
    if m.pending <> ctl then Confirmed()
    ReleaseOther(ctl)
    ForgetLost()
    m.pending = ""
    EndPlay("endedBySystem")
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

' The phone the TV went on without sends the song the TV is on already: it takes up
' its session again, and the song isn't started over.
function Rejoins(c as Object, ctl as String) as Boolean
    if not m.local or ctl = "" or ctl <> m.lost then return false
    song = CurrentSong()
    item = OwnItem(Words(c, "own"))
    if song = invalid or item = "" or m.playerNode.state <> "playing" then return false
    if song.id <> item then return false
    ToPhone(ctl)
    m.phoneSong = c
    Tell("own")
    AskForInfo(Words(c, "info"))
    return true
end function

' The TV's own queue goes into a phone's session, playing on.
sub ToPhone(ctl as String)
    ' The phone writes the rest of this song down.
    EndPlay("handedOff")
    StopReporting()
    m.shadow = m.songs
    m.own = CurrentSong().id
    m.ownAt = m.at
    m.phoneSong = invalid
    m.local = false
    m.control = ctl
    m.pending = ""
    ForgetLost()
    m.nowPlayingNode.canLike = false
    ' The queue shown is the phone's: empty until it arrives.
    m.info = invalid
    ShareInfo()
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
    m.released = m.control
    Tell(Released())
end sub

' "Your session is over", with where the song was, so it carries on there.
function Released() as String
    return "release?ms=" + Int(Playhead() * 1000).ToStr()
end function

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

' The phone answered, even to refuse (404): it is there. Anything else (no connection,
' no reply) means it isn't.
function Answered(result as Object) as Boolean
    if result.ok or result.code = 404 then return true
    print "[encore] no answer from the phone: "; result.code
    return false
end function

sub onCommandSent(event as Object)
    result = event.GetData()
    if Answered(result) or m.local or m.control = "" then return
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

' The song ended. The phone is told and sends the next one; without a phone the TV
' goes on by itself.
sub PhoneSongEnded()
    m.waitNode.control = "stop"
    if m.own = "" then
        Tell("finished")
        return
    end if
    m.waitNode.control = "start"
    Tell("finished", "onEndTold")
end sub

sub onEndTold(event as Object)
    if not Answered(event.GetData()) then GoOnAlone()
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
    c.pos = Int(Playhead() * 1000).ToStr()
    m.own = ""
    PlaySong(c)
    Tell("relay")
    AskForInfo(Words(c, "info"))
    return true
end function

' The TV takes charge of the phone's queue as it last heard it. False when it can't play
' by itself (the music was coming through the phone). `lost`: the phone didn't say it
' was leaving, so it is told when it can be reached.
function TakeOver(lost = true as Boolean) as Boolean
    if m.local or m.own = "" then return false
    at = OwnPlace()
    if at < 0 then
        m.shadow = [PlayingAlone()]
        at = 0
    end if
    m.lines = LyricLines(m.info)
    ' The phone's mode carries on here.
    if Words(m.info, "mode") <> "" then
        m.mode = Words(m.info, "mode")
        Keep("mode", m.mode)
    end if
    m.waitNode.control = "stop"
    old = m.control
    m.control = ""
    m.own = ""
    m.pending = ""
    m.local = true
    m.songs = m.shadow
    m.shadow = []
    m.at = at
    ' The phone wrote this song down; the TV starts with the next one.
    m.theirs = m.songs[at].key
    for i = 0 to m.songs.Count() - 1
        m.songs[i].order = i * 1.0
    end for
    m.nowPlayingNode.canSkip = true
    m.nowPlayingNode.canLike = true
    m.sleepNode.canSkip = true
    m.nowPlayingNode.liked = m.songs[at].favourite
    LocalInfo()
    Remember()
    if m.playerNode.state = "playing" then Report("start")
    if m.mode = "autoplay" and m.songs.Count() - m.at - 1 < 6 then Mix()
    print "[encore] the TV carries on by itself"
    if lost and old <> "" then
        m.lost = old
        m.tries = 0
        TellAlone()
        m.reachNode.control = "start"
    end if
    return true
end function

' Where the song playing is in the shadow queue; -1 when it isn't there.
function OwnPlace() as Integer
    if m.ownAt >= 0 and m.ownAt < m.shadow.Count() then
        if m.shadow[m.ownAt].id = m.own then return m.ownAt
    end if
    for i = 0 to m.shadow.Count() - 1
        if m.shadow[i].id = m.own then return i
    end for
    return -1
end function

' Tells the phone the TV went on without it, so it can be its remote again; tried for
' five minutes.
sub TellAlone()
    if m.lost = "" or m.tries >= 60 then
        m.reachNode.control = "stop"
        return
    end if
    m.tries = m.tries + 1
    TellAt(m.lost + "/alone", "onAloneTold")
end sub

sub onAloneTold(event as Object)
    if event.GetData().ok then m.reachNode.control = "stop"
end sub

sub ForgetLost()
    m.lost = ""
    m.reachNode.control = "stop"
end sub

' What a phone the TV went on without still sends.
sub FromLostPhone(action as String)
    if action = "stop" then
        ' It took the music back: it mustn't sound here too.
        Pause()
        ForgetLost()
    else if action = "free" then
        ForgetLost()
    else
        if action = "pause" then
            Pause()
        else if action = "play" then
            Unpause()
        end if
        m.tries = 0
        TellAlone()
    end if
end sub

' The new phone has taken over: the one before it can let go.
sub Confirmed()
    if m.pending = "" then return
    m.released = m.pending
    TellAt(m.pending + "/" + Released())
    m.pending = ""
end sub

' The phone is leaving, or couldn't take over after all.
sub PhoneLeaving()
    if m.pending <> "" then
        m.control = m.pending
        m.pending = ""
    else
        TakeOver(false)
    end if
end sub

' The song playing, when the phone's queue never arrived.
function PlayingAlone() as Object
    c = m.phoneSong
    return { kind: "song", quiet: not Listens(m.info), id: m.own, key: "t0", order: 0.0, pick: false, title: Words(c, "title"), artist: Words(c, "artist"), subtitle: Words(c, "artist"), album: Words(c, "album"), albumId: "", artistId: "", ms: Int(Val(Words(c, "ms"))), art: CoverUrl(m.own, 600), favourite: false }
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
    quiet = not Listens(info)
    for each entry in info.queue
        item = Words(entry, "item")
        if ValidId(item) then
            artist = Words(entry, "artist")
            ms = 0
            if entry.DoesExist("ms") then ms = entry.ms
            pick = false
            if entry.DoesExist("auto") then pick = entry.auto = true
            songs.Push({ kind: "song", id: item, order: 0.0, pick: pick, key: Words(entry, "id"), title: Words(entry, "title"), artist: artist, subtitle: artist, album: "", albumId: "", artistId: "", ms: ms, art: CoverUrl(item, 600), favourite: false, quiet: quiet })
            ids.Push(item)
        end if
    end for
    m.shadow = songs
    for i = songs.Count() - 1 to 0 step -1
        if songs[i].id = m.own then m.ownAt = i
    end for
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
            song.order = entry.order
            song.pick = entry.pick
            song.quiet = entry.quiet
            m.shadow[i] = song
        end if
    end for
end sub

' Whether the phone's queue may be written down here: it says who is listening only while
' it records, and that has to be this TV's own user.
function Listens(info as Dynamic) as Boolean
    who = Words(info, "listener")
    return who <> "" and LCase(who) = LCase(Saved("username"))
end function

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
    m.modeWas = ""
    if m.local then
        m.modeWas = m.mode
        ToPhone(ctl)
        at = m.ownAt
    else
        ' The phone that has it keeps it until this one shows it has taken over.
        if m.control <> ctl and m.pending = "" then m.pending = m.control
        if m.shadow.Count() = 0 then m.shadow = [PlayingAlone()]
        at = OwnPlace()
        if at < 0 then at = 0
        m.phoneSong = invalid
        m.control = ctl
        ForgetLost()
        m.nowPlayingNode.canLike = false
    end if
    first = at - 10
    if first < 0 then first = 0
    ids = []
    for i = first to m.shadow.Count() - 1
        if ids.Count() = 60 then exit for
        ids.Push(m.shadow[i].id)
    end for
    playing = "0"
    if m.want then playing = "1"
    where = "&at=" + (at - first).ToStr() + "&ms=" + Int(Playhead() * 1000).ToStr() + "&playing=" + playing
    mine = Words(m.info, "mode")
    if m.modeWas <> "" then mine = m.modeWas
    if mine <> "" then where = where + "&mode=" + mine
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
    m.pending = ""
end sub
