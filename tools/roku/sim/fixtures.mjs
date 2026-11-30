// Made-up songs, covers and a quiet audio file for the simulator runs. Nothing here comes
// from anyone's library.
import { crc32, deflateSync } from "node:zlib";

const lines = [
  "We left the porch light burning",
  "for anyone still out",
  "paper lanterns on the water",
  "carry every word we doubt",
  "and the river doesn't answer",
  "but it takes them all the same",
];

export const songs = [
  { title: "Paper Lanterns", artist: "June Avenue", album: "Low Tide", colours: [[47, 140, 143], [28, 46, 87], [255, 236, 214]] },
  { title: "Slow Harbor", artist: "Harbor Lights", album: "Harbor Songs", colours: [[224, 138, 91], [107, 45, 82], [255, 244, 225]] },
  { title: "Northern Window", artist: "The Quiet Fields", album: "Field Notes", colours: [[111, 174, 121], [29, 59, 51], [236, 245, 225]] },
].map((song, n, all) => ({
  ...song,
  info: {
    next: all[n + 1] ? { title: all[n + 1].title, artist: all[n + 1].artist } : null,
    queue: all.map((s, i) => ({ id: i, title: s.title, artist: s.artist, ms: 30_000 })),
    liked: false,
    index: n,
    lyrics: n === 0 ? lines.map((text, i) => ({ ms: i * 4000, text })) : [],
  },
}));

export const cover = (n) => coverFor(songs[n].colours);

/** A 300x300 cover: two colours across a diagonal and a soft disc, as a PNG. */
export function coverFor([a, b, disc]) {
  const size = 300;
  const raw = Buffer.alloc((size * 3 + 1) * size);
  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      const t = (x + y) / (2 * size);
      const inDisc = Math.hypot(x - size * 0.58, y - size * 0.44) < size * 0.24;
      for (let c = 0; c < 3; c++) {
        const ground = a[c] + (b[c] - a[c]) * t;
        raw[y * (size * 3 + 1) + 1 + x * 3 + c] = Math.round(inDisc ? ground * 0.4 + disc[c] * 0.6 : ground);
      }
    }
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
  return Buffer.concat([
    Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
    chunk("IHDR", header),
    chunk("IDAT", deflateSync(raw)),
    chunk("IEND", Buffer.alloc(0)),
  ]);
}

/** Silence: 8 kHz, 8 bit, mono. */
export function wav(seconds) {
  const rate = 8000;
  const data = Buffer.alloc(rate * seconds, 128);
  const head = Buffer.alloc(44);
  head.write("RIFF", 0);
  head.writeUInt32LE(36 + data.length, 4);
  head.write("WAVEfmt ", 8);
  head.writeUInt32LE(16, 16);
  head.writeUInt16LE(1, 20);
  head.writeUInt16LE(1, 22);
  head.writeUInt32LE(rate, 24);
  head.writeUInt32LE(rate, 28);
  head.writeUInt16LE(1, 32);
  head.writeUInt16LE(8, 34);
  head.write("data", 36);
  head.writeUInt32LE(data.length, 40);
  return Buffer.concat([head, data]);
}
