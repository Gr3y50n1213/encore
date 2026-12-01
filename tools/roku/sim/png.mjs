// Reads single pixels out of the simulator's snapshots (8-bit RGB or RGBA PNGs, not
// interlaced), so a scenario can say what a picture must show.
import { inflateSync } from "node:zlib";

/** Returns `(x, y) => "#rrggbb"` for the PNG in `file` (a Buffer). */
export function pixels(file) {
  let at = 8;
  let width = 0;
  let height = 0;
  let step = 0;
  const parts = [];
  while (at < file.length) {
    const length = file.readUInt32BE(at);
    const type = file.toString("latin1", at + 4, at + 8);
    const data = file.subarray(at + 8, at + 8 + length);
    if (type === "IHDR") {
      width = data.readUInt32BE(0);
      height = data.readUInt32BE(4);
      step = data[9] === 6 ? 4 : data[9] === 2 ? 3 : 0;
      if (data[8] !== 8 || !step || data[12] !== 0) throw new Error("a kind of PNG this can't read");
    } else if (type === "IDAT") parts.push(data);
    at += length + 12;
  }
  const raw = inflateSync(Buffer.concat(parts));
  const row = width * step;
  const out = Buffer.alloc(row * height);
  for (let y = 0; y < height; y++) {
    const filter = raw[y * (row + 1)];
    for (let i = 0; i < row; i++) {
      const left = i >= step ? out[y * row + i - step] : 0;
      const up = y ? out[(y - 1) * row + i] : 0;
      const corner = y && i >= step ? out[(y - 1) * row + i - step] : 0;
      let guess = 0;
      if (filter === 1) guess = left;
      else if (filter === 2) guess = up;
      else if (filter === 3) guess = (left + up) >> 1;
      else if (filter === 4) {
        const p = left + up - corner;
        const [a, b, c] = [Math.abs(p - left), Math.abs(p - up), Math.abs(p - corner)];
        guess = a <= b && a <= c ? left : b <= c ? up : corner;
      }
      out[y * row + i] = (raw[y * (row + 1) + 1 + i] + guess) & 255;
    }
  }
  return (x, y) => {
    if (x < 0 || y < 0 || x >= width || y >= height) return "outside";
    const from = y * row + x * step;
    return `#${out.subarray(from, from + 3).toString("hex")}`;
  };
}

/** Whether two "#rrggbb" colours are within `slack` of each other in each channel. */
export function near(a, b, slack = 16) {
  return [1, 3, 5].every((i) => Math.abs(parseInt(a.slice(i, i + 2), 16) - parseInt(b.slice(i, i + 2), 16)) <= slack);
}
