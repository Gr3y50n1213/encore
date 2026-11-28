sub init()
    for each id in ["backdrop", "waiting", "waitingNote", "nowPlaying", "queue", "sleep", "player", "beat"]
        m[id + "Node"] = m.top.FindNode(id)
    end for
    m.from = "your phone"
    m.control = ""
    m.info = invalid
    m.length = 0.0
    m.songNumber = 0
    ' The player reports about once a second; between reports the time runs on by itself,
    ' so the lyrics change on time.
    m.reported = 0.0
    m.since = CreateObject("roTimespan")
    m.playerNode.ObserveField("state", "onState")
    m.playerNode.ObserveField("position", "onPosition")
    m.playerNode.ObserveField("duration", "onDuration")
    m.beatNode.ObserveField("fire", "onBeat")
    m.nowPlayingNode.ObserveField("action", "onNowPlayingAction")
    m.queueNode.ObserveField("action", "onQueueAction")
    m.sleepNode.ObserveField("action", "onSleepAction")
    m.top.SetFocus(true)
end sub

' What the phone sent: a new song (`url`), or what to do with the one playing (`action`).
sub onCommand()
    c = m.top.command
    if c = invalid then return
    if c.DoesExist("from") then m.from = c.from
    if Words(c, "url") <> "" then
        PlaySong(c)
        return
    end if
    action = Words(c, "action")
    if action = "play" then
        m.playerNode.control = "resume"
    else if action = "pause" then
        m.playerNode.control = "pause"
    else if action = "stop" then
        m.playerNode.control = "stop"
        ShowWaiting("The music went back to " + m.from)
    else if action = "seek" and c.DoesExist("pos") then
        Seek(Val(c.pos) / 1000)
    else if action = "info" then
        ' The queue or the lyrics changed on the phone.
        AskForInfo(Words(c, "info"))
    end if
end sub

sub PlaySong(c as Object)
    m.songNumber = m.songNumber + 1
    m.control = Words(c, "ctl")
    m.info = invalid
    song = { title: Words(c, "title"), artist: Words(c, "artist"), album: Words(c, "album"), art: Words(c, "art") }
    content = CreateObject("roSGNode", "ContentNode")
    content.url = c.url
    content.title = song.title
    m.nowPlayingNode.canSkip = m.control <> ""
    m.sleepNode.canSkip = m.control <> ""
    m.nowPlayingNode.song = song
    m.sleepNode.song = song
    ShareInfo()
    m.backdropNode.uri = song.art
    m.reported = 0.0
    m.since.Mark()
    ' A length the phone knows, used until the player reports its own.
    m.length = 0.0
    if c.DoesExist("ms") then m.length = Val(c.ms) / 1000
    m.playerNode.content = content
    m.playerNode.control = "play"
    ShowTime(0.0)
    if c.DoesExist("pos") then
        ms = Val(c.pos)
        if ms > 0 then Seek(ms / 1000)
    end if
    m.nowPlayingNode.note = ""
    if not m.nowPlayingNode.visible then
        m.waitingNode.visible = false
        m.nowPlayingNode.visible = true
        m.nowPlayingNode.SetFocus(true)
    end if
    AskForInfo(Words(c, "info"))
end sub

sub ShowWaiting(note as String)
    CloseSleep()
    m.queueNode.visible = false
    m.nowPlayingNode.visible = false
    m.waitingNode.visible = true
    m.waitingNoteNode.text = note
    m.beatNode.control = "stop"
    m.top.SetFocus(true)
end sub

' The song's lyrics and the queue, from the phone's relay, if the phone offers them.
sub AskForInfo(url as String)
    if url = "" then return
    task = CreateObject("roSGNode", "Fetch")
    task.url = url
    task.AddField("songNumber", "integer", false)
    task.songNumber = m.songNumber
    task.ObserveField("result", "onInfo")
    m.infoTask = task
    task.control = "RUN"
end sub

sub onInfo(event as Object)
    task = event.GetRoSGNode()
    result = event.GetData()
    ' An answer about a song that has gone by is dropped.
    if task = invalid then return
    if task.songNumber <> m.songNumber then return
    details = invalid
    if result <> invalid then
        if result.ok then details = result.data
    end if
    if GetInterface(details, "ifAssociativeArray") = invalid then
        print "[encore] the song's details couldn't be read"
        return
    end if
    m.info = details
    ShareInfo()
end sub

sub ShareInfo()
    info = m.info
    if info = invalid then info = {}
    m.nowPlayingNode.info = info
    m.queueNode.info = info
    m.sleepNode.info = info
end sub

' Tells the phone what the remote asked for (next, previous, jump/<n>).
sub AskPhone(command as String)
    if m.control = "" then return
    task = CreateObject("roSGNode", "Fetch")
    task.url = m.control + "/" + command
    m.controlTask = task
    task.control = "RUN"
end sub

sub Seek(seconds as Float)
    m.playerNode.seek = seconds
    m.reported = seconds
    m.since.Mark()
    ShowTime(seconds)
end sub

sub onState()
    s = m.playerNode.state
    playing = s = "playing"
    if playing then
        m.since.Mark()
        m.beatNode.control = "start"
    else
        m.beatNode.control = "stop"
    end if
    m.nowPlayingNode.playing = playing
    m.sleepNode.playing = playing
    m.backdropNode.moving = playing and not m.sleepNode.visible
    print "[encore] player "; s
    if s = "error" then
        m.nowPlayingNode.note = "This song couldn't play on the TV"
    else if playing then
        m.nowPlayingNode.note = ""
    end if
end sub

sub onPosition()
    m.reported = m.playerNode.position
    m.since.Mark()
    ShowTime(m.reported)
end sub

sub onDuration()
    ShowTime(m.reported)
end sub

sub onBeat()
    ahead = m.since.TotalMilliseconds() / 1000
    ' Never more than a report's gap ahead of what the player said.
    if ahead > 1.0 then ahead = 1.0
    ShowTime(m.reported + ahead)
end sub

sub ShowTime(seconds as Float)
    length = m.playerNode.duration
    if length <= 0 then length = m.length
    m.nowPlayingNode.duration = length
    m.nowPlayingNode.position = seconds
    if m.sleepNode.visible then m.sleepNode.position = seconds
end sub

sub Toggle()
    if m.playerNode.state = "playing" then m.playerNode.control = "pause" else m.playerNode.control = "resume"
end sub

sub onNowPlayingAction()
    a = m.nowPlayingNode.action
    if a = "toggle" then
        Toggle()
    else if a = "previous" or a = "next" then
        AskPhone(a)
    else if a = "queue" then
        m.queueNode.info = m.info
        m.queueNode.visible = true
        m.queueNode.SetFocus(true)
    else if a = "sleep" then
        m.sleepNode.visible = true
        m.sleepNode.position = m.reported
        m.sleepNode.playing = m.playerNode.state = "playing"
        m.sleepNode.active = true
        m.sleepNode.SetFocus(true)
        m.backdropNode.moving = false
    end if
end sub

sub onQueueAction()
    a = m.queueNode.action
    if a <> "close" then AskPhone(a)
    m.queueNode.visible = false
    m.nowPlayingNode.SetFocus(true)
end sub

sub CloseSleep()
    if not m.sleepNode.visible then return
    m.sleepNode.active = false
    m.sleepNode.visible = false
    m.backdropNode.moving = m.playerNode.state = "playing"
    m.nowPlayingNode.SetFocus(true)
end sub

sub onSleepAction()
    a = m.sleepNode.action
    if a = "close" then
        CloseSleep()
    else if a = "toggle" then
        Toggle()
    else if a = "stopmusic" then
        m.playerNode.control = "pause"
    else
        AskPhone(a)
    end if
end sub

' The remote's own keys, wherever the screen's focus is. Back leaves the channel when
' nothing is open over Now Playing.
function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press or not m.nowPlayingNode.visible then return false
    if key = "play" then
        Toggle()
    else if key = "replay" then
        Seek(0)
    else if key = "rewind" then
        if m.control <> "" then AskPhone("previous") else Seek(0)
    else if key = "fastforward" then
        AskPhone("next")
    else
        return false
    end if
    return true
end function
