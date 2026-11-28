' The music server, for the TV on its own (mock-up 51, stage 2): what is kept on the
' Roku, and how a request is signed. Jellyfin 12 takes the token only in the
' Authorization header or the ApiKey parameter (core/encore-sources jellyfin/auth.rs).

function Saved(key as String, fallback = "" as String) as String
    section = CreateObject("roRegistrySection", "encore")
    if section.Exists(key) then return section.Read(key)
    return fallback
end function

sub Keep(key as String, value as String)
    section = CreateObject("roRegistrySection", "encore")
    section.Write(key, value)
    section.Flush()
end sub

sub Forget(keys as Object)
    section = CreateObject("roRegistrySection", "encore")
    for each key in keys
        section.Delete(key)
    end for
    section.Flush()
end sub

function SignedIn() as Boolean
    if Saved("server") = "" then return false
    return Saved("token") <> ""
end function

' This TV as the server's Devices page knows it: stable, and nothing personal.
function TvId() as String
    id = Saved("device")
    if id = "" then
        info = CreateObject("roDeviceInfo")
        id = "encore-roku-" + info.GetRandomUUID()
        Keep("device", id)
    end if
    return id
end function

function Escaped(text as String) as String
    transfer = CreateObject("roUrlTransfer")
    return transfer.Escape(text)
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
    return {
        kind: "song", id: id, title: Field(item, "Name"), subtitle: artist, artist: artist,
        album: Field(item, "Album"), albumId: album, ms: ms, art: CoverUrl(artId, 600),
        favourite: Favourite(item), number: Field(item, "IndexNumber")
    }
end function

' Anything the server lists, as a tile: an album, an artist, a playlist or a song.
function TileFrom(item as Object) as Object
    kind = Field(item, "Type")
    if kind = "Audio" then return SongFrom(item)
    id = Field(item, "Id")
    tile = { kind: "album", id: id, title: Field(item, "Name"), subtitle: Field(item, "AlbumArtist"), art: CoverUrl(id, 400), favourite: Favourite(item), year: Field(item, "ProductionYear") }
    if kind = "MusicArtist" then
        tile.kind = "artist"
        tile.subtitle = "Artist"
    else if kind = "Playlist" then
        tile.kind = "playlist"
        tile.subtitle = "Playlist"
    end if
    return tile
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
