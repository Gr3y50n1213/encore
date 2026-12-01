// What the music server knows about a recap's songs, and their pictures. It starts as soon
// as Home shows the card, so the story has them when it opens; each arrival is told.
import { Song } from "../../media/model";
import { MediaServer } from "../../media/server";
import { Recap } from "../../recap/model";
import { Role, rgb, Seed, seedOf } from "../../recap/tones";
import { Pic } from "./art";

export interface Library {
  /** The recap's songs the server still has, by item. */
  songs: { [item: string]: Song };
  albumId: string;
  /** The top album's songs, for Play album. */
  albumSongs: Song[];
  /** The playlist's songs the server has, in its order. */
  playlist: Song[];
  ready: boolean;
}

export interface Pictures {
  /** The server's picture of the top artist, or a cover of theirs when it has none. */
  artist?: Pic;
  album?: Pic;
  /** Covers of the top songs, by item. */
  songs: { [item: string]: Pic };
  /** Album covers for the welcome and the time listened. */
  covers: Pic[];
  /** The colour each screen's own picture leads with. */
  seeds: { [role: string]: Seed };
  /** Everything that can be loaded has been. */
  ready: boolean;
}

const BIG = 1000;
const COVER = 640;
const SMALL = 192;
const COVERS = 5;
const SEED_SIDE = 48;

/** A picture's leading colour, from a small copy of it. */
function colourOf(image: HTMLImageElement): Seed | undefined {
  try {
    const canvas = document.createElement("canvas");
    canvas.width = canvas.height = SEED_SIDE;
    const to = canvas.getContext("2d");
    if (!to) return undefined;
    to.drawImage(image, 0, 0, SEED_SIDE, SEED_SIDE);
    const data = to.getImageData(0, 0, SEED_SIDE, SEED_SIDE).data;
    const pixels: number[] = [];
    // A see-through pixel (a logo on nothing) says nothing about the colour.
    for (let i = 0; i < data.length; i += 4) {
      if ((data[i + 3] as number) > 200) pixels.push(rgb(data[i] as number, data[i + 1] as number, data[i + 2] as number));
    }
    return seedOf(pixels);
  } catch (e) {
    return undefined;
  }
}

function image(url: string, readable: boolean): Promise<HTMLImageElement | undefined> {
  return new Promise((resolve) => {
    const img = new Image();
    if (readable) img.crossOrigin = "anonymous";
    img.onload = () => resolve(img);
    img.onerror = () => resolve(undefined);
    img.src = url;
  });
}

/** Loads a picture so that its pixels may be read; where the server doesn't allow that,
 *  only to be shown. Nothing when there is no picture. */
function picture(url: string): Promise<Pic | undefined> {
  if (url === "") return Promise.resolve(undefined);
  return image(url, true).then((read): Pic | Promise<Pic | undefined> => {
    if (read) return { url: url, image: read };
    // Another address, so the engine doesn't answer with the refusal it just kept.
    const plain = url + "&shown=1";
    return image(plain, false).then((shown) => (shown ? { url: plain } : undefined));
  });
}

export class RecapData {
  library: Library = { songs: {}, albumId: "", albumSongs: [], playlist: [], ready: false };
  pictures: Pictures = { songs: {}, covers: [], seeds: {}, ready: false };
  private listeners: Array<() => void> = [];
  private started = false;

  constructor(
    private readonly server: MediaServer,
    readonly recap: Recap,
  ) {}

  subscribe(listener: () => void): () => void {
    this.listeners.push(listener);
    return () => {
      this.listeners = this.listeners.filter((l) => l !== listener);
    };
  }

  private told(): void {
    this.listeners.slice().forEach((l) => l());
  }

  /** Asks once; a failure leaves what couldn't be loaded empty. */
  load(): void {
    if (this.started) return;
    this.started = true;
    const r = this.recap;
    const wanted: string[] = [];
    const want = (item: string) => {
      if (wanted.indexOf(item) < 0) wanted.push(item);
    };
    [r.artist, r.album].forEach((part) => {
      if (!part) return;
      want(part.item);
      if (part.song !== "") want(part.song);
    });
    if (r.songs) r.songs.top.forEach((s) => want(s.item));
    if (r.playlist) r.playlist.items.forEach(want);
    this.server.songs(wanted).then(
      (songs) => {
        const byItem: { [item: string]: Song } = {};
        songs.forEach((s) => (byItem[s.id] = s));
        const albumSong = r.album ? byItem[r.album.item] : undefined;
        const albumId = albumSong ? albumSong.albumId : "";
        const playlist: Song[] = [];
        (r.playlist ? r.playlist.items : []).forEach((item) => {
          const song = byItem[item];
          if (song) playlist.push(song);
        });
        const none = (): Song[] => [];
        return (albumId ? this.server.albumSongs(albumId).then(undefined, none) : Promise.resolve(none())).then((albumSongs) => {
          this.library = { songs: byItem, albumId: albumId, albumSongs: albumSongs, playlist: playlist, ready: true };
          this.told();
          return this.loadPictures();
        });
      },
      () => {
        // The server didn't answer: asked again the next time the story opens.
        this.started = false;
        this.library = { songs: {}, albumId: "", albumSongs: [], playlist: [], ready: true };
        this.told();
      },
    );
  }

  private cover(song: Song | undefined, width: number): string {
    return song ? this.server.cover(song.albumId || song.id, width) : "";
  }

  private loadPictures(): Promise<void> {
    const r = this.recap;
    const songs = this.library.songs;
    const keep = (role: Role, found: Pic) => {
      const colour = found.image ? colourOf(found.image) : undefined;
      if (colour) this.pictures.seeds[role] = colour;
    };
    const jobs: Array<Promise<void>> = [];
    const artist = r.artist;
    if (artist) {
      const theirs = songs[artist.item];
      jobs.push(
        this.server
          .creditedArtist(artist.item, artist.name)
          .then(
            (id) => (id ? picture(this.server.cover(id, BIG)) : undefined),
            () => undefined,
          )
          .then((photo) => photo || picture(this.cover(theirs, BIG)))
          .then((found) => {
            if (!found) return;
            this.pictures.artist = found;
            keep("artist", found);
            this.told();
          }),
      );
    }
    (r.songs ? r.songs.top : []).forEach((s, i) => {
      jobs.push(
        picture(this.cover(songs[s.item], i === 0 ? BIG : SMALL)).then((found) => {
          if (!found) return;
          this.pictures.songs[s.item] = found;
          if (i === 0) {
            keep("songs", found);
            keep("playlist", found);
          }
          this.told();
        }),
      );
    });
    if (r.album) {
      jobs.push(
        picture(this.cover(songs[r.album.item], BIG - 1)).then((found) => {
          if (!found) return;
          this.pictures.album = found;
          keep("album", found);
          this.told();
        }),
      );
    }
    // The albums whose covers fill the shapes, best loved first.
    const albums: Song[] = [];
    const seen: { [id: string]: boolean } = {};
    const consider = (item: string) => {
      const song = songs[item];
      if (!song || albums.length >= COVERS) return;
      const album = "=" + (song.albumId || song.id);
      if (!seen[album]) albums.push(song);
      seen[album] = true;
    };
    if (r.album) consider(r.album.item);
    if (r.songs) r.songs.top.forEach((s) => consider(s.item));
    this.library.playlist.forEach((s) => consider(s.id));
    jobs.push(
      Promise.all(albums.map((s) => picture(this.cover(s, COVER)))).then((found) => {
        const covers: Pic[] = [];
        found.forEach((p) => {
          if (p) covers.push(p);
        });
        this.pictures.covers = covers;
        this.told();
      }),
    );
    return Promise.all(jobs).then(() => {
      this.pictures.ready = true;
      this.told();
    });
  }

  /** The pictures the welcome and the time listened are made of, as many as there are. */
  collagePictures(): Pic[] {
    const p = this.pictures;
    const all = p.covers.slice();
    if (all.length < 4 && p.artist) all.push(p.artist);
    return all;
  }
}
