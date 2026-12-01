// A song, album, artist, playlist or mix as the player shows it, from what the server sent.
import { list, num, obj, str } from "../core/util";

export interface Song {
  kind: "song";
  id: string;
  title: string;
  /** Everyone credited, as shown. */
  artist: string;
  /** The first credited artist, else the album artist: what names the song on every device. */
  keyArtist: string;
  album: string;
  albumId: string;
  artistId: string;
  ms: number;
  art: string;
  favourite: boolean;
  number: number;
  genres: string[];
  /** Its entry in the playlist it was listed from, for moving it. */
  entryId?: string;
  /** The MusicBrainz recording ID, when the server has one. */
  mbid: string;
}

export interface Card {
  kind: "album" | "artist" | "playlist" | "mix";
  id: string;
  title: string;
  subtitle: string;
  art: string;
  favourite: boolean;
  artistId: string;
  /** A mix's songs. */
  songIds?: string[];
}

export type Item = Song | Card;

export type Cover = (id: string, width: number) => string;

/** An ID as the media servers make them; anything else never goes into an address. */
export function validId(id: string): boolean {
  return /^[A-Za-z0-9_-]{1,64}$/.test(id);
}

function firstArtistId(item: { [key: string]: unknown }): string {
  const from = ["AlbumArtists", "ArtistItems"];
  for (let i = 0; i < from.length; i++) {
    const id = str(obj(list(item[from[i] as string])[0]).Id);
    if (validId(id)) return id;
  }
  return "";
}

function strings(value: unknown): string[] {
  return list(value)
    .map(str)
    .filter((s) => s !== "");
}

export function songFrom(raw: unknown, cover: Cover): Song {
  const item = obj(raw);
  const id = str(item.Id);
  const albumId = validId(str(item.AlbumId)) ? str(item.AlbumId) : "";
  const credited = strings(item.Artists);
  const albumArtist = str(item.AlbumArtist);
  const entryId = str(item.PlaylistItemId);
  return {
    kind: "song",
    id: id,
    title: str(item.Name),
    artist: credited.length > 0 ? credited.join(", ") : albumArtist,
    keyArtist: credited[0] || albumArtist,
    album: str(item.Album),
    albumId: albumId,
    artistId: firstArtistId(item),
    ms: Math.floor(num(item.RunTimeTicks) / 10000),
    art: cover(albumId || id, 600),
    favourite: obj(item.UserData).IsFavorite === true,
    number: num(item.IndexNumber),
    genres: strings(item.Genres),
    entryId: validId(entryId) ? entryId : undefined,
    mbid: str(obj(item.ProviderIds).MusicBrainzRecording),
  };
}

export function itemFrom(raw: unknown, cover: Cover): Item {
  const item = obj(raw);
  const type = str(item.Type);
  if (type === "Audio") return songFrom(raw, cover);
  const id = str(item.Id);
  const kind = type === "MusicArtist" ? "artist" : type === "Playlist" ? "playlist" : "album";
  return {
    kind: kind,
    id: id,
    title: str(item.Name),
    subtitle: kind === "artist" ? "Artist" : kind === "playlist" ? "Playlist" : str(item.AlbumArtist),
    // A playlist is drawn from its songs' covers; the server's picture of it often
    // repeats one album.
    art: kind === "playlist" ? "" : cover(id, 400),
    favourite: obj(item.UserData).IsFavorite === true,
    artistId: firstArtistId(item),
  };
}

/**
 * A playlist's cover, as every Encore draws it: the first songs' covers of up to four
 * different albums in the playlist's order. Four cells of a 2x2 mix (two albums give
 * a b / b a, three a b / c a); one album's cover whole; none for an empty playlist.
 */
export function coversOf(songs: Song[]): string[] {
  const seen: { [id: string]: boolean } = {};
  const firsts: string[] = [];
  for (let i = 0; i < songs.length && firsts.length < 4; i++) {
    const song = songs[i] as Song;
    const album = "=" + (song.albumId || song.id);
    if (seen[album]) continue;
    seen[album] = true;
    firsts.push(song.art);
  }
  const a = firsts[0] as string;
  const b = firsts[1] as string;
  if (firsts.length === 2) return [a, b, b, a];
  if (firsts.length === 3) return firsts.concat(a);
  return firsts;
}

/** The items of a reply: `{Items: [...]}` or a bare list. Items without a usable ID are left out. */
export function itemsIn(data: unknown, cover: Cover): Item[] {
  const raw = Array.isArray(data) ? (data as unknown[]) : list(obj(data).Items);
  return raw.filter((r) => validId(str(obj(r).Id))).map((r) => itemFrom(r, cover));
}

export function songsOnly(items: Item[]): Song[] {
  return items.filter((i): i is Song => i.kind === "song");
}
