// The queue and the playing modes, as the Roku channel does them (roku/components/Local.brs
// and Mix.brs). One button goes through the modes: in order, shuffle, Smart shuffle
// (shuffled, with a suggestion after every four songs), repeat this song, and Autoplay,
// which builds the playlist as it goes: the rest of what you were playing, with songs
// like it and songs you like mixed in, and more of both as it runs low.
import { findWhere, indexWhere, Random, shuffled } from "../core/util";
import { Song } from "../media/model";

export type Mode = "off" | "shuffle" | "smart" | "one" | "autoplay";

export const MODES: Mode[] = ["off", "shuffle", "smart", "one", "autoplay"];

export const MODE_WORDS: { [mode in Mode]: string } = {
  off: "Playing in order",
  shuffle: "Shuffle",
  smart: "Smart shuffle: shuffled, with suggestions",
  one: "Repeating this song",
  autoplay: "Autoplay: similar songs and ones you like",
};

/** What a play may say it was started from (the core's `StartedFrom`). */
export type From = "album" | "playlist" | "artist" | "songs" | "search" | "mix" | "autoplay" | "smartShuffle" | "queue" | "other";

export interface Source {
  from: From;
  context: string;
}

export interface Entry extends Song {
  /** The entry's own name: one song may wait twice. */
  key: string;
  /** Its place before any shuffling. */
  order: number;
  /** Added by Autoplay or suggested by Smart shuffle. */
  pick: boolean;
  from: From;
  context: string;
}

export interface Pool {
  like: Song[];
  byArtist: Song[];
  liked: Song[];
}

/** The most picks one top-up adds. */
const PICKS = 12;

/** Smart shuffle suggests one song after every this many of yours (as the core does). */
const SUGGEST_EVERY = 4;

function shuffling(mode: Mode): boolean {
  return mode === "shuffle" || mode === "smart";
}

export class Queue {
  songs: Entry[] = [];
  at = 0;
  mode: Mode = "off";
  private named = 0;

  constructor(private readonly random: Random = Math.random) {}

  current(): Entry | undefined {
    return this.songs[this.at];
  }

  upcoming(): Entry | undefined {
    return this.songs[this.at + 1];
  }

  /** How many wait after the current song. */
  left(): number {
    return Math.max(0, this.songs.length - this.at - 1);
  }

  placeOf(key: string): number {
    return indexWhere(this.songs, (s) => s.key === key);
  }

  private entry(song: Song, source: Source, pick: boolean): Entry {
    this.named += 1;
    const copy: { [key: string]: unknown } = {};
    const from = song as unknown as { [key: string]: unknown };
    Object.keys(from).forEach((k) => (copy[k] = from[k]));
    const entry = copy as unknown as Entry;
    entry.key = "q" + this.named;
    entry.order = this.named;
    entry.pick = pick;
    entry.from = source.from;
    entry.context = source.context;
    return entry;
  }

  /** A new queue, starting at `from`. */
  play(songs: Song[], from: number, source: Source): void {
    this.songs = songs.map((s) => this.entry(s, source, false));
    this.at = from >= 0 && from < this.songs.length ? from : 0;
    if (shuffling(this.mode)) this.shuffleRest();
  }

  /** Any of the songs first, then the rest in a new order. */
  playShuffled(songs: Song[], source: Source): void {
    this.mode = "off";
    this.play(songs, Math.floor(this.random() * songs.length), source);
    const first = this.songs[this.at];
    if (first) {
      const others = this.songs.filter((s) => s !== first);
      this.songs = [first].concat(shuffled(others, this.random));
      this.at = 0;
    }
    this.mode = "shuffle";
  }

  setMode(wanted: Mode): void {
    const before = this.mode;
    this.mode = wanted;
    if (before === wanted) return;
    if (before === "autoplay" || before === "smart") this.dropPicks();
    if (shuffling(before) && !shuffling(wanted)) this.unshuffle();
    if (shuffling(wanted) && !shuffling(before)) this.shuffleRest();
  }

  nextMode(): Mode {
    return MODES[(MODES.indexOf(this.mode) + 1) % MODES.length] as Mode;
  }

  private shuffleRest(): void {
    this.songs = this.songs.slice(0, this.at + 1).concat(shuffled(this.songs.slice(this.at + 1), this.random));
  }

  /** What is still to come, back in its own order. */
  private unshuffle(): void {
    const rest = this.songs.slice(this.at + 1).sort((a, b) => a.order - b.order);
    this.songs = this.songs.slice(0, this.at + 1).concat(rest);
  }

  /** The picks still to come leave with the mode that added them. */
  private dropPicks(): void {
    this.songs = this.songs.filter((s, i) => i <= this.at || !s.pick);
  }

  next(): boolean {
    if (this.at + 1 >= this.songs.length) return false;
    this.at += 1;
    return true;
  }

  back(): boolean {
    if (this.at <= 0) return false;
    this.at -= 1;
    return true;
  }

  jump(key: string): boolean {
    const n = this.placeOf(key);
    if (n < 0) return false;
    this.at = n;
    return true;
  }

  /** Takes a coming song out. */
  remove(key: string): boolean {
    const n = this.placeOf(key);
    if (n <= this.at) return false;
    this.songs.splice(n, 1);
    return true;
  }

  /** Moves a coming song one place up (-1) or down (1), among the coming ones. */
  move(key: string, step: -1 | 1): boolean {
    const n = this.placeOf(key);
    const to = n + step;
    if (n <= this.at || to <= this.at || to >= this.songs.length) return false;
    const entry = this.songs[n] as Entry;
    this.songs[n] = this.songs[to] as Entry;
    this.songs[to] = entry;
    return true;
  }

  /** After the current song (`next`) or at the end. */
  add(songs: Song[], source: Source, where: "next" | "end"): void {
    const added = songs.map((s) => this.entry(s, source, false));
    if (where === "end") {
      this.songs = this.songs.concat(added);
      return;
    }
    const now = this.current();
    // Kept next to the current song when shuffle is turned off.
    if (now) added.forEach((e, i) => (e.order = now.order + (i + 1) / (added.length + 1)));
    this.songs = this.songs.slice(0, this.at + 1).concat(added, this.songs.slice(this.at + 1));
  }

  /**
   * Mixes picks into the queue: after every two songs of your own, one pick, taking songs
   * like this one and liked songs in turn, and not the same artist twice running when
   * there is a choice. Once your own run out it is picks alone. Returns how many.
   */
  mix(pool: Pool): number {
    const song = this.current();
    if (!song) return 0;
    const have: { [id: string]: boolean } = {};
    this.songs.forEach((s) => (have["=" + s.id] = true));
    const similar = unheard(pool.like.concat(pool.byArtist), have);
    const liked = closest(unheard(pool.liked, have), song);
    const waiting = this.songs.slice(this.at + 1);
    // Songs already waiting that Autoplay added: this is a top-up behind them.
    const topUp = waiting.some((s) => s.pick);
    const own = topUp ? [] : waiting.slice();
    const mixed: Entry[] = topUp ? waiting.slice() : [];
    let artist = (mixed[mixed.length - 1] || song).artist;
    let picked = 0;
    let fromLiked = false;
    for (;;) {
      for (let taken = 0; taken < 2 && own.length > 0; taken++) {
        const entry = own.shift() as Entry;
        mixed.push(entry);
        artist = entry.artist;
      }
      let chosen: Song | undefined;
      if (picked < PICKS) {
        chosen = fromLiked ? takePick(liked, similar, artist, have) : takePick(similar, liked, artist, have);
        fromLiked = !fromLiked;
      }
      if (chosen) {
        const added = this.entry(chosen, { from: "autoplay", context: "" }, true);
        mixed.push(added);
        artist = added.artist;
        picked += 1;
      }
      if (own.length === 0 && !chosen) break;
    }
    if (picked > 0) this.songs = this.songs.slice(0, this.at + 1).concat(mixed);
    return picked;
  }

  /** Whether four of your songs wait in a row with no suggestion after them. */
  wantsSuggestion(): boolean {
    let run = 0;
    for (let i = this.at + 1; i < this.songs.length; i++) {
      const s = this.songs[i] as Entry;
      run = s.pick ? 0 : run + 1;
      if (run === SUGGEST_EVERY && !(this.songs[i + 1] && (this.songs[i + 1] as Entry).pick)) return true;
    }
    return false;
  }

  /**
   * Smart shuffle: puts one suggestion after every four coming songs that has none, taking
   * songs like this one and liked songs in turn. Returns how many.
   */
  suggest(pool: Pool): number {
    const song = this.current();
    if (!song) return 0;
    const have: { [id: string]: boolean } = {};
    this.songs.forEach((s) => (have["=" + s.id] = true));
    const similar = unheard(pool.like.concat(pool.byArtist), have);
    const liked = closest(unheard(pool.liked, have), song);
    const waiting = this.songs.slice(this.at + 1);
    const mixed: Entry[] = [];
    let run = 0;
    let picked = 0;
    for (let i = 0; i < waiting.length; i++) {
      const entry = waiting[i] as Entry;
      mixed.push(entry);
      run = entry.pick ? 0 : run + 1;
      if (run < SUGGEST_EVERY || picked >= PICKS || (waiting[i + 1] && (waiting[i + 1] as Entry).pick)) continue;
      const odd = picked % 2 === 1;
      const chosen = takePick(odd ? liked : similar, odd ? similar : liked, entry.artist, have);
      if (!chosen) continue;
      const added = this.entry(chosen, { from: "smartShuffle", context: "" }, true);
      // Keeps its place after this song while the order lasts.
      added.order = entry.order + 0.5;
      mixed.push(added);
      run = 0;
      picked += 1;
    }
    if (picked > 0) {
      this.songs = this.songs.slice(0, this.at + 1).concat(mixed);
    }
    return picked;
  }

  entryFor(id: string): Entry | undefined {
    return findWhere(this.songs, (s) => s.id === id);
  }
}

/** Songs not in the queue yet, each once. */
function unheard(songs: Song[], have: { [id: string]: boolean }): Song[] {
  const seen: { [id: string]: boolean } = {};
  return songs.filter((s) => {
    const k = "=" + s.id;
    if (have[k] || seen[k]) return false;
    seen[k] = true;
    return true;
  });
}

/** Liked songs, the ones nearest what is playing first: the same genre or artist, then any. */
function closest(songs: Song[], seed: Song): Song[] {
  const fits = (s: Song) => s.artist === seed.artist || s.genres.some((g) => seed.genres.indexOf(g) >= 0);
  return songs.filter(fits).concat(songs.filter((s) => !fits(s)));
}

/** The next pick from `first` (else from `second`), by another artist than the one before
 *  when one is there; it can't be picked again. */
function takePick(first: Song[], second: Song[], artist: string, have: { [id: string]: boolean }): Song | undefined {
  const lists = [first, second];
  for (let l = 0; l < lists.length; l++) {
    const songs = lists[l] as Song[];
    while (songs.length > 0 && have["=" + (songs[0] as Song).id]) songs.shift();
    if (songs.length === 0) continue;
    let at = 0;
    for (let i = 0; i < songs.length; i++) {
      const s = songs[i] as Song;
      if (s.artist !== artist && !have["=" + s.id]) {
        at = i;
        break;
      }
    }
    const song = songs.splice(at, 1)[0] as Song;
    have["=" + song.id] = true;
    return song;
  }
  return undefined;
}
