// What plays: the audio element, the queue, words, the sleep timer, playback reports to
// the music server and the record kept for the companion.
import { readJson, Store, writeJson } from "../core/storage";
import { list, num, obj, str } from "../core/util";
import { End, PlayLog } from "../history/playlog";
import { Line } from "../media/lyrics";
import { Song } from "../media/model";
import { MediaServer } from "../media/server";
import { Entry, Mode, MODE_WORDS, MODES, Pool, Queue, Source } from "./queue";

/** What changed: the song, whether it plays, the time, the queue, the words or the volume. */
export type Change = "song" | "state" | "time" | "queue" | "words" | "volume";

/** The part of an audio element the player uses (a test gives a stand-in). */
export interface Sound {
  src: string;
  currentTime: number;
  readonly duration: number;
  /** The parts that can be jumped to. */
  readonly seekable?: { length: number; start(i: number): number; end(i: number): number };
  readonly paused: boolean;
  readonly ended: boolean;
  volume: number;
  muted: boolean;
  play(): unknown;
  pause(): void;
  load(): void;
  removeAttribute(name: string): void;
  addEventListener(name: string, listener: () => void): void;
}

export interface PlayerParts {
  sound: Sound;
  server: MediaServer;
  log: PlayLog;
  store: Store;
  /** What this device plays as it is. */
  containers: string[];
  smaller(): boolean;
  say(message: string): void;
  /** A play is waiting for the companion. */
  played(): void;
  now(): number;
}

/** The sleep timer fades out over its last ten seconds (plan section 24). */
const FADE_MS = 10000;

export type SleepTimer = { kind: "off" } | { kind: "at"; at: number } | { kind: "end" };

const QUEUE = "queue";
const REPORT_MS = 10000;
const KEPT_SONGS = 300;
const VOLUME = "volume";

export class Player {
  readonly queue = new Queue();
  /** The current song's words; null while on their way. */
  lines: Line[] | null = null;
  /** What is asked for: playing or paused. The sound may still be on its way. */
  wanted = false;
  loading = false;
  sleep: SleepTimer = { kind: "off" };
  /** The volume the listener had, while the sleep timer is fading it down. */
  private faded: number | null = null;

  private listeners: Array<(change: Change) => void> = [];
  /** Where the sound's own time starts in the song (a converted stream started partway). */
  private base = 0;
  /** Where to go once the sound knows its length. */
  private startAt = 0;
  /** Whether the sound holds the current song. */
  private loaded = false;
  private reporting = "";
  private reported = 0;
  private saved = 0;
  private errors = 0;
  private words: { [id: string]: Line[] } = {};
  private asked: { [id: string]: boolean } = {};
  private mixing = false;
  /** The last song ended while Autoplay was still gathering. */
  private waiting = false;
  private stopped = false;
  /** Music that was playing when something borrowed the sound, and is owed it back. */
  private owes = false;

  constructor(private readonly parts: PlayerParts) {
    const sound = parts.sound;
    const kept = obj(readJson(parts.store, VOLUME));
    if (typeof kept.level === "number") sound.volume = Math.max(0, Math.min(1, num(kept.level)));
    if (kept.muted === true) sound.muted = true;
    sound.addEventListener("playing", () => this.onPlaying());
    sound.addEventListener("pause", () => this.onPause());
    sound.addEventListener("waiting", () => {
      if (!this.loaded) return;
      this.loading = true;
      parts.log.silent();
      this.emit("state");
    });
    sound.addEventListener("loadedmetadata", () => {
      if (this.loaded && this.startAt > 0) {
        const at = this.base + this.startAt;
        this.startAt = 0;
        this.seek(at);
      }
    });
    sound.addEventListener("timeupdate", () => this.onTime());
    sound.addEventListener("ended", () => this.onEnded());
    sound.addEventListener("error", () => this.onError());
  }

  subscribe(listener: (change: Change) => void): () => void {
    this.listeners.push(listener);
    return () => {
      this.listeners = this.listeners.filter((l) => l !== listener);
    };
  }

  private emit(change: Change): void {
    this.listeners.slice().forEach((l) => l(change));
  }

  current(): Entry | undefined {
    return this.queue.current();
  }

  position(): number {
    if (!this.loaded || this.startAt > 0) return this.base + this.startAt;
    return this.base + Math.max(0, this.parts.sound.currentTime || 0) * 1000;
  }

  duration(): number {
    const song = this.current();
    if (song && song.ms > 0) return song.ms;
    const d = this.parts.sound.duration;
    return isFinite(d) && d > 0 ? this.base + d * 1000 : 0;
  }

  // --- Starting songs. ---

  playList(songs: Song[], from: number, source: Source): void {
    if (songs.length === 0) return;
    this.finish("skipped");
    this.mixing = false;
    this.queue.play(songs, from, source);
    this.start();
  }

  playShuffled(songs: Song[], source: Source): void {
    if (songs.length === 0) return;
    this.finish("skipped");
    this.mixing = false;
    this.queue.playShuffled(songs, source);
    this.start();
  }

  add(songs: Song[], source: Source, where: "next" | "end"): void {
    if (songs.length === 0) return;
    if (this.queue.songs.length === 0) {
      this.playList(songs, 0, source);
      return;
    }
    this.queue.add(songs, source, where);
    this.changed();
  }

  jump(key: string): void {
    const now = this.current();
    if (now && now.key === key) {
      this.resume();
      return;
    }
    if (this.queue.placeOf(key) < 0) return;
    this.finish("skipped");
    this.queue.jump(key);
    this.start();
  }

  remove(key: string): void {
    if (this.queue.remove(key)) this.changed();
  }

  move(key: string, step: -1 | 1): void {
    if (this.queue.move(key, step)) this.changed();
  }

  private changed(): void {
    this.emit("queue");
    this.remember();
    this.ahead();
  }

  /** Loads the current song and plays it. */
  private start(atMs: number = 0): void {
    const song = this.current();
    if (!song) return;
    this.owes = false;
    this.waiting = false;
    this.wanted = true;
    this.load(atMs);
    this.lines = this.words[song.id] || null;
    this.emit("song");
    this.changed();
    if (!this.lines) this.fetchWords(song.id);
    if (this.queue.mode === "autoplay" && this.queue.left() < 6) this.gather();
    if (this.queue.mode === "smart" && this.queue.wantsSuggestion()) this.gather();
  }

  private load(atMs: number): void {
    const song = this.current();
    if (!song) return;
    this.base = 0;
    this.startAt = atMs;
    this.loaded = true;
    this.loading = true;
    this.parts.sound.src = this.address(song.id, 0);
    this.begin();
  }

  /** Where this device plays a song from; a converted stream starting at `startMs`. */
  address(id: string, startMs: number): string {
    return this.parts.server.streamUrl(id, this.parts.containers, this.parts.smaller(), startMs);
  }

  private begin(): void {
    const result = this.parts.sound.play() as { then?: (ok: unknown, failed: (e: { name?: string }) => void) => void } | undefined;
    if (result && result.then) {
      result.then(undefined, (error) => {
        // The browser wants a press first.
        if (error && error.name === "NotAllowedError") {
          this.wanted = false;
          this.loading = false;
          this.emit("state");
        }
      });
    }
  }

  // --- The buttons. ---

  toggle(): void {
    if (this.wanted) this.pause();
    else this.resume();
  }

  pause(): void {
    if (!this.current()) return;
    // Asked for (a button, the sleep timer): it doesn't come back by itself.
    this.owes = false;
    this.wanted = false;
    this.loading = false;
    this.waiting = false;
    this.parts.sound.pause();
    this.emit("state");
  }

  resume(): void {
    if (!this.current()) return;
    this.owes = false;
    this.wanted = true;
    if (!this.loaded) {
      const at = this.base + this.startAt;
      this.load(at);
    } else if (this.parts.sound.ended) {
      this.start();
      return;
    } else {
      this.begin();
    }
    this.emit("state");
  }

  /**
   * Something else takes the sound for a moment (a recap's snippet): music that is
   * playing stops where it is, and `unhold` goes on from there. With `release` (a TV, which
   * may play only one thing at a time) the sound lets go of the song too. The song's turn
   * isn't over: nothing is recorded as skipped.
   */
  hold(release: boolean): void {
    if (!this.current()) return;
    const was = this.wanted;
    const lets = release && this.loaded;
    if (!was && !lets) return;
    const at = this.position();
    this.wanted = false;
    this.loading = false;
    this.waiting = false;
    if (was) {
      this.owes = true;
      this.parts.log.silent();
      this.report("progress");
      this.parts.sound.pause();
    }
    if (lets) {
      this.loaded = false;
      this.base = 0;
      this.startAt = at;
      this.parts.sound.removeAttribute("src");
      this.parts.sound.load();
    }
    this.emit("state");
  }

  /** The sound is given back: music that `hold` stopped goes on, unless something paused
   *  it or started other music meanwhile. */
  unhold(): void {
    if (!this.owes) return;
    this.resume();
  }

  next(): void {
    const had = this.queue.upcoming();
    if (!had) return;
    this.finish("skipped");
    this.queue.next();
    this.start();
  }

  previous(): void {
    if (this.position() > 3000 || this.queue.at === 0) {
      this.seek(0);
      return;
    }
    this.finish("skipped");
    this.queue.back();
    this.start();
  }

  seek(ms: number): void {
    const song = this.current();
    if (!song) return;
    const length = this.duration();
    const to = Math.max(0, length > 0 ? Math.min(ms, length - 500) : ms);
    if (!this.loaded) {
      this.base = 0;
      this.startAt = to;
    } else {
      const d = this.parts.sound.duration;
      // The whole file, whose time can be moved; or a stream the server converts, which
      // has to be asked for again from the new place.
      const whole = (isFinite(d) && d > 0 && Math.abs(this.base + d * 1000 - song.ms) < 5000) || this.reaches((to - this.base) / 1000);
      if (isNaN(d)) {
        this.startAt = Math.max(0, to - this.base);
      } else if (whole && to >= this.base) {
        this.parts.sound.currentTime = (to - this.base) / 1000;
      } else {
        this.base = to;
        this.startAt = 0;
        this.loading = this.wanted;
        this.parts.sound.src = this.address(song.id, to);
        if (this.wanted) this.begin();
      }
    }
    this.report("progress");
    this.emit("time");
  }

  /** Whether the sound can jump to `seconds` of what it holds. */
  private reaches(seconds: number): boolean {
    const parts = this.parts.sound.seekable;
    if (!parts || seconds < 0) return false;
    for (let i = 0; i < parts.length; i++) if (parts.start(i) <= seconds && parts.end(i) > seconds) return true;
    return false;
  }

  setMode(mode: Mode): void {
    this.queue.setMode(mode);
    this.parts.say(MODE_WORDS[mode]);
    this.changed();
    this.emit("state");
    if (mode === "autoplay" || (mode === "smart" && this.queue.wantsSuggestion())) this.gather();
  }

  cycleMode(): void {
    this.setMode(this.queue.nextMode());
  }

  // --- Volume (a browser; a TV's remote sets its own). ---

  volume(): number {
    return this.parts.sound.volume;
  }

  muted(): boolean {
    return this.parts.sound.muted;
  }

  /** 0 to 1; moving it also takes the sound off mute. */
  setVolume(level: number): void {
    if (!isFinite(level)) return;
    this.parts.sound.muted = false;
    this.parts.sound.volume = Math.max(0, Math.min(1, level));
    // Moved during a fade: this is what comes back, and what is kept.
    if (this.faded !== null) this.faded = this.parts.sound.volume;
    this.keepVolume();
  }

  toggleMute(): void {
    this.parts.sound.muted = !this.parts.sound.muted;
    this.keepVolume();
  }

  private keepVolume(): void {
    const level = this.faded !== null ? this.faded : this.parts.sound.volume;
    writeJson(this.parts.store, VOLUME, { level: level, muted: this.parts.sound.muted });
    this.emit("volume");
  }

  setFavourite(id: string, on: boolean): Promise<boolean> {
    return this.parts.server.setFavourite(id, on).then((ok) => {
      if (!ok) {
        this.parts.say("The music server didn't take that.");
        return false;
      }
      this.queue.songs.forEach((s) => {
        if (s.id === id) s.favourite = on;
      });
      this.emit("state");
      return true;
    });
  }

  // --- What the sound says. ---

  private onPlaying(): void {
    const song = this.current();
    if (!song || !this.loaded) return;
    this.loading = false;
    this.wanted = true;
    this.errors = 0;
    this.parts.log.sounding(song);
    if (this.reporting !== song.id) {
      this.reporting = song.id;
      this.report("start");
    } else {
      this.report("progress");
    }
    this.emit("state");
  }

  private onPause(): void {
    if (!this.loaded || this.parts.sound.ended) return;
    // Paused by the system or a headset's button.
    if (this.parts.sound.paused) {
      this.wanted = false;
      this.parts.log.silent();
      this.report("progress");
      this.emit("state");
    }
  }

  private onTime(): void {
    if (!this.loaded) return;
    const now = this.parts.now();
    if (now - this.reported >= REPORT_MS && this.wanted) this.report("progress");
    if (now - this.saved >= REPORT_MS) {
      this.parts.log.save();
      this.remember();
    }
    this.emit("time");
  }

  private onEnded(): void {
    if (!this.loaded || !this.current()) return;
    this.finish("finished");
    if (this.sleep.kind === "end") {
      this.sleep = { kind: "off" };
      this.unfade();
      this.stopHere();
    } else if (this.queue.mode === "one") {
      this.start();
    } else if (this.queue.next()) {
      this.start();
    } else if (this.queue.mode === "autoplay") {
      this.waiting = true;
      this.gather();
    } else {
      this.stopHere();
    }
  }

  /** Stays on the current song, stopped at its start. */
  private stopHere(): void {
    this.wanted = false;
    this.loading = false;
    this.loaded = false;
    this.base = 0;
    this.startAt = 0;
    this.emit("state");
    this.emit("time");
    this.remember();
  }

  private onError(): void {
    // Taking the song away (sign out) is not an error.
    if (!this.loaded || this.stopped) return;
    if (!this.wanted) {
      // Paused: nothing starts by itself. Play loads this song again from where it was.
      const at = this.position();
      this.loaded = false;
      this.loading = false;
      this.waiting = false;
      this.base = 0;
      this.startAt = at;
      this.emit("state");
      return;
    }
    this.finish("error");
    this.errors += 1;
    if (this.errors < 3 && this.queue.upcoming()) {
      this.parts.say("That song wouldn't play. On to the next.");
      this.queue.next();
      this.start();
    } else {
      this.parts.say("The music wouldn't play. Check that the server is on.");
      this.stopHere();
    }
  }

  /** The current song's turn is over. */
  private finish(how: End): void {
    if (this.reporting !== "") {
      this.parts.server.report("stop", this.reporting, this.position(), false);
      this.reporting = "";
    }
    if (this.parts.log.end(how)) this.parts.played();
  }

  private report(what: "start" | "progress"): void {
    if (this.reporting === "") return;
    this.reported = this.parts.now();
    this.parts.server.report(what, this.reporting, this.position(), !this.wanted);
  }

  /** Called every second. */
  tick(): void {
    const sleep = this.sleep;
    if (sleep.kind === "at") {
      const left = sleep.at - this.parts.now();
      if (left > 0) {
        this.fade(left);
        return;
      }
      this.sleep = { kind: "off" };
      // The song's turn is over, ended by the system: choosing another later isn't a skip.
      this.finish("endedBySystem");
      this.pause();
      this.unfade();
      this.parts.say("Sleep timer: paused");
    } else if (sleep.kind === "end" && this.loaded && this.duration() > 0) {
      this.fade(this.duration() - this.position());
    } else {
      this.unfade();
    }
  }

  setSleep(sleep: SleepTimer): void {
    this.unfade();
    this.sleep = sleep;
    this.emit("state");
  }

  /** The sleep timer's last ten seconds: the sound goes down to nothing, a step a second. */
  private fade(left: number): void {
    if (left >= FADE_MS || !this.wanted) {
      this.unfade();
      return;
    }
    if (this.faded === null) this.faded = this.parts.sound.volume;
    this.parts.sound.volume = (this.faded * Math.max(0, left)) / FADE_MS;
  }

  private unfade(): void {
    if (this.faded === null) return;
    this.parts.sound.volume = this.faded;
    this.faded = null;
  }

  // --- Words. ---

  private fetchWords(id: string): void {
    if (this.asked[id]) return;
    this.asked[id] = true;
    this.parts.server.lyrics(id).then(
      (lines) => {
        delete this.asked[id];
        if (Object.keys(this.words).length > 60) this.words = {};
        this.words[id] = lines;
        const song = this.current();
        if (song && song.id === id) {
          this.lines = lines;
          this.emit("words");
        }
      },
      () => {
        // Asked again another time.
        delete this.asked[id];
        const song = this.current();
        if (song && song.id === id) {
          this.lines = [];
          this.emit("words");
        }
      },
    );
  }

  /** The next song's words, ahead of time. */
  private ahead(): void {
    const next = this.queue.upcoming();
    if (next && !this.words[next.id]) this.fetchWords(next.id);
  }

  // --- Autoplay and Smart shuffle. ---

  /** What to pick from: songs like this one (the server's instant mix, the same artist)
   *  and songs marked as liked. */
  private gather(): void {
    const song = this.current();
    const mode = this.queue.mode;
    if ((mode !== "autoplay" && mode !== "smart") || this.mixing || !song) return;
    this.mixing = true;
    const none = (): Song[] => [];
    const server = this.parts.server;
    Promise.all([
      server.instantMix(song.id).then(undefined, none),
      song.artistId ? server.artistSongs(song.artistId, 20).then(undefined, none) : Promise.resolve(none()),
      server.likedSongs(60).then(undefined, none),
    ]).then((found) => {
      // A new queue or another mode meanwhile: of no use.
      if (!this.mixing || this.stopped) return;
      this.mixing = false;
      const pool: Pool = { like: found[0] as Song[], byArtist: found[1] as Song[], liked: found[2] as Song[] };
      if (this.queue.mode === "smart") {
        if (this.queue.suggest(pool) > 0) this.changed();
        return;
      }
      if (this.queue.mode !== "autoplay") return;
      const picked = this.queue.mix(pool);
      if (picked === 0) {
        if (this.queue.left() === 0) this.parts.say("Autoplay found no more songs");
        if (this.waiting) this.stopHere();
        this.waiting = false;
        return;
      }
      this.changed();
      // The last song ended while this was on its way: on to the first pick.
      if (this.waiting && this.queue.next()) this.start();
      this.waiting = false;
    });
  }

  // --- Kept between runs. ---

  remember(): void {
    this.saved = this.parts.now();
    if (this.stopped || this.queue.songs.length === 0) return;
    const from = Math.max(0, Math.min(this.queue.at - 20, this.queue.songs.length - KEPT_SONGS));
    const kept = this.queue.songs.slice(from, from + KEPT_SONGS);
    writeJson(this.parts.store, QUEUE, {
      songs: kept.map((s) => ({ id: s.id, from: s.from, context: s.context, pick: s.pick })),
      at: this.queue.at - from,
      mode: this.queue.mode,
      ms: Math.floor(this.position()),
    });
  }

  /** The last queue, paused where it was. */
  restore(): Promise<boolean> {
    const kept = obj(readJson(this.parts.store, QUEUE));
    const mode = str(kept.mode) as Mode;
    if (MODES.indexOf(mode) >= 0) this.queue.mode = mode;
    const wanted = list(kept.songs).map(obj);
    if (wanted.length === 0) return Promise.resolve(false);
    return this.parts.server.songs(wanted.map((w) => str(w.id))).then(
      (songs) => {
        // Something was started meanwhile.
        if (this.queue.songs.length > 0 || songs.length === 0 || this.stopped) return false;
        const currentId = str(obj(wanted[num(kept.at)]).id);
        const now = this.queue.mode;
        this.queue.mode = "off";
        this.queue.play(songs, 0, { from: "queue", context: "" });
        this.queue.mode = now;
        const how: { [id: string]: { [key: string]: unknown } } = {};
        wanted.forEach((w) => (how["=" + str(w.id)] = w));
        this.queue.songs.forEach((s) => {
          const was = obj(how["=" + s.id]);
          s.from = (str(was.from) || "queue") as Entry["from"];
          s.context = str(was.context);
          s.pick = was.pick === true;
        });
        const entry = this.queue.entryFor(currentId);
        if (entry) this.queue.jump(entry.key);
        this.base = 0;
        this.startAt = entry ? num(kept.ms) : 0;
        const song = this.current();
        this.lines = song ? this.words[song.id] || null : null;
        this.emit("song");
        this.emit("queue");
        if (song && !this.lines) this.fetchWords(song.id);
        return true;
      },
      () => false,
    );
  }

  /** The app is being closed. */
  closing(): void {
    this.remember();
    if (this.reporting !== "") this.parts.server.report("stop", this.reporting, this.position(), false);
    this.reporting = "";
    this.parts.log.end("endedBySystem");
  }

  /** Signing out: everything stops. */
  stop(): void {
    this.finish("endedBySystem");
    this.stopped = true;
    this.loaded = false;
    this.wanted = false;
    this.parts.sound.pause();
    this.parts.sound.removeAttribute("src");
    this.parts.sound.load();
    this.queue.songs = [];
    this.queue.at = 0;
    this.parts.store.remove(QUEUE);
    this.listeners = [];
  }
}
