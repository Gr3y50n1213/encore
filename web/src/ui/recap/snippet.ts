// The story's own small player: 12 s of a screen's song, faded in and out. It is a sound
// of its own, apart from the app's player, so a snippet is never a play: nothing is told
// to the music server's history or the companion's. One sound is used for every snippet
// (an iPhone lets a sound that a press started play again).
import { Song } from "../../media/model";
import { Sound } from "../../player/player";
import { Ask, SNIPPET_MS, snippetLevel, snippetStart } from "../../recap/model";

export type SnippetState = "silent" | "playing" | "offline" | "gone";

export interface SnippetParts {
  sound: Sound;
  /** Where to play a song from, a converted stream starting at `startMs`. */
  url(song: Song, startMs: number): string;
  /** The person's own volume. */
  level(): { volume: number; muted: boolean };
  now(): number;
  /** The state changed. */
  changed(): void;
  /** No snippet is wanted or playing any more: the sound is free. */
  idle(): void;
}

/** The longest step counted at once, so a page left in the background doesn't skip. */
const STEP_MS = 250;

export class Snippets {
  state: SnippetState = "silent";
  /** How far through its 12 s the snippet is, 0 to 1. */
  progress = 0;
  private ask: Ask | null = null;
  private song: Song | undefined;
  private paused = false;
  private sought = false;
  private elapsed = 0;
  private last = 0;
  private heard = -1;

  constructor(private readonly parts: SnippetParts) {
    parts.sound.addEventListener("loadedmetadata", () => this.seek());
    parts.sound.addEventListener("error", () => {
      if (this.ask) this.stop("offline");
    });
    parts.sound.addEventListener("ended", () => {
      if (this.ask) this.stop("silent");
    });
  }

  /** Whether a snippet is on its way or playing. */
  busy(): boolean {
    return this.ask !== null;
  }

  /** Plays the song asked for from its start; null: silence. `song` is missing when the
   *  server no longer has it. */
  play(ask: Ask | null, song?: Song): void {
    this.release();
    this.progress = 0;
    this.state = "silent";
    if (!ask || !song) {
      if (ask) this.state = "gone";
      this.parts.changed();
      this.parts.idle();
      return;
    }
    this.ask = ask;
    this.song = song;
    this.sought = false;
    this.elapsed = 0;
    this.heard = -1;
    this.last = this.parts.now();
    const sound = this.parts.sound;
    sound.muted = this.parts.level().muted;
    sound.volume = 0;
    sound.src = this.parts.url(song, 0);
    if (!this.paused) this.begin();
    this.parts.changed();
  }

  private begin(): void {
    const result = this.parts.sound.play() as { then?: (ok: unknown, failed: (e: { name?: string }) => void) => void } | undefined;
    if (result && result.then) {
      result.then(undefined, (error) => {
        // The browser wants a press first.
        if (error && error.name === "NotAllowedError" && this.ask) this.stop("silent");
      });
    }
  }

  /** To the snippet's start: within the file, or a converted stream asked for from there. */
  private seek(): void {
    const ask = this.ask;
    const song = this.song;
    if (!ask || !song || this.sought) return;
    this.sought = true;
    const sound = this.parts.sound;
    const start = snippetStart(ask.startMs, song.ms);
    if (start <= 0) return;
    const d = sound.duration;
    if (isFinite(d) && d > 0 && Math.abs(d * 1000 - song.ms) < 5000) {
      sound.currentTime = start / 1000;
    } else {
      sound.src = this.parts.url(song, start);
      if (!this.paused) this.begin();
    }
  }

  setPaused(paused: boolean): void {
    if (paused === this.paused) return;
    this.paused = paused;
    this.last = this.parts.now();
    if (!this.ask) return;
    if (paused) this.parts.sound.pause();
    else this.begin();
  }

  /** Called often: counts what has been heard and fades it. */
  tick(): void {
    const now = this.parts.now();
    const passed = Math.max(0, Math.min(STEP_MS, now - this.last));
    this.last = now;
    if (!this.ask || this.paused) return;
    const sound = this.parts.sound;
    const at = sound.currentTime;
    // Only time in which the sound moved counts: not loading, not stalled.
    const moving = !sound.paused && at > 0 && at !== this.heard;
    const was = this.heard;
    this.heard = at;
    if (!moving || was < 0) return;
    this.elapsed += passed;
    const level = this.parts.level();
    sound.muted = level.muted;
    sound.volume = Math.max(0, Math.min(1, level.volume * snippetLevel(this.elapsed)));
    this.progress = Math.min(1, this.elapsed / SNIPPET_MS);
    if (this.elapsed >= SNIPPET_MS) {
      this.stop("silent");
    } else if (this.state !== "playing") {
      this.state = "playing";
      this.parts.changed();
    }
  }

  private release(): void {
    if (!this.ask) return;
    this.ask = null;
    this.song = undefined;
    const sound = this.parts.sound;
    sound.pause();
    sound.removeAttribute("src");
    sound.load();
  }

  private stop(state: SnippetState): void {
    this.release();
    this.progress = 0;
    this.state = state;
    this.parts.changed();
    this.parts.idle();
  }

  /** The story closed: stop at once, and tell nobody. */
  close(): void {
    this.release();
    this.state = "silent";
  }
}
