' The music server, for the TV on its own (mock-up 51, stage 2): what is kept on the
' Roku, and how a request is signed. Jellyfin 12 takes the token only in the
' Authorization header or the ApiKey parameter (core/encore-sources jellyfin/auth.rs).
'
' A Roku doesn't let the screen's thread use the registry, so what is kept is read once by
' main.brs into the global node's `kept`; a change there is written back by main.brs.
' Names are lower case: a node field may change their case.

function Saved(key as String, fallback = "" as String) as String
    kept = m.global.kept
    if kept <> invalid then
        if kept.DoesExist(key) then return kept[key]
    end if
    return fallback
end function

sub Keep(key as String, value as String)
    kept = m.global.kept
    kept[key] = value
    m.global.kept = kept
end sub

sub Forget(keys as Object)
    kept = m.global.kept
    for each key in keys
        kept.Delete(key)
    end for
    m.global.kept = kept
end sub

function SignedIn() as Boolean
    if Saved("server") = "" then return false
    return Saved("token") <> ""
end function

' This TV as the server's Devices page knows it: stable, and nothing personal
' (main.brs makes it up once).
function TvId() as String
    return Saved("device", "encore-roku")
end function

' For a URL. (roUrlTransfer's Escape isn't allowed on the screen's thread.)
function Escaped(text as String) as String
    return text.EncodeUriComponent()
end function

function AuthHeader() as String
    info = CreateObject("roDeviceInfo")
    name = info.GetFriendlyName()
    if name = "" then name = "Roku"
    header = "MediaBrowser Client=" + Chr(34) + "Encore" + Chr(34)
    header = header + ", Device=" + Chr(34) + Escaped(name) + Chr(34)
    header = header + ", DeviceId=" + Chr(34) + Escaped(TvId()) + Chr(34)
    header = header + ", Version=" + Chr(34) + "2.0.0" + Chr(34)
    token = Saved("token")
    if token <> "" then header = header + ", Token=" + Chr(34) + Escaped(token) + Chr(34)
    return header
end function

function CoverUrl(id as String, width as Integer) as String
    if id = "" then return ""
    return Saved("server") + "/Items/" + id + "/Images/Primary?maxWidth=" + width.ToStr() + "&quality=90"
end function

' The file as it is where the Roku can play it; the server turns anything else into MP3.
function SongUrl(id as String) as String
    url = Saved("server") + "/Audio/" + id + "/universal?userId=" + Escaped(Saved("user")) + "&deviceId=" + Escaped(TvId())
    url = url + "&container=mp3,aac,m4a%7Caac,m4a%7Calac,flac,wav&audioCodec=mp3&transcodingContainer=mp3&transcodingProtocol=http"
    if Saved("quality") = "smaller" then
        url = url + "&maxStreamingBitrate=192000&audioBitRate=192000"
    else
        url = url + "&maxStreamingBitrate=140000000"
    end if
    return url + "&ApiKey=" + Escaped(Saved("token"))
end function

function Field(item as Object, key as String) as String
    if item = invalid then return ""
    if not item.DoesExist(key) then return ""
    if item[key] = invalid then return ""
    if GetInterface(item[key], "ifToStr") = invalid then return ""
    return item[key].ToStr()
end function

function Favourite(item as Object) as Boolean
    if not item.DoesExist("UserData") then return false
    if item.UserData = invalid then return false
    if not item.UserData.DoesExist("IsFavorite") then return false
    return item.UserData.IsFavorite
end function

function ArtistOf(item as Object) as String
    artist = Field(item, "AlbumArtist")
    if item.DoesExist("Artists") then
        if item.Artists <> invalid then
            if item.Artists.Count() > 0 then artist = item.Artists.Join(", ")
        end if
    end if
    return artist
end function

' The artist that names the song on every device: the first credited, else the album's.
function KeyArtistOf(item as Object) as String
    if item.DoesExist("Artists") then
        if item.Artists <> invalid then
            if item.Artists.Count() > 0 then return item.Artists[0]
        end if
    end if
    return Field(item, "AlbumArtist")
end function

' The item's first artist, to go to: {id, name}.
function FirstArtist(item as Object) as Object
    for each key in ["AlbumArtists", "ArtistItems"]
        if item.DoesExist(key) then
            list = item[key]
            if list <> invalid and GetInterface(list, "ifArray") <> invalid then
                if list.Count() > 0 then return { id: Field(list[0], "Id"), name: Field(list[0], "Name") }
            end if
        end if
    end for
    return { id: "", name: "" }
end function

' A song as the player and the lists use it.
function SongFrom(item as Object) as Object
    id = Field(item, "Id")
    album = Field(item, "AlbumId")
    artId = album
    if artId = "" then artId = id
    ms = 0
    if item.DoesExist("RunTimeTicks") then
        if item.RunTimeTicks <> invalid then ms = Int(item.RunTimeTicks / 10000)
    end if
    artist = ArtistOf(item)
    first = FirstArtist(item)
    genres = []
    if item.DoesExist("Genres") then
        if item.Genres <> invalid and GetInterface(item.Genres, "ifArray") <> invalid then genres = item.Genres
    end if
    return {
        kind: "song", keyartist: KeyArtistOf(item), genres: genres, id: id, title: Field(item, "Name"), subtitle: artist, artist: artist,
        album: Field(item, "Album"), albumId: album, ms: ms, art: CoverUrl(artId, 600),
        favourite: Favourite(item), number: Field(item, "IndexNumber"),
        artistId: first.id, artistName: first.name
    }
end function

' Anything the server lists, as a tile: an album, an artist, a playlist or a song.
function TileFrom(item as Object) as Object
    kind = Field(item, "Type")
    if kind = "Audio" then return SongFrom(item)
    id = Field(item, "Id")
    tile = { kind: "album", id: id, title: Field(item, "Name"), subtitle: Field(item, "AlbumArtist"), art: CoverUrl(id, 400), favourite: Favourite(item), year: Field(item, "ProductionYear") }
    if kind = "MusicAlbum" then
        first = FirstArtist(item)
        tile.artistId = first.id
        tile.artistName = first.name
    end if
    if kind = "MusicArtist" then
        tile.kind = "artist"
        tile.subtitle = "Artist"
    else if kind = "Playlist" then
        tile.kind = "playlist"
        tile.subtitle = "Playlist"
        ' Drawn from its songs' covers; the server's picture often repeats one album.
        tile.art = ""
    end if
    return tile
end function

' A playlist's cover, as every Encore draws it: the first songs' covers of up to four
' different albums in the playlist's order. Four cells of a 2x2 mix (two albums give
' a b / b a, three a b / c a); one album's cover whole; none for an empty playlist.
function CoversOf(songs as Object) as Object
    firsts = FirstCovers(songs)
    if firsts.Count() = 2 then return [firsts[0], firsts[1], firsts[1], firsts[0]]
    if firsts.Count() = 3 then firsts.Push(firsts[0])
    return firsts
end function

' A mix's cover, as the phone draws it: four albums in quarters, else the first alone.
function MixCovers(songs as Object) as Object
    firsts = FirstCovers(songs)
    if firsts.Count() = 4 or firsts.Count() = 0 then return firsts
    return [firsts[0]]
end function

function FirstCovers(songs as Object) as Object
    seen = {}
    firsts = []
    for each song in songs
        album = song.albumId
        if album = "" then album = song.id
        if not seen.DoesExist(album) then
            seen[album] = true
            firsts.Push(song.art)
            if firsts.Count() = 4 then exit for
        end if
    end for
    return firsts
end function

' The reply's items as tiles; an empty list when there is none.
function TilesIn(data as Dynamic) as Object
    tiles = []
    if data = invalid then return tiles
    list = data
    if GetInterface(data, "ifAssociativeArray") <> invalid then
        if not data.DoesExist("Items") then return tiles
        list = data.Items
    end if
    if GetInterface(list, "ifArray") = invalid then return tiles
    for each item in list
        tiles.Push(TileFrom(item))
    end for
    return tiles
end function
