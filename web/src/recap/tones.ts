// The recap's colours, the same numbers as Android's RecapColour, RecapLab, RecapSeed and
// RecapTones (ADR android-0019): tonal roles made from each screen's own picture, at fixed
// CIELAB lightness steps, so every pair of words and ground reads whatever the art.
// Colours are 0xRRGGBB numbers.

export const MIN_CONTRAST = 4.5;
export const WHITE = 0xffffff;

export function red(c: number): number {
  return (c >> 16) & 255;
}
export function green(c: number): number {
  return (c >> 8) & 255;
}
export function blue(c: number): number {
  return c & 255;
}

export function rgb(r: number, g: number, b: number): number {
  const clamp = (v: number) => Math.max(0, Math.min(255, v));
  return (clamp(r) << 16) | (clamp(g) << 8) | clamp(b);
}

/** "#rrggbb"; -1 for anything else. */
export function fromHex(text: string): number {
  return /^#?[0-9a-fA-F]{6}$/.test(text) ? parseInt(text.replace("#", ""), 16) : -1;
}

export function css(c: number): string {
  return "#" + ("000000" + c.toString(16)).slice(-6);
}

/** An sRGB channel (0 to 255) in linear light. */
function linear(v: number): number {
  const s = v / 255;
  return s <= 0.04045 ? s / 12.92 : Math.pow((s + 0.055) / 1.055, 2.4);
}

/** WCAG relative luminance. */
export function luminance(c: number): number {
  return 0.2126 * linear(red(c)) + 0.7152 * linear(green(c)) + 0.0722 * linear(blue(c));
}

/** WCAG contrast ratio, 1 to 21. */
export function contrast(a: number, b: number): number {
  const la = luminance(a);
  const lb = luminance(b);
  return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05);
}

// --- CIELAB. ---

const XN = 0.95047;
const ZN = 1.08883;
const E = 216 / 24389;
const K = 24389 / 27;

export interface Lab {
  tone: number;
  chroma: number;
  hue: number;
}

export function labOf(c: number): Lab {
  const r = linear(red(c));
  const g = linear(green(c));
  const b = linear(blue(c));
  // No Math.cbrt in the oldest TV engines.
  const f = (t: number) => (t > E ? Math.pow(t, 1 / 3) : (K * t + 16) / 116);
  const x = f((0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / XN);
  const y = f(0.2126729 * r + 0.7151522 * g + 0.072175 * b);
  const z = f((0.0193339 * r + 0.119192 * g + 0.9503041 * b) / ZN);
  const aa = 500 * (x - y);
  const bb = 200 * (y - z);
  const hue = (Math.atan2(bb, aa) * 180) / Math.PI;
  return { tone: 116 * y - 16, chroma: Math.sqrt(aa * aa + bb * bb), hue: (hue + 360) % 360 };
}

function lightness(tone: number): number {
  const t = Math.max(0, Math.min(100, tone));
  return t > K * E ? Math.pow((t + 16) / 116, 3) : t / K;
}

function encode(value: number): number {
  const v = Math.max(0, Math.min(1, value));
  const s = v <= 0.0031308 ? v * 12.92 : 1.055 * Math.pow(v, 1 / 2.4) - 0.055;
  return Math.floor(s * 255 + 0.5);
}

/** -1 when the colour lies outside sRGB. */
function solve(tone: number, chroma: number, hue: number): number {
  const a = chroma * Math.cos((hue * Math.PI) / 180);
  const b = chroma * Math.sin((hue * Math.PI) / 180);
  const fy = (tone + 16) / 116;
  const inverse = (f: number) => (f * f * f > E ? f * f * f : (116 * f - 16) / K);
  const x = inverse(fy + a / 500) * XN;
  const y = lightness(tone);
  const z = inverse(fy - b / 200) * ZN;
  const r = 3.2404542 * x - 1.5371385 * y - 0.4985314 * z;
  const g = -0.969266 * x + 1.8760108 * y + 0.041556 * z;
  const bl = 0.0556434 * x - 0.2040259 * y + 1.0572252 * z;
  const inside = (v: number) => v >= -0.0008 && v <= 1.0008;
  return inside(r) && inside(g) && inside(bl) ? rgb(encode(r), encode(g), encode(bl)) : -1;
}

/** The colour of `tone` and `hue` with `chroma`, or with as much of it as the screen can
 *  show: the chroma gives way, the tone and hue stay. */
export function toneColour(tone: number, chroma: number, hue: number): number {
  let low = 0;
  let high = Math.max(0, chroma);
  const full = solve(tone, high, hue);
  if (full >= 0) return full;
  for (let i = 0; i < 20; i++) {
    const mid = (low + high) / 2;
    if (solve(tone, mid, hue) >= 0) low = mid;
    else high = mid;
  }
  const found = solve(tone, low, hue);
  if (found >= 0) return found;
  const v = encode(lightness(tone));
  return rgb(v, v, v);
}

// --- A picture's colour. ---

export interface Seed {
  main: number;
  /** A second colour well away from the first, when there is one; -1 else. */
  second: number;
}

export function seed(main: number, second: number = -1): Seed {
  return { main: main, second: second };
}

const BINS = 24;
const GREY_CHROMA = 8;
/** Past this chroma a pixel counts no more, so a wide ground can outweigh a vivid detail. */
const WEIGHT_CHROMA_MAX = 30;
/** Under this share of coloured pixels a picture counts as black and white. */
const COLOURED_SHARE = 0.03;
/** The second colour is at least this many bins (60 degrees) from the first. */
const APART = 4;
const SECOND_SHARE = 0.15;

/** The colour a picture leads with: its coloured pixels gathered by hue and weighted by
 *  how coloured they are (up to a limit). A picture with next to no colour gives its
 *  average. `pixels` are 0xRRGGBB; nothing when there are none. */
export function seedOf(pixels: number[]): Seed | undefined {
  if (pixels.length === 0) return undefined;
  const weight: number[] = [];
  const sums: number[][] = [];
  for (let i = 0; i < BINS; i++) {
    weight.push(0);
    sums.push([0, 0, 0]);
  }
  const all = [0, 0, 0];
  let coloured = 0;
  pixels.forEach((p) => {
    const lab = labOf(p);
    all[0] = (all[0] as number) + red(p);
    all[1] = (all[1] as number) + green(p);
    all[2] = (all[2] as number) + blue(p);
    if (lab.chroma < GREY_CHROMA || lab.tone < 8 || lab.tone > 96) return;
    coloured++;
    const bin = Math.max(0, Math.min(BINS - 1, Math.floor((lab.hue / 360) * BINS)));
    const counts = Math.min(lab.chroma, WEIGHT_CHROMA_MAX);
    weight[bin] = (weight[bin] as number) + counts;
    const sum = sums[bin] as number[];
    sum[0] = (sum[0] as number) + red(p) * counts;
    sum[1] = (sum[1] as number) + green(p) * counts;
    sum[2] = (sum[2] as number) + blue(p) * counts;
  });
  if (coloured < pixels.length * COLOURED_SHARE) {
    const n = pixels.length;
    return seed(rgb(Math.floor((all[0] as number) / n), Math.floor((all[1] as number) / n), Math.floor((all[2] as number) / n)));
  }
  // A hue and its two neighbours count together, so one colour split by a bin's edge is
  // not beaten by a smaller one.
  const at = (i: number) => weight[(i + BINS) % BINS] as number;
  const around = (i: number) => at(i - 1) * 0.5 + at(i) + at(i + 1) * 0.5;
  const colourAt = (i: number) => {
    let r = 0;
    let g = 0;
    let b = 0;
    let w = 0;
    for (let d = -1; d <= 1; d++) {
      const sum = sums[(i + d + BINS) % BINS] as number[];
      r += sum[0] as number;
      g += sum[1] as number;
      b += sum[2] as number;
      w += at(i + d);
    }
    return rgb(Math.floor(r / w), Math.floor(g / w), Math.floor(b / w));
  };
  let first = 0;
  for (let i = 1; i < BINS; i++) if (around(i) > around(first)) first = i;
  let second = -1;
  for (let i = 0; i < BINS; i++) {
    const away = Math.min(Math.abs(i - first), BINS - Math.abs(i - first));
    if (at(i) > 0 && away >= APART && (second < 0 || around(i) > around(second))) second = i;
  }
  if (second >= 0 && around(second) < around(first) * SECOND_SHARE) second = -1;
  return seed(colourAt(first), second >= 0 ? colourAt(second) : -1);
}

// --- The roles. ---

/** One screen's colour roles. Always dark. */
export interface Tones {
  ground: number;
  /** Grouped rows. */
  container: number;
  /** Chips, the snippet card, secondary buttons. */
  containerHigh: number;
  /** The part of a progress bar still to come. */
  track: number;
  accent: number;
  onAccent: number;
  soft: number;
  onSoft: number;
  /** Secondary words on the ground and containers. Titles are white. */
  text: number;
  badge: number;
  onBadge: number;
}

/** A seed this colourful or more gives the full palette; a greyer one less of it. */
const FULL_CHROMA = 30;

export function tonesOf(from: Seed): Tones {
  const lab = labOf(from.main);
  const strength = Math.max(0, Math.min(1, lab.chroma / FULL_CHROMA));
  const tone = (t: number, c: number) => toneColour(t, c * strength, lab.hue);
  const other = from.second >= 0 ? labOf(from.second).hue : (lab.hue + 150) % 360;
  return {
    ground: tone(10, 20),
    container: tone(18, 26),
    containerHigh: tone(25, 28),
    track: tone(30, 28),
    accent: tone(82, 44),
    onAccent: tone(15, 30),
    soft: tone(91, 18),
    onSoft: tone(15, 30),
    text: tone(91, 14),
    badge: toneColour(90, 48 * strength, other),
    onBadge: toneColour(14, 24 * strength, other),
  };
}

/** The year's colours when the recap gives none: one for each screen, in order. */
export const DEFAULTS: number[] = [0x7c5cd6, 0x1f8aa8, 0xc4466f, 0x1f9580, 0x3f74c4, 0xd2622f];

/** The year's colours for screens without a picture of their own: the recap's coloured
 *  ones (near-greys left out), then the defaults. */
export function yearColours(palette: string[]): number[] {
  const mine = palette.map(fromHex).filter((c) => c >= 0 && labOf(c).chroma >= 20);
  return mine.concat(DEFAULTS);
}

export type Role = "welcome" | "artist" | "songs" | "album" | "minutes" | "share" | "playlist";

/** The `n`th year colour whose hue is at least 50 degrees from those taken before it. */
function apart(years: number[], n: number): number {
  const taken = [years[0] as number];
  const far = (a: number, b: number) => {
    const d = Math.abs(labOf(a).hue - labOf(b).hue);
    return Math.min(d, 360 - d) >= 50;
  };
  for (let i = 0; i < years.length && taken.length <= n; i++) {
    const c = years[i] as number;
    if (taken.every((t) => far(c, t))) taken.push(c);
  }
  return n < taken.length ? (taken[n] as number) : (years[n % years.length] as number);
}

/** A screen's colours: from its own picture, else one of the year's colours. */
export function screenTones(palette: string[], role: Role, own?: Seed): Tones {
  if (own) return tonesOf(own);
  const years = yearColours(palette);
  const nth: { [role in Role]: number } = { welcome: 0, minutes: 0, artist: 1, songs: 2, album: 3, share: 1, playlist: 2 };
  return tonesOf(seed(nth[role] === 0 ? (years[0] as number) : apart(years, nth[role])));
}
