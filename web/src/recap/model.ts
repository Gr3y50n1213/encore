// The year recap as the player shows it (ADR web-0002): what the companion server gives
// (`GET /tv/recap/{year}`), which screens it makes, their few words and the story's rules.
// The same as Android's RecapPages, RecapWords and RecapRules (ADR android-0020).
import { list, num, obj, str } from "../core/util";
import { validId } from "../media/model";

export interface Artist {
  name: string;
  plays: number;
  listenedMs: number;
  /** A song of theirs, for finding them. */
  item: string;
  /** The one the screen plays, of the year's ranked songs; "" for none. */
  song: string;
  seconds: number;
}

export interface TopSong {
  item: string;
  title: string;
  artist: string;
  plays: number;
}

export interface Songs {
  seconds: number;
  /** Where the first one's sound starts; -1 when the recap doesn't say. */
  snippetStartMs: number;
  top: TopSong[];
}

export interface Album {
  name: string;
  artist: string;
  plays: number;
  listenedMs: number;
  /** Times it was played start to finish; 0 when unknown or never. */
  playThroughs: number;
  /** A song on it, for finding it. */
  item: string;
  /** The one the screen plays, of the year's ranked songs; "" for none. */
  song: string;
  seconds: number;
}

export interface Time {
  minutes: number;
  /** 0 to 23; -1 when unknown. */
  peakHour: number;
  peakPart: string;
  seconds: number;
}

export interface Playlist {
  title: string;
  items: string[];
}

export interface Recap {
  year: number;
  soFar: boolean;
  countedThroughUtcMs: number;
  /** "YYYY-MM-DD" when counted only since then, else "". */
  since: string;
  /** "#rrggbb". */
  colours: string[];
  artist?: Artist;
  songs?: Songs;
  album?: Album;
  time?: Time;
  playlist?: Playlist;
}

/** The songs "Your songs" shows. */
export const TOP_SONGS = 5;
const MOST_PLAYLIST = 100;

function given(value: unknown): boolean {
  return value !== null && typeof value === "object";
}

function whole(value: unknown, fallback: number): number {
  return typeof value === "number" && isFinite(value) && value >= 0 ? Math.floor(value) : fallback;
}

function filled(text: string): boolean {
  return /\S/.test(text);
}

function songOf(part: { [key: string]: unknown }): string {
  const item = str(part.song);
  return validId(item) ? item : "";
}

/** The recap in the server's answer; nothing when it holds none a screen can show. */
export function recapFrom(data: unknown): Recap | undefined {
  const r = obj(obj(data).recap);
  const year = whole(r.year, 0);
  if (year < 2000 || year > 2100) return undefined;
  const recap: Recap = {
    year: year,
    soFar: r.soFar === true,
    countedThroughUtcMs: num(r.countedThroughUtcMs),
    since: str(r.since),
    colours: list(r.colours)
      .map(str)
      .filter((c) => /^#[0-9a-fA-F]{6}$/.test(c))
      .slice(0, 16),
  };
  const a = obj(r.artist);
  if (given(r.artist) && filled(str(a.name)) && validId(str(a.item))) {
    recap.artist = {
      name: str(a.name),
      plays: whole(a.plays, 0),
      listenedMs: whole(a.listenedMs, 0),
      item: str(a.item),
      song: songOf(a),
      seconds: whole(a.seconds, 0),
    };
  }
  const s = obj(r.songs);
  const top = list(s.top)
    .map(obj)
    .filter((x) => validId(str(x.item)) && filled(str(x.title)))
    .slice(0, TOP_SONGS)
    .map((x) => ({ item: str(x.item), title: str(x.title), artist: str(x.artist), plays: whole(x.plays, 0) }));
  if (top.length > 0) recap.songs = { seconds: whole(s.seconds, 0), snippetStartMs: whole(s.snippetStartMs, -1), top: top };
  const b = obj(r.album);
  if (given(r.album) && filled(str(b.name)) && validId(str(b.item))) {
    recap.album = {
      name: str(b.name),
      artist: str(b.artist),
      plays: whole(b.plays, 0),
      listenedMs: whole(b.listenedMs, 0),
      playThroughs: whole(b.playThroughs, 0),
      item: str(b.item),
      song: songOf(b),
      seconds: whole(b.seconds, 0),
    };
  }
  const t = obj(r.time);
  if (whole(t.minutes, 0) > 0) {
    const hour = whole(t.peakHour, -1);
    recap.time = { minutes: whole(t.minutes, 0), peakHour: hour < 24 ? hour : -1, peakPart: str(t.peakPart), seconds: whole(t.seconds, 0) };
  }
  const p = obj(r.playlist);
  const items = list(p.items).map(str).filter(validId).slice(0, MOST_PLAYLIST);
  if (items.length > 0) recap.playlist = { title: str(p.title), items: items };
  return pagesOf(recap).length > 0 ? recap : undefined;
}

// --- The screens. ---

export type PageKind = "welcome" | "artist" | "songs" | "album" | "minutes" | "share" | "playlist";

export interface Page {
  kind: PageKind;
  /** Seconds before the story moves on by itself; 0: it waits for the listener. */
  seconds: number;
}

export type Picture = "artist" | "songs" | "album" | "minutes";

/** The share pictures the recap has the data for. */
export function picturesOf(r: Recap): Picture[] {
  const all: Array<[Picture, boolean]> = [
    ["artist", !!r.artist],
    ["songs", !!r.songs],
    ["album", !!r.album],
    ["minutes", !!r.time],
  ];
  return all.filter((p) => p[1]).map((p) => p[0]);
}

/** The recap's screens, in their order, each only when it has its data; none when the
 *  recap has nothing a screen shows. */
export function pagesOf(r: Recap): Page[] {
  const middle: Page[] = [];
  const timed = (kind: PageKind, part: { seconds: number } | undefined) => {
    if (part) middle.push({ kind: kind, seconds: cardSeconds(part.seconds) });
  };
  timed("artist", r.artist);
  timed("songs", r.songs);
  timed("album", r.album);
  timed("minutes", r.time);
  if (middle.length === 0 && !r.playlist) return [];
  const pages: Page[] = [{ kind: "welcome", seconds: 0 }];
  middle.forEach((p) => pages.push(p));
  if (picturesOf(r).length > 0) pages.push({ kind: "share", seconds: 0 });
  if (r.playlist) pages.push({ kind: "playlist", seconds: 0 });
  return pages;
}

/** The progress bar's segments, as page indexes: the timed screens, then Share, where the
 *  story arrives. */
export function segments(pages: Page[]): number[] {
  const out: number[] = [];
  pages.forEach((p, i) => {
    if (p.seconds > 0 || p.kind === "share") out.push(i);
  });
  return out;
}

/** The page from which the story counts as finished. */
export function finishedFrom(pages: Page[]): number {
  for (let i = 0; i < pages.length; i++) {
    const kind = (pages[i] as Page).kind;
    if (kind === "share" || kind === "playlist") return i;
  }
  return Math.max(0, pages.length - 1);
}

// --- The story's rules (design/tokens.json `recap`). ---

/** The left part of a screen that goes back, in percent. */
export const BACK_ZONE = 35;
/** A tap this soon after a screen appears is ignored. */
export const FIRST_TAP_MS = 300;
/** A press longer than this is a hold, not a tap. */
export const TAP_MAX_MS = 300;
const CARD_MIN = 6;
const CARD_MAX = 9;
const RESUME_DAYS = 30;
const DAY_MS = 86400000;

export function tapZone(x: number, width: number): "back" | "forward" {
  return width > 0 && x < (width * BACK_ZONE) / 100 ? "back" : "forward";
}

export function tapCounts(sinceShownMs: number): boolean {
  return sinceShownMs >= FIRST_TAP_MS;
}

/** How long a screen stays: the recap's own seconds, kept from 6 to 9. */
export function cardSeconds(seconds: number): number {
  return Math.max(CARD_MIN, Math.min(CARD_MAX, seconds));
}

/** Where to start: where it was left, for 30 days; a finished story starts again. */
export function resumeIndex(saved: number, savedAtMs: number, nowMs: number, finished: boolean, count: number): number {
  if (count <= 0 || finished || !(saved > 0)) return 0;
  const age = nowMs - savedAtMs;
  if (!(age >= 0 && age <= RESUME_DAYS * DAY_MS)) return 0;
  return Math.min(Math.floor(saved), count - 1);
}

// --- Sound. ---

export const SNIPPET_MS = 12000;
export const FADE_MS = 400;
const START_PERCENT = 30;

/** Where a snippet starts: the recap's place when it is inside the song, else at 30 %. */
export function snippetStart(wantedMs: number, durationMs: number): number {
  const fits = wantedMs >= 0 && (durationMs <= 0 || wantedMs < durationMs);
  return fits ? wantedMs : Math.max(0, Math.floor((durationMs * START_PERCENT) / 100));
}

/** How loud, 0 to 1, `elapsedMs` into a snippet: faded in and out. */
export function snippetLevel(elapsedMs: number): number {
  return Math.max(0, Math.min(1, elapsedMs / FADE_MS, (SNIPPET_MS - elapsedMs) / FADE_MS));
}

export interface Ask {
  item: string;
  /** -1: at 30 %. */
  startMs: number;
}

/** The song a screen plays by itself: the first of "Your songs", and a song of the top
 *  artist and of the top album. The other screens are quiet. */
export function askFor(r: Recap, kind: PageKind): Ask | null {
  if (kind === "artist" && r.artist && r.artist.song !== "") return { item: r.artist.song, startMs: -1 };
  if (kind === "songs" && r.songs) return { item: (r.songs.top[0] as TopSong).item, startMs: r.songs.snippetStartMs };
  if (kind === "album" && r.album && r.album.song !== "") return { item: r.album.song, startMs: -1 };
  return null;
}

// --- Numbers, dates and words. The player's words are English. ---

/** Whether the words are in a script that takes tight lines and spacing (Latin, Greek,
 *  Cyrillic). Others need room, and headlines in them are set smaller. */
export function tight(text: string): boolean {
  return /^[\u0000-\u052f\u1e00-\u1fff\u2000-\u206f\u20a0-\u2bff]*$/.test(text);
}

/** How large a headline in another script is, beside the design's size. */
export const OTHER_SCRIPTS = 0.82;

const MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

export function count(n: number): string {
  return Math.floor(n).toLocaleString();
}

export function hourName(h: number): string {
  if (h <= 0 || h >= 24) return "12 am";
  if (h < 12) return h + " am";
  return h === 12 ? "12 pm" : h - 12 + " pm";
}

/** "2026-03-02" as "Mar 2"; anything else as it is. */
export function dayName(iso: string): string {
  const parts = /^\d{4}-(\d\d)-(\d\d)$/.exec(iso);
  const month = parts ? MONTHS[Number(parts[1]) - 1] : undefined;
  return parts && month ? month + " " + Number(parts[2]) : iso;
}

/** The local day the counting reached, never past 31 December of the recap's year. */
export function countedThrough(r: Recap): string {
  const reached = new Date(r.countedThroughUtcMs);
  if (!(r.countedThroughUtcMs > 0) || isNaN(reached.getTime()) || reached.getFullYear() > r.year) return "Dec 31";
  return MONTHS[reached.getMonth()] + " " + reached.getDate();
}

/** The big mark: "’26". */
export function mark(r: Recap): string {
  const two = r.year % 100;
  return "’" + (two < 10 ? "0" : "") + two;
}

export const WELCOME_TITLE = "Your year in music";
export const WELCOME_BUTTON = "Play my year";
export const SHARE_TITLE = "Share your year";

/** What the numbers cover, only when it isn't the whole year. */
export function welcomeNote(r: Recap): string {
  const parts: string[] = [];
  if (r.soFar) parts.push("So far, to " + countedThrough(r));
  if (r.since !== "") parts.push("Since " + dayName(r.since));
  return parts.join(" · ");
}

function plural(n: number, one: string): string {
  return count(n) + " " + one + (n === 1 ? "" : "s");
}

export function playsWords(n: number): string {
  return plural(n, "play");
}

/** "38 hours" (to the nearest), or "41 minutes" under an hour. */
export function listened(ms: number): string {
  return ms >= 3600000 ? plural(Math.floor((ms + 1800000) / 3600000), "hour") : plural(Math.floor(ms / 60000), "minute");
}

export function artistChips(a: Artist): string[] {
  return (a.listenedMs >= 60000 ? [listened(a.listenedMs)] : []).concat(playsWords(a.plays));
}

export function songsTitle(songs: Songs): string {
  return songs.top.length === 1 ? "Your top song" : "Your songs";
}

/** The badge on the top album: a number and, under a play count, what it counts. */
export function albumBadge(a: Album): [string, string] {
  if (a.playThroughs > 0) return [count(a.playThroughs) + "×", ""];
  return [count(a.plays), a.plays === 1 ? "play" : "plays"];
}

function times(n: number): string {
  return n === 1 ? "once" : count(n) + " times";
}

export function albumBadgeSays(a: Album): string {
  return a.playThroughs > 0 ? "Played start to finish " + times(a.playThroughs) : playsWords(a.plays);
}

/** What follows the album's artist. */
export function albumSecond(a: Album): string {
  return a.playThroughs > 0 ? "front to back, " + times(a.playThroughs) : listened(a.listenedMs);
}

export function minutesLabel(minutes: number): string {
  return minutes === 1 ? "minute of music" : "minutes of music";
}

/** "15 whole days, mostly around 10 pm"; "" when there is neither. */
export function minutesLine(t: Time): string {
  const days = Math.floor(t.minutes / 1440);
  const span = days > 0 ? (days === 1 ? "1 whole day" : count(days) + " whole days") : t.minutes >= 60 ? plural(Math.floor(t.minutes / 60), "hour") : "";
  const parts: { [part: string]: string } = {
    morning: "mostly in the morning",
    afternoon: "mostly in the afternoon",
    evening: "mostly in the evening",
    lateNight: "mostly late at night",
  };
  const peak = t.peakHour >= 0 ? "mostly around " + hourName(t.peakHour) : parts[t.peakPart] || "";
  const line = [span, peak].filter((p) => p !== "").join(", ");
  return line.charAt(0).toUpperCase() + line.slice(1);
}

export function playlistButton(r: Recap): string {
  return "Your " + mark(r) + " playlist";
}

export function playlistTitle(r: Recap): string {
  const title = r.playlist ? r.playlist.title : "";
  return filled(title) ? title : "Your Top Songs " + r.year;
}

/** "100 songs · 6 h 55 min"; the length only when every song's is known. */
export function playlistLine(lengths: number[]): string {
  let total = 0;
  let known = lengths.length > 0;
  lengths.forEach((ms) => {
    total += ms;
    if (!(ms > 0)) known = false;
  });
  const minutes = Math.floor(total / 60000);
  const length = !known ? "" : minutes >= 60 ? Math.floor(minutes / 60) + " h " + (minutes % 60) + " min" : minutes + " min";
  return plural(lengths.length, "song") + (length === "" ? "" : " · " + length);
}

/** The first line of a share picture: "My top artist · ’26". */
export function pictureLabel(r: Recap, kind: Picture): string {
  const names = { artist: "My top artist", songs: "My top songs", album: "My top album", minutes: "My time with music" };
  return names[kind] + " · " + mark(r);
}

export function pictureSays(kind: Picture): string {
  const names = { artist: "Your top artist picture", songs: "Your top songs picture", album: "Your top album picture", minutes: "Your time listened picture" };
  return names[kind];
}
