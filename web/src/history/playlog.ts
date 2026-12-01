// What this player listened to, for the companion server (ADR android-0014): one record
// per play, as the Roku channel writes them (roku/components/History.brs). Plays wait in
// local storage until the companion has taken them.
import { readJson, Store, writeJson } from "../core/storage";
import { list, num, obj, randomText, startsWith, str } from "../core/util";
import { Entry } from "../player/queue";

export type End = "finished" | "skipped" | "error" | "endedBySystem";

export interface Play {
  id: string;
  itemId: string;
  title: string;
  artist: string;
  album: string;
  mbid: string;
  durationMs: number;
  startedS: number;
  startedMilli: number;
  utcOffsetMinutes: number;
  listenedMs: number;
  endReason: End;
  startedFrom: string;
  contextId: string;
  chosenBy: "user" | "app";
}

export interface Clock {
  /** Milliseconds since 1970. */
  now(): number;
  /** Milliseconds that never jump. */
  steady(): number;
  utcOffsetMinutes(): number;
}

/** The most plays that wait. */
export const MOST_WAITING = 20;
/** A song skipped before this wasn't listened to at all. */
const BARELY_MS = 600;
/** An open play not touched for this long was cut off (the app was closed hard). */
const STALE_MS = 60000;
const WAITING = "plays";
const OPEN = "openplay.";

export class PlayLog {
  private play: Play | null = null;
  private heard = 0;
  private since = -1;

  constructor(
    private readonly store: Store,
    /** This tab's own name: several tabs may play at once. */
    private readonly tab: string,
    private readonly clock: Clock,
    /** Whether plays are wanted at all: a companion server is connected. */
    private readonly wanted: () => boolean,
  ) {}

  /** The song started to sound. */
  sounding(entry: Entry): void {
    if (!this.play) this.begin(entry);
    if (this.play && this.since < 0) this.since = this.clock.steady();
  }

  /** It stopped sounding for now: paused, or waiting for the network. */
  silent(): void {
    this.add();
    this.save();
  }

  private add(): void {
    if (this.since < 0) return;
    this.heard += Math.max(0, this.clock.steady() - this.since);
    this.since = -1;
  }

  private begin(entry: Entry): void {
    if (!this.wanted()) return;
    const now = this.clock.now();
    this.play = {
      id: "w-" + randomText(24),
      itemId: entry.id,
      title: entry.title,
      artist: entry.keyArtist || entry.artist,
      album: entry.album,
      mbid: entry.mbid,
      durationMs: entry.ms,
      startedS: Math.floor(now / 1000),
      startedMilli: now % 1000,
      utcOffsetMinutes: this.clock.utcOffsetMinutes(),
      listenedMs: 0,
      endReason: "endedBySystem",
      startedFrom: entry.pick && entry.from !== "smartShuffle" ? "autoplay" : entry.from,
      contextId: entry.context,
      chosenBy: entry.pick || entry.from === "mix" ? "app" : "user",
    };
    this.heard = 0;
    this.since = -1;
    this.save();
  }

  private listened(): number {
    return Math.round(this.heard + (this.since < 0 ? 0 : this.clock.steady() - this.since));
  }

  /** Written now and then, so a play cut off is not lost. */
  save(): void {
    if (!this.play) return;
    this.play.listenedMs = this.listened();
    writeJson(this.store, OPEN + this.tab, { saved: this.clock.now(), play: this.play });
  }

  /** The play is over. True when one is now waiting to be sent. */
  end(how: End): boolean {
    const play = this.play;
    if (!play) return false;
    this.add();
    play.listenedMs = this.listened();
    play.endReason = how;
    this.play = null;
    this.heard = 0;
    this.store.remove(OPEN + this.tab);
    if (how === "skipped" && play.listenedMs < BARELY_MS) return false;
    this.queue(play);
    return true;
  }

  /** Plays cut off in an earlier run, as ended by the system. */
  recover(): void {
    this.store
      .keys()
      .filter((k) => startsWith(k, OPEN) && k !== OPEN + this.tab)
      .forEach((key) => {
        const kept = obj(readJson(this.store, key));
        if (this.clock.now() - num(kept.saved) < STALE_MS) return;
        this.store.remove(key);
        const play = obj(kept.play);
        if (str(play.id) === "" || !this.wanted()) return;
        play.endReason = "endedBySystem";
        this.queue(play as unknown as Play);
      });
  }

  private queue(play: Play): void {
    const waiting = this.waiting();
    waiting.push(play);
    writeJson(this.store, WAITING, waiting.slice(-MOST_WAITING));
  }

  waiting(): Play[] {
    return list(readJson(this.store, WAITING)).filter((p) => str(obj(p).id) !== "") as Play[];
  }

  /** The companion is done with these. */
  sent(ids: string[]): void {
    writeJson(
      this.store,
      WAITING,
      this.waiting().filter((p) => ids.indexOf(p.id) < 0),
    );
  }

  /** Forget everything: nothing more is to be recorded. */
  clear(): void {
    this.play = null;
    this.since = -1;
    this.heard = 0;
    this.store.remove(WAITING);
    this.store
      .keys()
      .filter((k) => startsWith(k, OPEN))
      .forEach((k) => this.store.remove(k));
  }
}
