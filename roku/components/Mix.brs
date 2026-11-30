' The playing modes, part of MainScene. One button goes through them: in order, shuffle,
' repeat this song, and Autoplay, which builds the playlist as it goes: the rest of what
' you were playing, with songs like it and songs you like mixed in, and more of both as
' it runs low.

sub CycleMode()
    now = m.mode
    if not m.local then now = Words(m.info, "mode")
    order = ["off", "shuffle", "one", "autoplay"]
    at = 0
    for i = 0 to order.Count() - 1
        if order[i] = now then at = i
    end for
    wanted = order[(at + 1) mod order.Count()]
    if m.local then
        SetMode(wanted)
    else
        ' The phone's queue: it does it, and says so with the next details.
        Command("mode/" + wanted)
        if m.info <> invalid then
            m.info.mode = wanted
            ShareInfo()
        end if
    end if
    says = { off: "Playing in order", shuffle: "Shuffle", one: "Repeating this song", autoplay: "Autoplay: similar songs and ones you like" }
    Toast(says[wanted])
end sub

sub SetMode(wanted as String)
    before = m.mode
    m.mode = wanted
    Keep("mode", wanted)
    if before = "shuffle" and wanted <> "shuffle" then Unshuffle()
    if before = "autoplay" and wanted <> "autoplay" then DropPicks()
    if wanted = "shuffle" then ShuffleRest()
    LocalInfo()
    Remember()
    if wanted = "autoplay" then Mix()
end sub

' What is still to come, back in its own order.
sub Unshuffle()
    if m.at + 2 > m.songs.Count() then return
    rest = []
    for i = m.at + 1 to m.songs.Count() - 1
        rest.Push(m.songs[i])
    end for
    rest.SortBy("order")
    for i = 0 to rest.Count() - 1
        m.songs[m.at + 1 + i] = rest[i]
    end for
end sub

' Autoplay's picks still to come leave with it.
sub DropPicks()
    for i = m.songs.Count() - 1 to m.at + 1 step -1
        if m.songs[i].pick = true then m.songs.Delete(i)
    end for
end sub

' Gathers what to pick from: songs like this one (the server's instant mix), more by its
' artist, and songs marked as liked.
sub Mix()
    if m.mode <> "autoplay" or not m.local or m.mixing then return
    song = CurrentSong()
    if song = invalid or not SignedIn() then return
    m.mixing = true
    m.pool_ = { seed: song.id, left: 3, like: [], byArtist: [], liked: [] }
    Ask("/Items/" + song.id + "/InstantMix?" + Me() + "&Limit=40&Fields=Genres", "onAlike", song.id)
    Ask("/Items?" + Me() + "&Recursive=true&IncludeItemTypes=Audio&Filters=IsFavorite&SortBy=Random&Limit=60&Fields=Genres", "onLikedSongs", song.id)
    artist = Field(song, "artistId")
    if artist = "" then
        Gathered()
    else
        Ask("/Items?" + Me() + "&Recursive=true&IncludeItemTypes=Audio&ArtistIds=" + artist + "&SortBy=Random&Limit=20&Fields=Genres", "onByArtist", song.id)
    end if
end sub

sub onAlike(event as Object)
    Gather("like", event.GetData())
end sub

sub onLikedSongs(event as Object)
    Gather("liked", event.GetData())
end sub

sub onByArtist(event as Object)
    Gather("byArtist", event.GetData())
end sub

sub Gather(which as String, result as Object)
    if m.pool_ = invalid or result.tag <> m.pool_.seed then return
    if result.ok then m.pool_[which] = TilesIn(result.data)
    Gathered()
end sub

sub Gathered()
    m.pool_.left = m.pool_.left - 1
    if m.pool_.left = 0 then BuildMix()
end sub

' Mixes picks into the queue: after every two songs of your own, one pick, taking songs
' like this one and liked songs in turn, and not the same artist twice running when
' there is a choice. Once your own run out it is picks alone.
sub BuildMix()
    m.mixing = false
    found = m.pool_
    m.pool_ = invalid
    song = CurrentSong()
    if m.mode <> "autoplay" or not m.local or song = invalid then return
    have = {}
    for each one in m.songs
        have[one.id] = true
    end for
    similar = Unheard(found.like, have)
    similar.Append(Unheard(found.byArtist, have))
    liked = Closest(Unheard(found.liked, have), song)
    ' Songs already waiting that Autoplay added: this is a top-up behind them.
    waiting = []
    topUp = false
    for i = m.at + 1 to m.songs.Count() - 1
        waiting.Push(m.songs[i])
        if m.songs[i].pick = true then topUp = true
    end for
    own = []
    mixed = []
    if topUp then mixed.Append(waiting) else own.Append(waiting)
    artist = song.artist
    if mixed.Count() > 0 then artist = mixed[mixed.Count() - 1].artist
    picked = 0
    fromLiked = false
    while true
        taken = 0
        while own.Count() > 0 and taken < 2
            entry = own.Shift()
            mixed.Push(entry)
            artist = entry.artist
            taken = taken + 1
        end while
        chosen = invalid
        if picked < 12 then
            if fromLiked then chosen = TakePick(liked, similar, artist, have) else chosen = TakePick(similar, liked, artist, have)
            fromLiked = not fromLiked
        end if
        if chosen <> invalid then
            added = Entries([chosen])
            if added.Count() > 0 then
                added[0].pick = true
                mixed.Push(added[0])
                artist = added[0].artist
                picked = picked + 1
            end if
        end if
        if own.Count() = 0 and chosen = invalid then exit while
    end while
    if picked = 0 then
        if m.songs.Count() - m.at - 1 = 0 then Toast("Autoplay found no more songs")
        return
    end if
    kept = []
    for i = 0 to m.at
        kept.Push(m.songs[i])
    end for
    kept.Append(mixed)
    m.songs = kept
    LocalInfo()
    Remember()
    ' The last song ended while this was on its way: on to the first pick.
    if m.playerNode.state = "finished" and m.at + 1 < m.songs.Count() then
        m.at = m.at + 1
        PlayCurrent()
    end if
end sub

' Songs not in the queue yet, each once.
function Unheard(songs as Object, have as Object) as Object
    list = []
    seen = {}
    for each song in songs
        if song.kind = "song" then
            if not have.DoesExist(song.id) and not seen.DoesExist(song.id) then
                seen[song.id] = true
                list.Push(song)
            end if
        end if
    end for
    return list
end function

' Liked songs, the ones nearest what is playing first: the same genre, then the same
' artist, then any.
function Closest(songs as Object, seed as Object) as Object
    kinds = {}
    if seed.DoesExist("genres") and seed.genres <> invalid then
        for each genre in seed.genres
            kinds[genre] = true
        end for
    end if
    near = []
    others = []
    for each song in songs
        fits = song.artist = seed.artist
        if song.DoesExist("genres") and song.genres <> invalid then
            for each genre in song.genres
                if kinds.DoesExist(genre) then fits = true
            end for
        end if
        if fits then near.Push(song) else others.Push(song)
    end for
    near.Append(others)
    return near
end function

' The next pick from `first` (else from `second`), by another artist than the one before
' when one is there; it can't be picked again.
function TakePick(first as Object, second as Object, artist as String, have as Object) as Dynamic
    for each list in [first, second]
        while list.Count() > 0 and have.DoesExist(list[0].id)
            list.Delete(0)
        end while
        if list.Count() > 0 then
            at = 0
            for i = 0 to list.Count() - 1
                if list[i].artist <> artist and not have.DoesExist(list[i].id) then
                    at = i
                    exit for
                end if
            end for
            song = list[at]
            list.Delete(at)
            have[song.id] = true
            return song
        end if
    end for
    return invalid
end function
