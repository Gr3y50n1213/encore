' Pages, the player and the remote's keys. What the TV plays from its own sign-in is in
' Local.brs; what a phone sends comes in through `command`.

sub init()
    for each id in ["backdrop", "waiting", "waitingNote", "setup", "home", "library", "search", "settings", "collection", "nowPlaying", "rail", "queue", "menu", "sleep", "player", "beat", "report", "idle"]
        m[id + "Node"] = m.top.FindNode(id)
    end for
    m.from = "your phone"
    m.control = ""
    m.info = invalid
    m.length = 0.0
    m.songNumber = 0
    m.page = ""
    m.back = []
    m.hasSong = false
    ' The player reports about once a second; between reports the time runs on by itself,
    ' so the lyrics change on time.
    m.reported = 0.0
    m.since = CreateObject("roTimespan")
    ' The plain ground under browsing pages, matching the grid's corner overlay.
    m.top.backgroundURI = ""
    m.top.backgroundColor = "0x14111CFF"
    StartLocal()
    m.playerNode.ObserveField("state", "onState")
    m.playerNode.ObserveField("position", "onPosition")
    m.playerNode.ObserveField("duration", "onDuration")
    m.beatNode.ObserveField("fire", "onBeat")
    m.reportNode.ObserveField("fire", "onReportTime")
    m.idleNode.ObserveField("fire", "onIdleTime")
    m.nowPlayingNode.ObserveField("action", "onNowPlayingAction")
    m.queueNode.ObserveField("action", "onQueueAction")
    m.sleepNode.ObserveField("action", "onSleepAction")
    m.setupNode.ObserveField("action", "onSetupAction")
    m.railNode.ObserveField("action", "onRailAction")
    m.homeNode.ObserveField("action", "onHomeAction")
    m.libraryNode.ObserveField("action", "onBrowseAction")
    m.searchNode.ObserveField("action", "onBrowseAction")
    m.collectionNode.ObserveField("action", "onBrowseAction")
    m.settingsNode.ObserveField("action", "onSettingsAction")
    m.menuNode.ObserveField("action", "onMenuAction")
    m.idleNode.control = "start"
    m.top.SetFocus(true)
end sub

' --- Pages. ---

sub Open(page as String)
    for each name in ["waiting", "setup", "home", "library", "search", "settings", "collection", "nowPlaying"]
        node = m[name + "Node"]
        shown = name = page or (name = "nowPlaying" and page = "playing")
        node.visible = shown
        if name = "setup" or name = "home" or name = "library" or name = "search" or name = "settings" then
            if node.active <> shown then node.active = shown
        end if
    end for
    m.page = page
    print "[encore] page "; page
    rail = page = "home" or page = "library" or page = "search" or page = "settings"
    ' Browsing sits on the plain ground; the colours are for the song's own screen.
    m.backdropNode.visible = page = "playing" or page = "waiting" or page = "setup"
    m.railNode.visible = rail
    if rail then m.railNode.current = page
    FocusPage()
    Backdrop()
end sub

sub FocusPage()
    if m.sleepNode.visible or m.menuNode.visible or m.queueNode.visible then return
    if m.page = "playing" then
        m.nowPlayingNode.SetFocus(true)
    else if m.page = "waiting" or m.page = "" then
        ReleasePages()
        m.top.SetFocus(true)
    else
        m[m.page + "Node"].SetFocus(true)
    end if
end sub

' A page that is going away lets go of the remote before the scene takes it.
sub ReleasePages()
    for each name in ["setup", "home", "library", "search", "settings", "collection", "nowPlaying", "rail"]
        node = m[name + "Node"]
        if node.IsInFocusChain() then node.SetFocus(false)
    end for
end sub

' The colour field follows the song while one plays, and stays plain while browsing.
sub Backdrop()
    moving = Saved("moving", "on") = "on" and m.playerNode.state = "playing" and not m.sleepNode.visible
    m.backdropNode.moving = moving
end sub

sub onOpening()
    if m.page <> "" then return
    if SignedIn() then
        Open("home")
        if Saved("opens", "home") = "playing" then ResumeQueue()
    else if Saved("phoneonly") = "yes" then
        ShowWaiting("Waiting for the Encore app on your phone")
    else
        Open("setup")
    end if
end sub

sub ShowWaiting(note as String)
    CloseSleep()
    CloseOverlays()
    if SignedIn() then
        Open("home")
        return
    end if
    m.beatNode.control = "stop"
    m.waitingNoteNode.text = note + Chr(10) + "Press OK to sign in and play from your own server"
    Open("waiting")
end sub

sub onSetupAction()
    a = m.setupNode.action
    if a = "signedin" then
        Forget(["phoneonly"])
        m.homeNode.stale = true
        m.libraryNode.stale = true
        Open("home")
    else if a = "phoneonly" then
        Keep("phoneonly", "yes")
        ShowWaiting("Waiting for the Encore app on your phone")
    end if
end sub

sub onRailAction()
    a = m.railNode.action
    if a = "right" then
        FocusPage()
    else if a = "playing" then
        if m.hasSong then Go("playing") else FocusPage()
    else
        m.back = []
        Open(a)
    end if
end sub

' Opens a page, remembering the way back.
sub Go(page as String)
    if m.page <> page and m.page <> "" then m.back.Push(m.page)
    if m.back.Count() > 8 then m.back.Shift()
    Open(page)
end sub

function GoBack() as Boolean
    if m.page = "home" or m.page = "waiting" then return false
    if m.page = "setup" then
        if SignedIn() or Saved("phoneonly") <> "yes" then return false
        ShowWaiting("Waiting for the Encore app on your phone")
        return true
    end if
    while m.back.Count() > 0
        page = m.back.Pop()
        if page <> m.page and page <> "setup" and page <> "waiting" then
            Open(page)
            return true
        end if
    end while
    if not SignedIn() then return false
    Open("home")
    return true
end function

sub onHomeAction()
    a = m.homeNode.action
    if a = "rail" then
        m.railNode.SetFocus(true)
    else if a = "open" then
        Show(m.homeNode.chosen)
    else if a = "menu" then
        OpenMenu(m.homeNode.chosen)
    else if a = "resume" then
        Resume(m.homeNode.chosen)
    end if
end sub

sub onBrowseAction(event as Object)
    view = event.GetRoSGNode()
    a = event.GetData()
    if a = "rail" then
        m.railNode.SetFocus(true)
    else if a = "open" then
        Show(view.chosen)
    else if a = "menu" then
        OpenMenu(view.chosen)
    else if a = "songs" then
        PlayList(view.songs, view.index)
        Go("playing")
    else if a = "shuffle" then
        PlayList(Shuffled(view.songs), 0)
        Go("playing")
    end if
end sub

' A tile was chosen: a song plays, anything else opens its page.
sub Show(item as Object)
    if item.kind = "song" then
        PlayList([item], 0)
        Go("playing")
        return
    end if
    Go("collection")
    m.collectionNode.item = item
    m.collectionNode.SetFocus(true)
end sub

sub onSettingsAction()
    a = m.settingsNode.action
    if a = "rail" then
        m.railNode.SetFocus(true)
    else if a = "changed" then
        Backdrop()
    else if a = "signout" then
        SignOut()
    end if
end sub

' --- The * menu. ---

sub OpenMenu(item as Object)
    if item = invalid or not SignedIn() then return
    m.menuNode.item = item
    m.menuNode.visible = true
    m.menuNode.SetFocus(true)
end sub

sub onMenuAction()
    a = m.menuNode.action
    item = m.menuNode.item
    m.menuNode.visible = false
    FocusPage()
    if a <> "close" then FromMenu(a, item)
end sub

sub CloseOverlays()
    m.queueNode.visible = false
    m.menuNode.visible = false
end sub

' --- What a phone sent: a new song (`url`), or what to do with the one playing. ---

sub onCommand()
    c = m.top.command
    if c = invalid then return
    if c.DoesExist("from") then m.from = c.from
    if Words(c, "url") <> "" then
        StopReporting()
        m.local = false
        m.control = Words(c, "ctl")
        PlaySong(c)
        if m.page <> "playing" then Go("playing")
        AskForInfo(Words(c, "info"))
        return
    end if
    ' The TV is playing its own music: what the phone says is about a song that's gone.
    if m.local then return
    action = Words(c, "action")
    if action = "play" then
        m.playerNode.control = "resume"
    else if action = "pause" then
        m.playerNode.control = "pause"
    else if action = "stop" then
        m.playerNode.control = "stop"
        m.hasSong = false
        ShowWaiting("The music went back to " + m.from)
    else if action = "seek" and c.DoesExist("pos") then
        Seek(Val(c.pos) / 1000)
    else if action = "info" then
        ' The queue or the lyrics changed on the phone.
        AskForInfo(Words(c, "info"))
    end if
end sub

' --- The song playing, wherever it came from. ---

sub PlaySong(c as Object)
    m.songNumber = m.songNumber + 1
    m.hasSong = true
    m.info = invalid
    song = { title: Words(c, "title"), artist: Words(c, "artist"), album: Words(c, "album"), art: Words(c, "art") }
    content = CreateObject("roSGNode", "ContentNode")
    content.url = c.url
    content.title = song.title
    skip = m.local or m.control <> ""
    m.nowPlayingNode.canSkip = skip
    m.nowPlayingNode.canLike = m.local
    m.sleepNode.canSkip = skip
    m.nowPlayingNode.song = song
    m.sleepNode.song = song
    ShareInfo()
    m.backdropNode.uri = song.art
    m.reported = 0.0
    m.since.Mark()
    ' A length the sender knows, used until the player reports its own.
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

' What the screen's buttons ask for: next, previous, jump/<n>. The TV does it itself, or
' tells the phone.
sub Command(what as String)
    if m.local then
        LocalCommand(what)
        return
    end if
    if m.control = "" then return
    task = CreateObject("roSGNode", "Fetch")
    task.url = m.control + "/" + what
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
    Backdrop()
    print "[encore] player "; s
    if s = "error" then
        m.nowPlayingNode.note = "This song couldn't play on the TV"
    else if playing then
        m.nowPlayingNode.note = ""
    end if
    if m.local then LocalState(s)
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
    if m.playerNode.state = "playing" then
        m.playerNode.control = "pause"
    else if m.playerNode.state = "paused" then
        m.playerNode.control = "resume"
    else if m.hasSong then
        m.playerNode.control = "play"
    end if
end sub

sub onNowPlayingAction()
    a = m.nowPlayingNode.action
    if a = "toggle" then
        Toggle()
    else if a = "previous" or a = "next" then
        Command(a)
    else if a = "like" then
        ToggleLike()
    else if a = "shuffle" then
        ShuffleRest()
    else if a = "queue" then
        m.queueNode.info = m.info
        m.queueNode.visible = true
        m.queueNode.SetFocus(true)
    else if a = "sleep" then
        OpenSleep()
    end if
end sub

sub onQueueAction()
    a = m.queueNode.action
    if a <> "close" then Command(a)
    m.queueNode.visible = false
    FocusPage()
end sub

' --- Sleep mode. ---

sub OpenSleep()
    CloseOverlays()
    m.sleepNode.visible = true
    m.sleepNode.position = m.reported
    m.sleepNode.playing = m.playerNode.state = "playing"
    m.sleepNode.active = true
    m.sleepNode.SetFocus(true)
    m.nowPlayingNode.covered = true
    Backdrop()
end sub

sub CloseSleep()
    if not m.sleepNode.visible then return
    m.sleepNode.active = false
    m.sleepNode.visible = false
    m.nowPlayingNode.covered = false
    Backdrop()
    FocusPage()
end sub

' "Sleep mode by itself": after the chosen minutes without a key press, while music plays.
sub onIdleTime()
    minutes = Val(Saved("sleepafter", "0"))
    if minutes <= 0 or m.sleepNode.visible or m.playerNode.state <> "playing" then return
    info = CreateObject("roDeviceInfo")
    if info.TimeSinceLastKeypress() >= minutes * 60 then OpenSleep()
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
        Command(a)
    end if
end sub

' The remote's own keys, wherever the screen's focus is. Back goes up a page, and leaves
' the channel from Home.
function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if key = "back" then return GoBack()
    if key = "OK" and m.page = "waiting" then
        Open("setup")
        return true
    end if
    if not m.hasSong then return false
    if key = "play" then
        Toggle()
    else if key = "replay" then
        Seek(0)
    else if key = "rewind" then
        if m.local or m.control <> "" then Command("previous") else Seek(0)
    else if key = "fastforward" then
        Command("next")
    else if key = "options" and m.page = "playing" and m.local then
        OpenMenu(CurrentSong())
    else
        return false
    end if
    return true
end function
