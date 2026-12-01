// The 9:16 share pictures, drawn on a canvas on this device: what is shown is what is
// saved. Designed 270 by 480, drawn at 1080 by 1920 (half that on a TV, which only shows
// them). The same four as Android's (RecapShare.kt).
import * as words from "../../recap/model";
import { Recap, TopSong } from "../../recap/model";
import { mosaic } from "../../recap/shapes";
import { css, Tones, WHITE } from "../../recap/tones";
import { paintArt, Pic } from "./art";
import { RecapData } from "./data";

export const PICTURE_W = 270;
export const PICTURE_H = 480;
const PAD = 22;
const INNER = PICTURE_W - 2 * PAD;
/** The most of the picture the words may take. */
const MOST_WORDS = 0.76;
const SCALES = [1, 0.86, 0.74, 0.63, 0.54, 0.46];
const FAMILY = "'Encore Inter', sans-serif";

interface Line {
  text: string;
  x: number;
  /** From the top of the block. */
  y: number;
  size: number;
  weight: number;
  colour: number;
  leading: number;
}

/** Words set one under another, measured as they are added. */
class Block {
  lines: Line[] = [];
  height = 0;

  /** `k`: the canvas's pixels per design pixel. */
  constructor(
    private readonly ctx: CanvasRenderingContext2D,
    private readonly k: number,
  ) {}

  // Letters are set at the size they are drawn at: an engine that sets small type and
  // then enlarges it spaces it unevenly.
  private font(size: number, weight: number): void {
    this.ctx.font = weight + " " + size * this.k + "px " + FAMILY;
  }

  private measure(text: string, size: number, weight: number): number {
    this.font(size, weight);
    return this.ctx.measureText(text).width / this.k;
  }

  /** The lines `text` takes in `width`; whether a word had to be cut. */
  private wrap(text: string, size: number, weight: number, width: number): { lines: string[]; cut: boolean } {
    const lines: string[] = [];
    let cut = false;
    let line = "";
    text.split(/\s+/).forEach((word) => {
      if (word === "") return;
      const tried = line === "" ? word : line + " " + word;
      if (this.measure(tried, size, weight) <= width) {
        line = tried;
        return;
      }
      if (line !== "") lines.push(line);
      line = word;
      while (this.measure(line, size, weight) > width && line.length > 1) {
        cut = true;
        let n = line.length - 1;
        while (n > 1 && this.measure(line.slice(0, n), size, weight) > width) n--;
        lines.push(line.slice(0, n));
        line = line.slice(n);
      }
    });
    if (line !== "") lines.push(line);
    return { lines: lines, cut: cut };
  }

  gap(height: number): void {
    this.height += height;
  }

  add(text: string, size: number, weight: number, colour: number, o: { x?: number; width?: number; leading?: number } = {}): void {
    const leading = o.leading || 1.3;
    const x = o.x || 0;
    this.wrap(text, size, weight, o.width || INNER - x).lines.forEach((line) => {
      this.lines.push({ text: line, x: x, y: this.height, size: size, weight: weight, colour: colour, leading: leading });
      this.height += size * leading;
    });
  }

  /** Big words: smaller until they take `most` lines with no word cut, never under
   *  `smallest`; then wrapped over as many lines as they need. */
  headline(text: string, size: number, smallest: number, most: number, colour: number): void {
    let s = words.tight(text) ? size : Math.max(smallest, size * words.OTHER_SCRIPTS);
    for (;;) {
      const tried = this.wrap(text, s, 900, INNER);
      if ((tried.lines.length <= most && !tried.cut) || s <= smallest) break;
      s = Math.max(smallest, s * 0.94);
    }
    this.add(text, s, 900, colour, { leading: 1.08 });
  }

  /** One line made to fit the width. */
  oneLine(text: string, size: number, colour: number): void {
    let s = size;
    while (s > 12 && this.measure(text, s, 900) > INNER) s *= 0.94;
    this.add(text, s, 900, colour, { leading: 1.08, width: 10 * PICTURE_W });
  }

  paint(x: number, y: number): void {
    const ctx = this.ctx;
    const k = this.k;
    ctx.save();
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.textBaseline = "alphabetic";
    ctx.textAlign = "left";
    this.lines.forEach((l) => {
      this.font(l.size, l.weight);
      ctx.fillStyle = css(l.colour);
      ctx.fillText(l.text, (x + l.x) * k, (y + l.y + (l.size * (l.leading - 1)) / 2 + l.size * 0.8) * k);
    });
    ctx.restore();
  }
}

const BRAND = "Encore";

/** Art above, words below; the words make themselves smaller before the art goes. */
function artAndWords(
  ctx: CanvasRenderingContext2D,
  k: number,
  t: Tones,
  art: Pic | undefined,
  set: (block: Block, scale: number) => void,
): void {
  let block = new Block(ctx, k);
  let total = 0;
  for (let i = 0; i < SCALES.length; i++) {
    const scale = SCALES[i] as number;
    block = new Block(ctx, k);
    set(block, scale);
    block.gap(10 * scale);
    block.add(BRAND, 12, 900, t.accent);
    total = block.height + 36;
    if (total <= PICTURE_H * MOST_WORDS) break;
  }
  const top = Math.max(0, PICTURE_H - total);
  ctx.fillStyle = css(t.container);
  ctx.fillRect(0, 0, PICTURE_W, PICTURE_H);
  if (top > 0) paintArt(ctx, 0, 0, PICTURE_W, top, 0, art, 0, t);
  block.paint(PAD, top + 18);
}

/** Draws one picture over the whole canvas. */
export function drawPicture(canvas: HTMLCanvasElement, kind: words.Picture, data: RecapData, t: Tones): void {
  const ctx = canvas.getContext("2d");
  if (!ctx) return;
  const r: Recap = data.recap;
  const scale = canvas.width / PICTURE_W;
  ctx.setTransform(scale, 0, 0, scale, 0, 0);
  const label = words.pictureLabel(r, kind);
  const size = (design: number, s: number) => Math.max(6, design * s);
  const artist = r.artist;
  const songs = r.songs;
  const album = r.album;
  const time = r.time;
  if (kind === "artist" && artist) {
    artAndWords(ctx, scale, t, data.pictures.artist, (b, s) => {
      b.add(label, size(13, s), 800, t.badge);
      b.gap(4);
      b.headline(artist.name, size(34, s), size(18, s), 2, WHITE);
      b.gap(4);
      b.add(words.listened(artist.listenedMs) + " together", size(14, s), 600, t.text);
    });
  } else if (kind === "songs" && songs) {
    const first = songs.top[0] as TopSong;
    artAndWords(ctx, scale, t, data.pictures.songs[first.item], (b, s) => {
      b.add(label, size(13, s), 800, t.badge);
      b.gap(8);
      songs.top.forEach((song, i) => {
        if (i > 0) b.gap(6 * s);
        const at = b.height;
        b.add(String(i + 1), size(14, s), 900, t.accent, { x: 0, width: 18 });
        b.height = at;
        b.add(song.title, size(14, s), 800, WHITE, { x: 18 });
        if (song.artist !== "") b.add(song.artist, size(11, s), 600, t.text, { x: 18 });
      });
    });
  } else if (kind === "album" && album) {
    artAndWords(ctx, scale, t, data.pictures.album, (b, s) => {
      b.add(label, size(13, s), 800, t.badge);
      b.gap(4);
      b.headline(album.name, size(30, s), size(18, s), 2, WHITE);
      b.gap(4);
      if (album.artist !== "") b.add(album.artist, size(14, s), 800, WHITE);
      b.gap(4);
      b.add(words.albumBadgeSays(album), size(13, s), 600, t.text);
    });
  } else if (kind === "minutes" && time) {
    ctx.fillStyle = css(t.ground);
    ctx.fillRect(0, 0, PICTURE_W, PICTURE_H);
    const head = new Block(ctx, scale);
    head.add(label, 13, 800, t.badge);
    head.gap(10);
    head.oneLine(words.count(time.minutes), 72, t.accent);
    head.headline(words.minutesLabel(time.minutes), 24, 16, 2, WHITE);
    head.paint(PAD, PAD);
    const foot = new Block(ctx, scale);
    foot.add(BRAND, 12, 900, t.accent);
    const bottom = PICTURE_H - PAD - foot.height;
    foot.paint(PAD, bottom);
    const top = PAD + head.height + 18;
    const room = bottom - 18 - top;
    const pictures = data.collagePictures();
    mosaic(INNER, room, 8, pictures.length, 0.75).forEach((p, i) => {
      paintArt(ctx, PAD + p.x, top + p.y, p.w, p.h, p.shape, pictures[i % Math.max(1, pictures.length)], i, t);
    });
  }
}

/** Calls back once the recap's weights are ready for a canvas. */
export function whenFontsArrive(then: () => void): void {
  const fonts = (document as unknown as { fonts?: { load(font: string): Promise<unknown> } }).fonts;
  if (!fonts || !fonts.load) return;
  Promise.all([600, 800, 900].map((weight) => fonts.load(weight + " 20px 'Encore Inter'"))).then(then, () => undefined);
}

// --- Saving and sharing (browsers; a TV does neither). ---

interface ShareNavigator {
  canShare?(data: { files: unknown[] }): boolean;
  share?(data: { files: unknown[]; title: string }): Promise<void>;
}

type FileMaker = new (parts: unknown[], name: string, options: { type: string }) => unknown;

function fileOf(blob: unknown, name: string): unknown {
  const Maker = (window as unknown as { File: FileMaker }).File;
  return new Maker([blob], name, { type: "image/png" });
}

/** Whether this browser can hand a picture to another app. */
export function canShare(): boolean {
  const nav = navigator as unknown as ShareNavigator;
  try {
    return !!nav.share && !!nav.canShare && nav.canShare({ files: [fileOf("x", "x.png")] });
  } catch (e) {
    return false;
  }
}

function blobOf(canvas: HTMLCanvasElement): Promise<Blob> {
  return new Promise((resolve, reject) => {
    canvas.toBlob((blob) => {
      if (blob) resolve(blob);
      else reject(new Error("no picture"));
    }, "image/png");
  });
}

/** The picture as a PNG download. */
export function savePicture(canvas: HTMLCanvasElement, name: string): Promise<void> {
  return blobOf(canvas).then((blob) => {
    const url = URL.createObjectURL(blob);
    const link = document.createElement("a");
    link.href = url;
    link.setAttribute("download", name);
    document.body.appendChild(link);
    link.click();
    document.body.removeChild(link);
    window.setTimeout(() => URL.revokeObjectURL(url), 30000);
  });
}

/** Opens the system's share sheet with the picture. A sheet closed again is no failure. */
export function sharePicture(canvas: HTMLCanvasElement, name: string, title: string): Promise<void> {
  const nav = navigator as unknown as ShareNavigator;
  return blobOf(canvas)
    .then((blob) => (nav.share ? nav.share({ files: [fileOf(blob, name)], title: title }) : Promise.reject(new Error("no sharing"))))
    .then(undefined, (error: { name?: string }) => {
      if (!error || error.name !== "AbortError") throw error;
    });
}
