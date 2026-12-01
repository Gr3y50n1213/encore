// The stand-in companion's year recap: invented numbers about the stand-in library's
// invented songs, in the shape `GET /tv/recap` gives (server/src/tv_recap.rs), and the one
// drawn "photo" an artist has. A test picks which recap there is.
import { crc32, deflateSync } from "node:zlib";

/** What the test wants. */
export const standIn = {
  /** "full", "long" (awkward names), "short" (two screens), "none", "private" or "old" (a
   *  server from before the recap). */
  recap: "full",
  /** A refresh key the companion takes from a test that starts connected. */
  seeded: "refresh-seeded",
};

const hours = (n) => n * 3_600_000;
const song = (item, title, artist, plays) => ({ item, title, artist, plays });
// Every song of the stand-in's albums but the one whose name is markup.
const playlist = Array.from({ length: 60 }, (_, i) => [i % 14, (i * 3) % 10])
  .filter(([a, n]) => (a + n) % 10 !== 9)
  .map(([a, n]) => `s${a}x${n}`);

const full = {
  year: 2026,
  kind: "full",
  soFar: true,
  countedThroughUtcMs: Date.UTC(2026, 10, 30, 12),
  colours: ["#2f8c8f", "#e08a5b"],
  artist: { name: "June Avenue", plays: 248, listenedMs: hours(13), item: "s0x0", song: "s0x0", seconds: 7 },
  songs: {
    seconds: 9,
    snippetStartMs: 6000,
    top: [
      song("s0x0", "Paper Lanterns", "June Avenue", 82),
      song("s2x1", "Hold the Door", "The Quiet Fields", 64),
      song("s3x2", "Slow Harbor", "Mira Vale", 51),
      song("s4x3", "Amber Street", "Ode Hall", 40),
      song("s5x1", "Northern Window", "June Avenue", 33),
    ],
  },
  album: { name: "Low Tide", artist: "June Avenue", plays: 140, listenedMs: hours(7), playThroughs: 14, item: "s0x2", song: "s0x2", seconds: 7 },
  time: { minutes: 4466, peakHour: 22, peakPart: "lateNight", seconds: 7 },
  playlist: { title: "Your Top Songs 2026", items: playlist },
};

// Long names, a name written right to left, big numbers, and a year counted only in part.
const long = {
  ...full,
  since: "2026-06-14",
  artist: { ...full.artist, name: "The Northern Lighthouse Keepers and Their Travelling Orchestra", plays: 12480, listenedMs: hours(1312) },
  songs: {
    ...full.songs,
    top: [
      song("s1x0", "The Longest Evening on the Water, When Every Lantern Came Home Again (Extended Reprise)", "The Northern Lighthouse Keepers and Their Travelling Orchestra", 1082),
      song("s2x1", "أغنية المساء الطويل على شاطئ البحر", "فرقة المنارة", 640),
      song("s3x2", "Supercalifragilisticexpialidociouslyextraordinary", "Mira Vale", 510),
      song("s4x3", "夜に駆ける長い帰り道の歌", "星の港", 400),
      song("s5x1", "A", "B", 1),
    ],
  },
  album: { ...full.album, name: "Every Lantern Came Home Again: The Complete Anniversary Recordings", plays: 12345, playThroughs: 0 },
  time: { minutes: 1234567, peakHour: -1, peakPart: "afternoon", seconds: 7 },
  playlist: { title: "Your Top Songs 2026", items: ["s1x0", ...playlist] },
};

const short = { year: 2026, kind: "short", soFar: false, countedThroughUtcMs: Date.UTC(2027, 0, 9), colours: [], artist: full.artist, songs: { seconds: 9, top: [full.songs.top[0]] } };

/** The companion's answer to a recap path; nothing for another path, and for an older server. */
export function recapReply(path) {
  const kind = standIn.recap;
  if (!path.startsWith("/tv/recap") || kind === "old") return null;
  const refused = kind === "none" ? "ok" : kind === "private" ? "private" : "";
  if (path === "/tv/recap") return refused ? { state: refused, years: [] } : { state: "ok", years: [2026] };
  if (path !== "/tv/recap/2026" || refused) return { state: refused || "none" };
  return { state: "ok", recap: { full, long, short }[kind] };
}

/** A 300x300 PNG whose pixel at (x, y), both 0 to 1, is `at(x, y)`. */
function png(at) {
  const size = 300;
  const raw = Buffer.alloc((size * 3 + 1) * size);
  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) raw.set(at(x / size, y / size), y * (size * 3 + 1) + 1 + x * 3);
  }
  const chunk = (type, data) => {
    const body = Buffer.concat([Buffer.from(type), data]);
    const length = Buffer.alloc(4);
    length.writeUInt32BE(data.length);
    const crc = Buffer.alloc(4);
    crc.writeUInt32BE(crc32(body) >>> 0);
    return Buffer.concat([length, body, crc]);
  };
  const header = Buffer.alloc(13);
  header.writeUInt32BE(size, 0);
  header.writeUInt32BE(size, 4);
  header.set([8, 2, 0, 0, 0], 8);
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk("IHDR", header), chunk("IDAT", deflateSync(raw)), chunk("IEND", Buffer.alloc(0))]);
}

let drawn = null;

export const shownAs = {
  /** Every picture is taken away. */
  noArt: false,
  /** A drawn person in front of a sun: nobody. */
  photo() {
    drawn ??= png((x, y) => {
      const head = Math.hypot(x - 0.5, y - 0.44) < 0.21;
      const body = Math.hypot((x - 0.5) / 1.25, y - 1.04) < 0.34;
      if (head || body) return [27, 42, 65];
      return Math.hypot(x - 0.78, y - 0.24) < 0.36 ? [240, 168, 104] : [47, 127, 143];
    });
    return drawn;
  },
};
