' The Encore companion server, for the TV on its own (ADR android-0014), part of
' MainScene. Once connected (Settings), what the TV plays joins the profile's history and
' the profile's mixes show on Home. The server applies the phone's privacy choices.
' Without a companion none of this does anything.
'
' The TV keeps the server's address and its own sign-in to it (a refresh key that changes
' at every use), and the plays not sent yet. Requests go one at a time, so the key is
' never used twice at once.

sub StartHistory()
    m.link = invalid
    m.jobs = []
    m.job = invalid
    ' The play being written down (invalid: none), and the time heard of it.
    m.play = invalid
    m.heard = 0
    m.hearing = false
    m.heardClock = CreateObject("roTimespan")
    ' Finished plays not sent yet.
    m.plays = []
    ' An entry a phone is writing down: the one playing when the TV took over.
    m.theirs = ""
    ' What the next queue was started from.
    m.source = invalid
    ' Settings' row: "", "looking", "checking", "found", "none", "nothing" (nothing at a
    ' typed address), "connecting", "confirm", or a failure.
    m.step = ""
    ' The typed address being looked at.
    m.typedAt = ""
    ' What the server last said: "ok", "waiting", "off", "learningOff", "private",
    ' "noList", "old", "away" or "".
    m.said = ""
    m.found = invalid
    m.connecting = invalid
    m.mixes = invalid
    m.mixClock = invalid
    m.ticks = 0
end sub

' What was kept from last time; a play the channel was closed on is finished now.
sub OpenHistory()
    if Saved("encoretoken") <> "" then
        m.link = { url: Saved("encoreurl"), name: Saved("encorename"), refresh: Saved("encoretoken"), access: "", device: Saved("encoreid"), current: true, dropped: false }
    end if
    kept = ParseJson(Saved("plays", "[]"))
    if kept <> invalid and GetInterface(kept, "ifArray") <> invalid then m.plays = kept
    unfinished = Saved("openplay")
    if unfinished <> "" then
        play = ParseJson(unfinished)
        Forget(["openplay"])
        if play <> invalid and m.link <> invalid then
            play["endReason"] = "endedBySystem"
            Queued(play)
        end if
    end if
    ShowEncore()
    SendPlays()
end sub

' --- Writing plays down. ---

' The player's state changed (before the queue moves on).
sub HistoryState(state as String)
    if state = "playing" then
        if m.local then
            if m.play = invalid then BeginPlay()
            if m.play <> invalid and not m.hearing then
                m.hearing = true
                m.heardClock.Mark()
            end if
        end if
    else
        Heard()
        if state = "finished" then
            EndPlay("finished")
        else if state = "error" then
            EndPlay("error")
        else if state = "paused" then
            SavePlay()
        end if
    end if
end sub

' Counts the time since the last count, and stops counting.
sub Heard()
    if not m.hearing then return
    m.heard = m.heard + m.heardClock.TotalMilliseconds()
    m.hearing = false
end sub

sub BeginPlay()
    if m.link = invalid or not SignedIn() then return
    song = CurrentSong()
    if song = invalid then return
    ' The phone writes down the song it had on; and a queue from a phone that isn't
    ' recording, or is someone else's, isn't written down here either.
    if song.key = m.theirs or song.quiet = true then return
    now = CreateObject("roDateTime")
    here = CreateObject("roDateTime")
    here.ToLocalTime()
    info = CreateObject("roDeviceInfo")
    artist = Words(song, "keyartist")
    if artist = "" then artist = Words(song, "artist")
    from = Words(song, "from")
    if from = "" then from = "songs"
    chosen = "user"
    if song.pick = true then
        if from <> "smartShuffle" then from = "autoplay"
        chosen = "app"
    else if from = "mix" then
        chosen = "app"
    end if
    m.play = {
        "id": info.GetRandomUUID(), "itemId": song.id, "title": song.title, "artist": artist,
        "album": Words(song, "album"), "mbid": Words(song, "mbid"), "durationMs": Int(Val(Words(song, "ms"))),
        "startedS": now.AsSeconds(), "startedMilli": now.GetMilliseconds(),
        "utcOffsetMinutes": (here.AsSeconds() - now.AsSeconds()) \ 60, "listenedMs": 0,
        "endReason": "endedBySystem", "startedFrom": from, "contextId": Words(song, "context"), "chosenBy": chosen
    }
    m.heard = 0
    m.hearing = false
    SavePlay()
    ' The song's MusicBrainz ID, which names it on every device, and its first artist.
    Ask("/Items?" + Me() + "&Ids=" + song.id + "&Fields=ProviderIds", "onPlayDetails", m.play["id"])
end sub

sub onPlayDetails(event as Object)
    result = event.GetData()
    if not result.ok or result.data = invalid then return
    if not result.data.DoesExist("Items") then return
    if result.data.Items.Count() = 0 then return
    item = result.data.Items[0]
    mbid = ""
    if item.DoesExist("ProviderIds") then
        if item.ProviderIds <> invalid then mbid = Field(item.ProviderIds, "MusicBrainzRecording")
    end if
    found = invalid
    if m.play <> invalid then
        if m.play["id"] = result.tag then found = m.play
    end if
    for each play in m.plays
        if play["id"] = result.tag then found = play
    end for
    if found = invalid or Field(item, "Id") <> found["itemId"] then return
    found["mbid"] = mbid
    artist = KeyArtistOf(item)
    if artist <> "" then found["artist"] = artist
    if m.play <> invalid then SavePlay()
end sub

' The play so far, kept in case the channel is closed on it.
sub SavePlay()
    if m.play = invalid then return
    so = m.heard
    if m.hearing then so = so + m.heardClock.TotalMilliseconds()
    m.play["listenedMs"] = so
    Keep("openplay", FormatJson(m.play))
end sub

' How the play ended: "finished", "skipped", "error", "handedOff" or "endedBySystem".
sub EndPlay(how as String)
    if m.play = invalid then return
    Heard()
    play = m.play
    m.play = invalid
    Forget(["openplay"])
    play["listenedMs"] = m.heard
    play["endReason"] = how
    m.heard = 0
    ' Only passed over: not a play.
    if how = "skipped" and play["listenedMs"] < 600 then return
    Queued(play)
    SendPlays()
end sub

sub Queued(play as Object)
    m.plays.Push(play)
    ' The Roku keeps little: the oldest go first.
    while m.plays.Count() > 20
        m.plays.Shift()
    end while
    Keep("plays", FormatJson(m.plays))
end sub

' Every ten seconds while the TV's own music plays.
sub HistoryTick()
    if m.hearing then SavePlay()
end sub

' Every fifteen seconds: plays still waiting are tried again each minute.
sub HistoryIdle()
    m.ticks = m.ticks + 1
    if m.ticks mod 4 = 0 then SendPlays()
end sub

sub SendPlays()
    if m.link = invalid or m.plays.Count() = 0 or Pending("plays") then return
    Send({ kind: "plays", method: "POST", path: "/tv/plays", body: FormatJson({ "plays": m.plays }) })
end sub

' --- Mixes. ---

sub RefreshMixes(anyway = false as Boolean)
    if m.link = invalid or Pending("mixes") then return
    if not anyway and m.mixClock <> invalid then
        if m.mixClock.TotalSeconds() < 300 then return
    end if
    m.mixClock = CreateObject("roTimespan")
    now = CreateObject("roDateTime")
    here = CreateObject("roDateTime")
    here.ToLocalTime()
    offset = (here.AsSeconds() - now.AsSeconds()) \ 60
    Send({ kind: "mixes", method: "GET", path: "/tv/mixes?utcOffsetMinutes=" + offset.ToStr(), body: "" })
end sub

sub TakeMixes(data as Object)
    m.mixes = []
    ids = []
    if data.DoesExist("mixes") then
        for each one in data.mixes
            items = []
            for each id in one["items"]
                if ValidId(id) and items.Count() < 60 then items.Push(id)
            end for
            if items.Count() > 0 and m.mixes.Count() < 12 then
                m.mixes.Push({ kind: "mix", id: Words(one, "id"), title: Words(one, "title"), subtitle: Words(one, "subtitle"), art: "", songIds: items, favourite: false })
                ids.Push(items[0])
            end if
        end for
    end if
    if ids.Count() = 0 then
        m.homeNode.mixes = []
        return
    end if
    ' Each mix wears its first song's album cover.
    Ask("/Items?" + Me() + "&Ids=" + ids.Join(","), "onMixCovers")
end sub

sub onMixCovers(event as Object)
    result = event.GetData()
    if m.link = invalid or m.mixes = invalid then return
    covers = {}
    for each song in TilesIn(result.data)
        covers[song.id] = song.art
    end for
    for each one in m.mixes
        if covers.DoesExist(one.songIds[0]) then one.art = covers[one.songIds[0]]
    end for
    m.homeNode.mixes = m.mixes
end sub

' --- Settings: connecting and disconnecting. ---

sub OnEncoreRow()
    if m.link <> invalid then
        if m.step = "confirm" then
            LeaveEncore()
        else
            m.step = "confirm"
        end if
    else if m.step = "found" then
        m.step = "connecting"
        info = CreateObject("roDeviceInfo")
        name = info.GetFriendlyName()
        if name = "" then name = "Roku"
        body = { "server_id": Saved("serverid"), "media_token": Saved("token"), "device_id": TvId(), "device_name": Left(name, 100), "platform": "roku" }
        link = { url: "", name: m.found.name, refresh: "", access: "", device: "", current: false, dropped: false }
        m.connecting = link
        Send({ kind: "connect", method: "POST", path: "/auth/exchange", body: FormatJson(body), urls: m.found.urls }, link)
    else if m.step <> "looking" and m.step <> "checking" and m.step <> "connecting" then
        m.step = "looking"
        m.finderOfEncore = CreateObject("roSGNode", "FindCompanion")
        m.finderOfEncore.ObserveField("done", "onEncoreFound")
        m.finderOfEncore.control = "RUN"
    end if
    ShowEncore()
end sub

sub onEncoreFound()
    if m.step <> "looking" then return
    found = m.finderOfEncore.found
    if found = invalid or found.Count() = 0 then
        m.step = "none"
    else
        m.found = found[0]
        m.step = "found"
    end if
    ShowEncore()
end sub

' An address typed in Settings. Asked what it is first: nothing is sent there until the
' row is pressed again, as with a server the search found.
sub OnEncoreAddress(typed as String)
    if m.link <> invalid or m.step = "connecting" then return
    address = typed.Trim()
    if address = "" then return
    if Instr(1, address, "://") = 0 then address = "http://" + address
    while Right(address, 1) = "/"
        address = Left(address, Len(address) - 1)
    end while
    shaped = CreateObject("roRegex", "^https?://[^@\s?#]+$", "i")
    m.found = invalid
    m.typedAt = address
    if not shaped.IsMatch(address) then
        m.step = "nothing"
    else
        m.step = "checking"
        Send({ kind: "check", method: "GET", path: "/health", body: "", urls: [] }, { url: address, name: "", refresh: "", access: "", device: "", current: false, dropped: false })
    end if
    ShowEncore()
end sub

' What answered at a typed address.
sub Checked(link as Object, result as Object)
    ' Another address, or another way, meanwhile.
    if m.step <> "checking" or link.url <> m.typedAt then return
    if result.ok and Words(result.data, "core_version") <> "" then
        m.found = { name: "your Encore server", urls: [link.url] }
        m.step = "found"
    else
        m.step = "nothing"
    end if
    ShowEncore()
end sub

' Leaving Settings drops a half-made choice.
sub ForgetEncoreStep()
    if m.step = "confirm" or m.step = "found" or m.step = "none" or m.step = "nothing" or m.step = "checking" then m.step = ""
    ShowEncore()
end sub

' Disconnect, and Sign out: what waits is sent, this TV is removed from the server, and
' nothing of the sign-in is kept here.
sub LeaveEncore()
    EndPlay("endedBySystem")
    link = m.link
    m.link = invalid
    m.step = ""
    m.said = ""
    if m.connecting <> invalid then m.connecting.dropped = true
    if link <> invalid then
        link.current = false
        body = ""
        if m.plays.Count() > 0 then body = FormatJson({ "plays": m.plays })
        Send({ kind: "leave", method: "DELETE", path: "/devices/" + link.device + "?leave=true", body: body }, link)
    end if
    m.plays = []
    m.mixes = []
    m.homeNode.mixes = []
    Forget(["encoreurl", "encorename", "encoretoken", "encoreid", "plays", "openplay"])
    ShowEncore()
end sub

sub ShowEncore()
    value = "Connect"
    about = "Plays on this TV join your history, and your mixes show on Home"
    if m.link <> invalid then
        value = "On"
        about = "Connected to " + m.link.name + ". Plays on this TV go into your history."
        if m.said = "waiting" then about = "Waiting for your phone: update Encore on it and open it once. Plays wait here."
        if m.said = "learningOff" then about = "Learn from my listening is off on your phone, so plays here aren't kept."
        if m.said = "private" then about = "Private listening is on on your phone, so plays here aren't kept."
        if m.said = "off" then about = "Sync listening to my server is off on your phone, so plays here aren't kept."
        if m.said = "noList" then about = "Connected. Mixes appear once your phone has synced its library."
        if m.said = "old" then about = "Update the Encore server to record plays and show mixes here."
        if m.said = "away" then about = m.link.name + " doesn't answer. Plays wait on this TV."
        if m.step = "confirm" then
            value = "Disconnect?"
            about = "Press OK again to stop recording plays and showing mixes on this TV."
        end if
    else if m.step = "looking" then
        value = "Looking…"
        about = "Looking for your Encore server on this network"
    else if m.step = "found" then
        value = "OK to connect"
        about = "Found " + m.found.name + " at " + m.found.urls[0]
    else if m.step = "connecting" then
        value = "Connecting…"
    else if m.step = "none" then
        value = "Search again"
        about = "No Encore server answered. It runs on a computer beside your music server."
    else if m.step = "refused" then
        value = "Search again"
        about = "The server refused this TV. Check it serves your music server, and remove this TV from Devices."
    else if m.step = "failed" then
        value = "Search again"
        about = "Connecting didn't work. Check that the Encore server is up to date and running."
    else if m.step = "signedout" then
        about = "This TV was signed out from another device."
    else if m.step = "checking" then
        value = "Looking…"
        about = "Looking for an Encore server at " + m.typedAt
    else if m.step = "nothing" then
        value = "Search again"
        about = "No Encore server answered at " + m.typedAt
    end if
    ' The keyboard starts with the usual place: the music server's computer, port 8097.
    suggest = ""
    host = CreateObject("roRegex", "^https?://([^/:]+)", "i").Match(Saved("server"))
    if host.Count() > 1 then suggest = host[1] + ":8097"
    m.settingsNode.encore = { value: value, about: about, linked: m.link <> invalid, suggest: suggest }
end sub

' --- One request at a time. ---

sub Send(job as Object, link = invalid as Object)
    if link = invalid then link = m.link
    if link = invalid then return
    job.link = link
    m.jobs.Push(job)
    Pump()
end sub

function Pending(kind as String) as Boolean
    if m.job <> invalid then
        if m.job.kind = kind then return true
    end if
    for each job in m.jobs
        if job.kind = kind then return true
    end for
    return false
end function

sub Pump()
    if m.job <> invalid or m.jobs.Count() = 0 then return
    m.job = m.jobs.Shift()
    link = m.job.link
    urls = []
    if m.job.kind = "connect" then urls = m.job.urls
    m.companionTask = CreateObject("roSGNode", "Companion")
    m.companionTask.request = { kind: m.job.kind, method: m.job.method, path: m.job.path, body: m.job.body, urls: urls, url: link.url, refresh: link.refresh, access: link.access }
    m.companionTask.ObserveField("result", "onCompanion")
    m.companionTask.control = "RUN"
end sub

sub onCompanion(event as Object)
    result = event.GetData()
    job = m.job
    if job = invalid then return
    m.job = invalid
    link = job.link
    ' The key changes at every use: the new one is kept at once.
    link.access = result.access
    if result.refresh <> "" then
        link.refresh = result.refresh
        if link.current then Keep("encoretoken", link.refresh)
    end if
    print "[encore] companion "; job.kind; " "; result.code
    if job.kind = "connect" then
        Connected(link, result)
    else if job.kind = "check" then
        Checked(link, result)
    else if link.current then
        if result.signedOut then
            ' Signed out from another device.
            m.link = invalid
            link.current = false
            m.plays = []
            m.homeNode.mixes = []
            m.step = "signedout"
            Forget(["encoreurl", "encorename", "encoretoken", "encoreid", "plays", "openplay"])
        else if result.code = 404 then
            m.said = "old"
        else if not result.ok or result.data = invalid then
            m.said = "away"
        else
            m.said = Words(result.data, "state")
            if job.kind = "plays" then
                Sent(result.data)
            else
                TakeMixes(result.data)
            end if
        end if
        ShowEncore()
    end if
    Pump()
end sub

sub Sent(data as Object)
    if not data.DoesExist("accepted") then return
    done = {}
    for each id in data.accepted
        done[id] = true
    end for
    still = []
    for each play in m.plays
        if not done.DoesExist(play["id"]) then still.Push(play)
    end for
    m.plays = still
    if still.Count() = 0 then Forget(["plays"]) else Keep("plays", FormatJson(still))
    print "[encore] plays sent, "; still.Count(); " waiting"
end sub

sub Connected(link as Object, result as Object)
    ' Signed out on the TV while this was on its way.
    if link.dropped = true or not SignedIn() then return
    m.connecting = invalid
    if not result.ok or result.refresh = "" then
        m.step = "failed"
        if result.code = 403 then m.step = "refused"
        ShowEncore()
        return
    end if
    link.url = result.url
    link.device = result.device
    link.current = true
    m.link = link
    m.step = ""
    m.said = ""
    Keep("encoreurl", link.url)
    Keep("encorename", link.name)
    Keep("encoretoken", link.refresh)
    Keep("encoreid", link.device)
    ShowEncore()
    RefreshMixes(true)
end sub
