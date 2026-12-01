' The music the TV plays from its own sign-in (mock-up 51, stage 2): its queue, lyrics,
' favourites, and telling the server what is playing. Part of MainScene.

sub StartLocal()
    m.local = false
    m.songs = []
    m.at = 0
    m.reporting = ""
    m.named = 0
    m.lines = []
    ' Songs in a row that wouldn't play.
    m.errors = 0
    ' "off" (in order), "shuffle", "smart", "one" (repeat the song) or "autoplay".
    m.mode = "off"
    ' Words already fetched, by song.
    m.sung = {}
    m.mixing = false
end sub

' The songs as entries of the TV's queue: each with a name of its own (`key`).
function Entries(songs as Object) as Object
    list = []
    for each song in songs
        if song.kind = "song" then
            entry = Copied(song)
            m.named = m.named + 1
            entry.key = "t" + m.named.ToStr()
            if m.source <> invalid and not entry.DoesExist("from") then
                entry.from = m.source.from
                entry.context = m.source.context
            end if
            if not entry.DoesExist("quiet") then entry.quiet = false
            ' Its place before any shuffling.
            entry.order = m.named * 1.0
            entry.pick = false
            list.Push(entry)
        end if
    end for
    return list
end function

function PlaceOf(key as String) as Integer
    for i = 0 to m.songs.Count() - 1
        if m.songs[i].key = key then return i
    end for
    return -1
end function

function CurrentSong() as Object
    if m.at < 0 or m.at >= m.songs.Count() then return invalid
    return m.songs[m.at]
end function

sub PlayList(songs as Object, from as Integer)
    list = Entries(songs)
    m.source = invalid
    if list.Count() = 0 then return
    ' A phone that was playing here takes its music back, paused.
    if not m.local then
        if m.pending <> "" then TellAt(m.pending + "/" + Released())
        if m.control <> "" then m.released = m.control
        Tell(Released())
    else if m.lost <> "" then
        m.released = m.lost
        TellAt(m.lost + "/" + Released())
    end if
    ForgetLost()
    EndPhone()
    m.local = true
    m.songs = list
    m.at = from
    if m.at < 0 or m.at >= list.Count() then m.at = 0
    ' A mix on its way for the old queue is of no use to this one.
    m.mixing = false
    m.pool_ = invalid
    if Shuffling(m.mode) then ShuffleRest()
    PlayCurrent()
    if m.mode = "autoplay" or m.mode = "smart" then Mix()
end sub

' Shuffle on a page: any of its songs first, then the rest in a new order.
sub PlayShuffled(songs as Object)
    list = []
    for each song in songs
        if song.kind = "song" then list.Push(song)
    end for
    if list.Count() = 0 then return
    m.mode = "shuffle"
    Keep("mode", m.mode)
    ' Keep the page's order, to go back to when shuffle is turned off.
    m.mode = "off"
    PlayList(list, Rnd(list.Count()) - 1)
    first = m.songs[m.at]
    others = []
    for i = 0 to m.songs.Count() - 1
        if i <> m.at then others.Push(m.songs[i])
    end for
    mixed = Shuffled(others)
    m.songs = [first]
    m.songs.Append(mixed)
    m.at = 0
    m.mode = "shuffle"
    LocalInfo()
    Remember()
end sub

sub PlayCurrent()
    song = CurrentSong()
    if song = invalid then return
    ' A play still open was moved on from.
    EndPlay("skipped")
    m.theirs = ""
    StopReporting()
    ' Words fetched ahead are shown at once.
    m.lines = invalid
    if m.sung.DoesExist(song.id) then m.lines = m.sung[song.id]
    PlaySong({ url: SongUrl(song.id), title: song.title, artist: song.artist, album: song.album, art: song.art, ms: song.ms.ToStr() })
    LocalInfo()
    m.nowPlayingNode.liked = song.favourite
    if m.lines = invalid then Ask("/Audio/" + song.id + "/Lyrics", "onLyrics", song.id)
    Remember()
    if m.mode = "autoplay" and m.songs.Count() - m.at - 1 < 6 then Mix()
    if m.mode = "smart" then Mix()
end sub

' The queue, words and mode in the shape the screens read; the next song's cover and
' words are fetched ahead, so the change to it is smooth.
sub LocalInfo()
    queue = []
    for i = 0 to m.songs.Count() - 1
        song = m.songs[i]
        queue.Push({ id: song.key, title: song.title, artist: song.artist, ms: song.ms, auto: song.pick = true, suggested: Words(song, "from") = "smartShuffle" })
    end for
    following = invalid
    upcoming = invalid
    if m.at + 1 < m.songs.Count() then
        following = queue[m.at + 1]
        upcoming = m.songs[m.at + 1]
    end if
    info = { index: m.at, queue: queue, next: following, lyrics: [], mode: m.mode }
    if m.lines = invalid then info.pending = true else info.lyrics = m.lines
    m.info = info
    ShareInfo()
    if upcoming <> invalid then
        m.nowPlayingNode.upcoming = upcoming.art
        if not m.sung.DoesExist(upcoming.id) then Ask("/Audio/" + upcoming.id + "/Lyrics", "onLyrics", upcoming.id)
    end if
end sub

sub onLyrics(event as Object)
    result = event.GetData()
    lines = []
    if result.ok and result.data <> invalid then
        if result.data.DoesExist("Lyrics") then
            for each line in result.data.Lyrics
                ' Only lines with a time can be followed.
                if line.DoesExist("Start") then
                    if line.Start <> invalid then lines.Push({ ms: Int(line.Start / 10000), text: Field(line, "Text") })
                end if
            end for
        end if
    end if
    ' A song without any words answers "not found": known too. A server that didn't
    ' answer is asked again another time.
    if result.ok or result.code = 404 then
        if m.sung.Count() > 60 then m.sung = {}
        m.sung[result.tag] = lines
    end if
    song = CurrentSong()
    if not m.local or song = invalid then return
    if song.id <> result.tag or m.lines <> invalid then return
    m.lines = lines
    LocalInfo()
end sub

sub LocalCommand(what as String)
    if what = "next" then
        if m.at + 1 < m.songs.Count() then
            m.at = m.at + 1
            PlayCurrent()
        end if
    else if what = "previous" then
        if Playhead() > 3 or m.at = 0 then
            Seek(0)
        else
            m.at = m.at - 1
            PlayCurrent()
        end if
    else
        parts = what.Split("/")
        if parts.Count() < 2 then return
        n = PlaceOf(parts[1])
        if n < 0 then return
        if parts[0] = "jump" then
            m.at = n
            PlayCurrent()
        else if parts[0] = "remove" and n > m.at then
            m.songs.Delete(n)
            LocalInfo()
            Remember()
        else if parts[0] = "move" and parts.Count() = 3 and n > m.at then
            other = n + 1
            if parts[2] = "up" then other = n - 1
            if other > m.at and other < m.songs.Count() then
                kept = m.songs[n]
                m.songs[n] = m.songs[other]
                m.songs[other] = kept
                LocalInfo()
                Remember()
            end if
        end if
    end if
end sub

sub LocalState(state as String)
    if state = "playing" then
        m.errors = 0
        if m.reporting = "" then Report("start") else Report("progress")
    else if state = "paused" then
        Report("progress")
    else if state = "finished" then
        StopReporting()
        if m.mode = "one" then
            PlayCurrent()
        else if m.at + 1 < m.songs.Count() then
            m.at = m.at + 1
            PlayCurrent()
        end if
    else if state = "error" then
        StopReporting()
        ' Past a song that won't play, but not through a whole queue of them.
        m.errors = m.errors + 1
        if m.errors < 3 and m.at + 1 < m.songs.Count() then
            Toast("Skipped a song that couldn't play")
            m.at = m.at + 1
            PlayCurrent()
        end if
    end if
end sub

' --- Telling the server (its Devices page, play counts and "recently played"). ---

sub Report(kind as String)
    song = CurrentSong()
    if song = invalid or not SignedIn() then return
    path = "/Sessions/Playing"
    if kind = "start" then
        m.reporting = song.id
        m.reportNode.control = "start"
    else if kind = "progress" then
        path = "/Sessions/Playing/Progress"
    end if
    if m.reporting = "" then return
    Ask(path, "onReported", "", "POST", PlayingBody(m.reporting))
end sub

function PlayingBody(id as String) as String
    ' The server counts time in tenths of a microsecond: more than an Integer holds.
    ticks& = Int(Playhead() * 1000)
    ticks& = ticks& * 10000
    paused = m.playerNode.state = "paused"
    return FormatJson({ "ItemId": id, "PositionTicks": ticks&, "IsPaused": paused, "CanSeek": true, "PlayMethod": "DirectStream" })
end function

sub onReported(event as Object)
end sub

sub onReportTime()
    HistoryTick()
    if m.local and m.playerNode.state = "playing" then Report("progress")
end sub

sub StopReporting()
    m.reportNode.control = "stop"
    if m.reporting = "" then return
    Ask("/Sessions/Playing/Stopped", "onReported", "", "POST", PlayingBody(m.reporting))
    m.reporting = ""
end sub

' --- Starting again, favourites, shuffle and the menu. ---

' The last queue's song numbers, so "When Encore opens: Now Playing" can carry on.
sub Remember()
    first = m.at - 10
    if first < 0 then first = 0
    ids = []
    quiet = "no"
    for i = first to m.songs.Count() - 1
        if ids.Count() = 60 then exit for
        ids.Push(m.songs[i].id)
        if m.songs[i].quiet = true then quiet = "yes"
    end for
    Keep("queuequiet", quiet)
    Keep("queue", ids.Join(","))
    Keep("queueat", (m.at - first).ToStr())
end sub

sub ResumeQueue()
    ids = Saved("queue")
    if ids = "" then return
    Ask("/Items?" + Me() + "&Ids=" + ids, "onQueueBack", ids)
end sub

sub onQueueBack(event as Object)
    result = event.GetData()
    if m.hasSong then return
    byId = {}
    for each song in TilesIn(result.data)
        byId[song.id] = song
    end for
    ordered = []
    for each id in result.tag.Split(",")
        if byId.DoesExist(id) then ordered.Push(byId[id])
    end for
    if ordered.Count() = 0 then return
    if Saved("queuequiet") = "yes" then
        for each song in ordered
            song.quiet = true
        end for
    end if
    m.source = { from: "queue", context: "" }
    PlayList(ordered, Int(Val(Saved("queueat", "0"))))
    Go("playing")
end sub

' Jump back in: that album, from the song last played.
sub Resume(song as Object)
    if song.albumId = "" then
        m.source = { from: "history", context: "" }
        PlayList([song], 0)
        Go("playing")
        return
    end if
    Ask("/Items?" + Me() + "&ParentId=" + song.albumId + "&SortBy=ParentIndexNumber%2CIndexNumber%2CSortName", "onResumeAlbum", song.id)
end sub

sub onResumeAlbum(event as Object)
    result = event.GetData()
    songs = TilesIn(result.data)
    if songs.Count() = 0 then return
    from = 0
    for i = 0 to songs.Count() - 1
        if songs[i].id = result.tag then from = i
    end for
    m.source = { from: "album", context: "" }
    PlayList(songs, from)
    Go("playing")
end sub

function Shuffled(songs as Object) as Object
    list = []
    for each song in songs
        list.Push(song)
    end for
    for i = list.Count() - 1 to 1 step -1
        other = Rnd(i + 1) - 1
        kept = list[i]
        list[i] = list[other]
        list[other] = kept
    end for
    return list
end function

' What is still to come, in a new order.
sub ShuffleRest()
    if m.at + 2 > m.songs.Count() then return
    rest = []
    for i = m.at + 1 to m.songs.Count() - 1
        rest.Push(m.songs[i])
    end for
    mixed = Shuffled(rest)
    for i = 0 to mixed.Count() - 1
        m.songs[m.at + 1 + i] = mixed[i]
    end for
end sub

sub SetFavourite(item as Object, wanted as Boolean)
    method = "DELETE"
    if wanted then method = "POST"
    Ask("/UserFavoriteItems/" + item.id + "?" + Me(), "onReported", "", method)
    item.favourite = wanted
    for each song in m.songs
        if song.id = item.id then song.favourite = wanted
    end for
    song = CurrentSong()
    if m.local and song <> invalid then m.nowPlayingNode.liked = song.favourite
end sub

sub ToggleLike()
    song = CurrentSong()
    if song <> invalid then SetFavourite(song, not song.favourite)
end sub

sub FromMenu(what as String, item as Object)
    if what = "favourite" then
        SetFavourite(item, not (item.favourite = true))
    else if what = "album" then
        Show({ kind: "album", id: item.albumId, title: item.album, subtitle: item.artist, art: item.art, favourite: false })
    else if what = "artist" then
        Show(item)
    else if what = "artistpage" then
        Show({ kind: "artist", id: item.artistId, title: item.artistName, subtitle: "Artist", art: CoverUrl(item.artistId, 400), favourite: false })
    else if Left(what, 6) = "addto/" then
        AddToPlaylist(item, Mid(what, 7))
    else if what = "mix" then
        m.source = { from: "radio", context: "" }
        Ask("/Items/" + item.id + "/InstantMix?" + Me() + "&Limit=50", "onSongsFor", "play")
    else if item.kind = "song" then
        AddSongs([item], what)
    else if item.kind = "playlist" then
        Ask("/Playlists/" + item.id + "/Items?" + Me(), "onSongsFor", what)
    else
        Ask("/Items?" + Me() + "&ParentId=" + item.id + "&SortBy=ParentIndexNumber%2CIndexNumber%2CSortName", "onSongsFor", what)
    end if
end sub

' The * menu's "Add to playlist": the playlists, then the one chosen.
sub ChoosePlaylist()
    Ask("/Items?" + Me() + "&Recursive=true&IncludeItemTypes=Playlist&SortBy=SortName&Limit=100", "onPlaylists")
end sub

sub onPlaylists(event as Object)
    if not m.menuNode.visible then return
    lists = TilesIn(event.GetData().data)
    if lists.Count() = 0 then
        m.menuNode.visible = false
        BackFromMenu()
        Toast("There are no playlists to add to")
        return
    end if
    m.playlistNames = {}
    for each list in lists
        m.playlistNames[list.id] = list.title
    end for
    m.menuNode.playlists = lists
end sub

sub AddToPlaylist(item as Object, listId as String)
    name = "the playlist"
    if m.playlistNames <> invalid then
        if m.playlistNames.DoesExist(listId) then name = m.playlistNames[listId]
    end if
    Ask("/Playlists/" + listId + "/Items?" + Me() + "&ids=" + item.id, "onAdded", name, "POST")
end sub

sub onAdded(event as Object)
    result = event.GetData()
    if result.ok then
        Toast("Added to " + result.tag)
        m.homeNode.stale = true
        m.libraryNode.stale = true
    else
        Toast("The server didn't add it to " + result.tag)
    end if
end sub

sub onSongsFor(event as Object)
    result = event.GetData()
    songs = TilesIn(result.data)
    if songs.Count() > 0 then AddSongs(songs, result.tag)
end sub

' "play", "shuffle", "playnext" or "queue" these songs.
sub AddSongs(songs as Object, how as String)
    if how = "play" or how = "shuffle" or not m.hasSong then
        if how = "shuffle" then PlayShuffled(songs) else PlayList(songs, 0)
        Go("playing")
        return
    end if
    if not m.local and m.control <> "" then
        ' The queue is the phone's: it adds them (the TV does if the phone has gone).
        m.adding = { songs: songs, how: how }
        ids = []
        for each song in songs
            if song.kind = "song" and ids.Count() < 100 then ids.Push(song.id)
        end for
        where = "end"
        if how = "playnext" then where = "next"
        if ids.Count() > 0 then
            Command("add?server=" + Saved("serverid") + "&where=" + where + "&ids=" + ids.Join(","))
            Toast("Added to the queue")
        end if
        return
    end if
    m.source = { from: "queue", context: "" }
    added = Entries(songs)
    m.source = invalid
    at = m.songs.Count()
    if how = "playnext" then
        at = m.at + 1
        ' Keeps its place right after this song if shuffle is turned off.
        for i = 0 to added.Count() - 1
            added[i].order = m.songs[m.at].order + (i + 1) / 1000
        end for
    end if
    list = []
    for i = 0 to m.songs.Count()
        if i = at then
            for each song in added
                list.Push(song)
            end for
        end if
        if i < m.songs.Count() then list.Push(m.songs[i])
    end for
    m.songs = list
    LocalInfo()
    Remember()
    Toast("Added to the queue")
end sub

sub SignOut()
    LeaveEncore()
    StopReporting()
    Ask("/Sessions/Logout", "onSignedOut", "", "POST")
end sub

sub onSignedOut(event as Object)
    m.playerNode.control = "stop"
    m.hasSong = false
    m.local = false
    m.songs = []
    EndPhone()
    Forget(["token", "user", "username", "serverid", "queue", "queueat", "queuequiet"])
    m.back = []
    Open("setup")
end sub

' The server's own number: a phone's songs are played from here only when they are on it.
sub LearnServer()
    if Saved("serverid") = "" then Ask("/System/Info/Public", "onServerInfo")
end sub

sub onServerInfo(event as Object)
    result = event.GetData()
    if not result.ok or result.data = invalid then return
    id = Field(result.data, "Id")
    if id <> "" and SignedIn() then Keep("serverid", id)
end sub
