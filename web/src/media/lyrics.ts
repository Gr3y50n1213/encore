// Lyrics with times, from Jellyfin (`/Audio/{id}/Lyrics`) or Emby (a text subtitle
// stream's `Stream.js`). A server's ticks are 100 nanoseconds.
import { list, num, obj, str } from "../core/util";

export interface Line {
  /** -1 for words without times. */
  ms: number;
  text: string;
}

export function jellyfinLines(data: unknown): Line[] {
  return tidy(
    list(obj(data).Lyrics).map((raw) => {
      const line = obj(raw);
      return { ms: typeof line.Start === "number" ? Math.floor(num(line.Start) / 10000) : -1, text: str(line.Text) };
    }),
  );
}

export function embyLines(data: unknown): Line[] {
  const lines = list(obj(data).TrackEvents).map((raw) => {
    const line = obj(raw);
    return { ms: Math.max(0, Math.floor(num(line.StartPositionTicks) / 10000)), text: str(line.Text).replace(/[\r\n]+/g, " ") };
  });
  // Words without times all come at nought.
  const timed = lines.some((l) => l.ms > 0);
  return tidy(timed ? lines : lines.map((l) => ({ ms: -1, text: l.text })));
}

function tidy(lines: Line[]): Line[] {
  if (lines.every((l) => l.text.replace(/\s/g, "") === "")) return [];
  // Lines with times are followed; without any, the words are only shown.
  const timed = lines.filter((l) => l.ms >= 0);
  return timed.length > 0 ? timed : lines;
}

export function areTimed(lines: Line[]): boolean {
  return lines.length > 0 && (lines[0] as Line).ms >= 0;
}

/** The line being sung at `ms`; -1 before the first, or for words without times. */
export function lineAt(lines: Line[], ms: number): number {
  if (!areTimed(lines)) return -1;
  let at = -1;
  for (let i = 0; i < lines.length; i++) {
    if ((lines[i] as Line).ms <= ms) at = i;
    else break;
  }
  return at;
}

/** The index of the subtitle stream that holds an Emby song's words, or -1. */
export function embyLyricStream(item: unknown): number {
  const texts = list(obj(item).MediaStreams)
    .map(obj)
    .filter((s) => str(s.Type).toLowerCase() === "subtitle" && s.IsTextSubtitleStream !== false && typeof s.Index === "number");
  const lrc = texts.filter((s) => str(s.Codec).toLowerCase() === "lrc");
  const best = lrc[0] || texts[0];
  return best ? num(best.Index) : -1;
}
