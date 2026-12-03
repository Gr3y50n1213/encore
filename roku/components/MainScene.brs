' Pages, the player and the remote's keys. What the TV plays from its own sign-in is in
' Local.brs; what a phone sends comes in through `command`.

sub init()
    for each id in ["backdrop", "waiting", "waitingNote", "setup", "home", "library", "search", "settings", "collection", "nowPlaying", "rail", "queue", "menu", "sleep", "player", "beat", "report", "idle", "wait", "reach", "hold", "toast", "toastText", "toastTime", "arrive", "arriveStep", "overlay", "overlayStep"]
        m[id + "Node"] = m.top.FindNode(id)
    end for
    m.from = "your phone"
    m.info = invalid
    m.songNumber = 0
    ' Music is meant to be playing (a song still loading counts).
    m.want = false
    m.holdPause = false
    m.arriving = invalid
    m.page = ""
    m.back = []
    ' The albums and artists passed through on the one page that shows them, for Back.
    m.trail = []
    m.hasSong = false
    ' A song made ready but not started yet, and where it will start.
    m.ready = false
    m.startAt = 0.0
    StartTiming()
    ' The plain ground under browsing pages, matching the grid's corner overlay.
    m.top.backgroundURI = ""
    m.top.backgroundColor = "0x14111CFF"
    StartLocal()
    StartPhone()
    StartHistory()
    m.held = ""
    m.moved = false
    m.target = 0.0
    m.beforeMenu = invalid
    m.holdNode.ObserveField("fire", "onHold")
    m.toastTimeNode.ObserveField("fire", "onToastTime")
    m.playerNode.notificationInterval = 0.2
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
        if shown and page <> m.page then Arrive(node)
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
    if page <> "settings" then ForgetEncoreStep()
    if page = "home" then RefreshMixes()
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

' A page coming into view fades in.
sub Arrive(node as Object)
    m.arriveNode.control = "stop"
    if m.arriving <> invalid then m.arriving.opacity = 1
    m.arriving = node
    node.opacity = 0
    m.arriveStepNode.fieldToInterp = node.id + ".opacity"
    m.arriveNode.control = "start"
end sub

' A panel (the queue, the * menu) fades in over the page.
sub Raise(node as Object)
    m.overlayNode.control = "stop"
    node.opacity = 0
    node.visible = true
    m.overlayStepNode.fieldToInterp = node.id + ".opacity"
    m.overlayNode.control = "start"
end sub

' The colour field follows the song while one plays, and stays plain while browsing.
sub Backdrop()
    moving = Saved("moving", "on") = "on" and m.want and not m.sleepNode.visible
    m.backdropNode.moving = moving
end sub

sub onOpening()
    if m.page <> "" then return
    m.mode = Saved("mode", "off")
    if SignedIn() then OpenHistory()
    if SignedIn() then
        LearnServer()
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
        LearnServer()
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
    if m.page = "collection" and m.trail.Count() > 0 then
        m.collectionNode.item = m.trail.Pop()
        FocusPage()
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
        StartedFrom(view)
        PlayList(view.songs, view.index)
        Go("playing")
    else if a = "shuffle" then
        StartedFrom(view)
        PlayShuffled(view.songs)
        Go("playing")
    end if
end sub

' Where a page's songs were started from, for the history.
sub StartedFrom(view as Object)
    kind = "songs"
    context = ""
    if m.page = "search" then
        kind = "search"
    else if m.page = "collection" then
        item = view.item
        if item <> invalid then
            kind = item.kind
            context = item.id
        end if
    end if
    m.source = { from: kind, context: context }
end sub

' A tile was chosen: a song plays, anything else opens its page.
sub Show(item as Object)
    if item.kind = "song" then
        if m.page = "search" then m.source = { from: "search", context: "" }
        PlayList([item], 0)
        Go("playing")
        return
    end if
    if m.page = "collection" then
        m.trail.Push(m.collectionNode.item)
        if m.trail.Count() > 8 then m.trail.Shift()
    else
        m.trail = []
    end if
    ' What it shows first: opening it hands the remote to what is there.
    m.collectionNode.item = item
    Go("collection")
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
    else if a = "encore" then
        OnEncoreRow()
    else if a = "encoreaddress" then
        OnEncoreAddress(m.settingsNode.address)
    end if
end sub

' --- The * menu. ---

sub OpenMenu(item as Object)
    if item = invalid or not SignedIn() then return
    ' A mix has nothing of its own on the music server.
    if item.kind = "mix" then return
    ' Closing the menu puts the remote back exactly where it was.
    m.beforeMenu = Focused()
    m.menuNode.item = item
    Raise(m.menuNode)
    m.menuNode.SetFocus(true)
end sub

sub onMenuAction()
    a = m.menuNode.action
    item = m.menuNode.item
    if a = "playlist" then
        ChoosePlaylist()
        return
    end if
    m.menuNode.visible = false
    BackFromMenu()
    if a <> "close" then FromMenu(a, item)
end sub

' The node that has the remote.
function Focused() as Object
    node = m.top
    while true
        inner = node.focusedChild
        if inner = invalid then exit while
        if inner.IsSameNode(node) then exit while
        node = inner
    end while
    return node
end function

sub BackFromMenu()
    before = m.beforeMenu
    m.beforeMenu = invalid
    if before <> invalid and not m.sleepNode.visible then
        if not before.IsSameNode(m.top) then
            before.SetFocus(true)
            return
        end if
    end if
    FocusPage()
end sub

sub Toast(what as String)
    m.toastTextNode.text = what
    m.toastNode.visible = true
    m.toastTimeNode.control = "stop"
    m.toastTimeNode.control = "start"
end sub

sub onToastTime()
    m.toastNode.visible = false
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
        FromPhone(c)
        return
    end if
    action = Words(c, "action")
    if action = "attach" then
        Attach(c)
        return
    end if
    ctl = Words(c, "ctl")
    if m.local then
        ' The TV is on its own: only a phone it went on without still has a say.
        if ctl <> "" and ctl = m.lost then FromLostPhone(action)
        return
    end if
    ' A phone that no longer has the TV.
    if ctl <> "" and m.control <> "" and ctl <> m.control then return
    if action = "play" then
        Unpause()
    else if action = "pause" then
        Pause()
    else if action = "stop" then
        EndPhone()
        Want(false)
        m.playerNode.control = "stop"
        m.hasSong = false
        ShowWaiting("The music went back to " + m.from)
    else if action = "seek" and c.DoesExist("pos") then
        Seek(Val(c.pos) / 1000)
    else if action = "info" then
        ' The queue or the lyrics changed on the phone.
        Confirmed()
        AskForInfo(Words(c, "info"))
    else if action = "free" then
        PhoneLeaving()
    else if action = "sleep" and m.hasSong then
        if m.page <> "playing" then Go("playing")
        OpenSleep()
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
    from = 0.0
    if c.DoesExist("pos") then from = Val(c.pos) / 1000
    known = 0.0
    if c.DoesExist("ms") then known = Val(c.ms) / 1000
    ' The clock first: what the screens show from now on is the new song's.
    NewTiming(from, known)
    skip = m.local or m.control <> ""
    m.nowPlayingNode.canSkip = skip
    m.nowPlayingNode.canLike = m.local
    m.sleepNode.canSkip = skip
    m.nowPlayingNode.song = song
    m.sleepNode.song = song
    ShareInfo()
    m.backdropNode.uri = song.art
    m.ready = Words(c, "paused") = "1"
    m.holdPause = false
    ' Always stopped first, so the player says "playing" afresh for the new song.
    m.playerNode.control = "stop"
    m.playerNode.content = content
    m.startAt = from
    Want(not m.ready)
    if not m.ready then m.playerNode.control = "play"
    ShowTime(from)
    if from > 0 and not m.ready then Seek(from)
    m.nowPlayingNode.note = ""
end sub

' Starts the song loaded: where it was made ready, or from the beginning.
sub Start()
    m.holdPause = false
    Want(true)
    m.playerNode.control = "play"
    if m.ready then
        m.ready = false
        if m.startAt > 0 then Seek(m.startAt)
    end if
end sub

' Whether music is meant to be playing: what the play button and the wave show.
sub Want(playing as Boolean)
    m.want = playing
    m.nowPlayingNode.playing = playing
    m.sleepNode.playing = playing
    Backdrop()
end sub

sub Pause()
    if not m.hasSong then return
    Want(false)
    if m.playerNode.state = "playing" then
        m.playerNode.control = "pause"
    else
        ' Still loading: paused as soon as it starts.
        m.holdPause = true
    end if
end sub

sub Unpause()
    if not m.hasSong then return
    s = m.playerNode.state
    m.holdPause = false
    if s = "paused" then
        Want(true)
        m.playerNode.control = "resume"
    else if s = "buffering" then
        Want(true)
    else if s <> "playing" then
        Start()
    end if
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
    if m.local or task.songNumber <> m.songNumber then return
    details = invalid
    if result <> invalid then
        if result.ok then details = result.data
    end if
    if GetInterface(details, "ifAssociativeArray") = invalid then
        print "[encore] the song's details couldn't be read"
        ' Known to have nothing: the screens stop waiting.
        if m.info = invalid then
            m.info = {}
            ShareInfo()
        end if
        return
    end if
    m.info = details
    ShareInfo()
    Shadow()
end sub

sub ShareInfo()
    info = m.info
    ' Not here yet.
    if info = invalid then info = { pending: true }
    m.nowPlayingNode.info = info
    m.queueNode.info = info
    m.sleepNode.info = info
end sub

sub onState()
    s = m.playerNode.state
    playing = s = "playing"
    TimingState(playing)
    if playing then
        m.beatNode.control = "start"
    else
        m.beatNode.control = "stop"
    end if
    print "[encore] player "; s
    if playing then
        m.nowPlayingNode.note = ""
        if m.holdPause then
            m.holdPause = false
            m.playerNode.control = "pause"
        else if not m.want then
            Want(true)
        end if
    else if s = "paused" then
        if m.want then Want(false)
    else if s = "error" then
        if BackToRelay() then return
        m.nowPlayingNode.note = "This song couldn't play on the TV"
    end if
    song = m.songNumber
    HistoryState(s)
    if m.local then
        LocalState(s)
    else if s = "finished" then
        PhoneSongEnded()
    end if
    ' Nothing took the finished song's place (a phone's next one is on its way).
    if (s = "finished" or s = "error") and m.local and song = m.songNumber then Want(false)
    ShowTime(Playhead())
end sub

sub Toggle()
    if m.want then Pause() else Unpause()
end sub

sub onNowPlayingAction()
    a = m.nowPlayingNode.action
    if a = "toggle" then
        Toggle()
    else if a = "previous" or a = "next" then
        Command(a)
    else if a = "like" then
        ToggleLike()
    else if a = "mode" then
        CycleMode()
    else if a = "queue" then
        ShareInfo()
        Raise(m.queueNode)
        m.queueNode.SetFocus(true)
    else if a = "sleep" then
        OpenSleep()
    end if
end sub

sub onQueueAction()
    a = m.queueNode.action
    if a <> "close" then Command(a)
    ' Moving and removing leave the queue open.
    if Left(a, 5) = "move/" or Left(a, 7) = "remove/" then return
    m.queueNode.visible = false
    FocusPage()
end sub

' --- Sleep mode. ---

sub OpenSleep()
    CloseOverlays()
    m.sleepNode.visible = true
    m.sleepNode.position = Playhead()
    m.sleepNode.playing = m.want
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
    HistoryIdle()
    minutes = Val(Saved("sleepafter", "0"))
    if minutes <= 0 or m.sleepNode.visible or not m.want then return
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
        ' The sleep timer ends this song's turn: choosing another tomorrow isn't a skip.
        EndPlay("endedBySystem")
        Pause()
    else
        Command(a)
    end if
end sub

' The remote's own keys, wherever the screen's focus is. Back goes up a page, and leaves
' the channel from Home.
function onKeyEvent(key as String, press as Boolean) as Boolean
    if key = "rewind" or key = "fastforward" then
        if not m.hasSong then return false
        if press then Held(key) else LetGo(key)
        return true
    end if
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
    else if key = "options" and m.page = "playing" and m.local then
        OpenMenu(CurrentSong())
    else
        return false
    end if
    return true
end function

' Rewind and fast forward: a press goes to the previous or next song, holding moves
' within this one.
sub Held(key as String)
    m.held = key
    m.moved = false
    m.holdNode.control = "stop"
    m.holdNode.duration = 0.45
    m.holdNode.control = "start"
end sub

sub onHold()
    if m.held = "" then return
    if not m.moved then
        m.moved = true
        m.target = Playhead()
        m.holdNode.control = "stop"
        m.holdNode.duration = 0.2
        m.holdNode.control = "start"
    end if
    stride = 5.0
    if m.held = "rewind" then stride = -5.0
    length = m.playerNode.duration
    if length <= 0 then length = m.length
    m.target = m.target + stride
    if length > 1 and m.target > length - 1 then m.target = length - 1
    if m.target < 0 then m.target = 0
    ShowTime(m.target)
end sub

sub LetGo(key as String)
    if m.held <> key then return
    m.held = ""
    m.holdNode.control = "stop"
    if m.moved then
        m.moved = false
        Seek(m.target)
    else if key = "fastforward" then
        if m.local or m.control <> "" then Command("next")
    else
        if m.local or m.control <> "" then Command("previous") else Seek(0)
    end if
end sub
