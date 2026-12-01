// The recap's expressive shapes and where its pictures sit, as plain numbers: the screens
// draw them as SVG, the share pictures on a canvas.
import { Tones } from "./tones";

/** A path step: move, line, cubic curve or close. */
export type Step = ["M" | "L", number, number] | ["C", number, number, number, number, number, number] | ["Z"];

/** A scalloped circle with `lobes` bumps, the first at the top, filling `w` by `h`. */
export function cookie(lobes: number, w: number, h: number): Step[] {
  const depth = lobes > 10 ? 0.055 : 0.07;
  const points = lobes * 20;
  const steps: Step[] = [];
  for (let i = 0; i < points; i++) {
    const angle = (2 * Math.PI * i) / points;
    const r = (1 - depth + depth * Math.cos(angle * lobes)) / 2;
    steps.push([i === 0 ? "M" : "L", w / 2 + w * r * Math.sin(angle), h / 2 - h * r * Math.cos(angle)]);
  }
  steps.push(["Z"]);
  return steps;
}

function round(n: number): number {
  return Math.round(n * 100) / 100;
}

export function pathData(steps: Step[]): string {
  return steps
    .map((s) => {
      const numbers: number[] = [];
      for (let i = 1; i < s.length; i++) numbers.push(round(s[i] as number));
      return s[0] + numbers.join(" ");
    })
    .join("");
}

/** A piece of stand-in art: a filled path, or a filled circle. */
export interface Ink {
  fill: number;
  path?: Step[];
  circle?: [number, number, number];
}

/** What stands in for a picture there isn't: a few large shapes in the screen's colours,
 *  one of four by `variant`, on a ground of its own. */
export function standIn(variant: number, w: number, h: number, t: Tones): Ink[] {
  const d = Math.max(w, h);
  const deep = t.onAccent;
  const inks: Ink[] = [{ fill: t.containerHigh, path: [["M", 0, 0], ["L", w, 0], ["L", w, h], ["L", 0, h], ["Z"]] }];
  const circle = (fill: number, x: number, y: number, r: number) => inks.push({ fill: fill, circle: [x, y, r] });
  const kind = ((Math.floor(variant) % 4) + 4) % 4;
  if (kind === 0) {
    circle(t.accent, w * 0.72, h * 0.28, d * 0.38);
    inks.push({ fill: deep, path: [["M", 0, h * 0.76], ["C", w * 0.35, h * 0.45, w * 0.65, h * 0.9, w, h * 0.68], ["L", w, h], ["L", 0, h], ["Z"]] });
  } else if (kind === 1) {
    circle(t.accent, w * 0.34, h * 0.66, d * 0.36);
    circle(deep, w * 0.34, h * 0.66, d * 0.13);
  } else if (kind === 2) {
    inks.push({ fill: t.accent, path: [["M", -w * 0.05, h], ["L", w * 0.52, h * 0.16], ["L", w * 1.05, h], ["Z"]] });
    circle(t.badge, w * 0.52, h * 0.66, d * 0.13);
  } else {
    circle(t.badge, w * 0.5, h * 0.5, d * 0.3);
    for (let k = 0; k < 3; k++) {
      const y = h * (0.68 + k * 0.11);
      const steps: Step[] = [];
      for (let i = 0; i <= 24; i++) {
        steps.push([i === 0 ? "M" : "L", (w * i) / 24, y + h * 0.025 * Math.sin((2 * Math.PI * i) / 12 + k)]);
      }
      steps.push(["L", w, h], ["L", 0, h], ["Z"]);
      inks.push({ fill: k % 2 === 0 ? deep : t.accent, path: steps });
    }
  }
  return inks;
}

/** A shape: the 9-sided cookie, the 12-sided badge, a corner radius, or "full" (a circle,
 *  or a pill when it isn't square). */
export type Shape = "cookie" | "badge" | "full" | number;

export interface Piece {
  x: number;
  y: number;
  w: number;
  h: number;
  shape: Shape;
}

/** The welcome's four shapes, inside `w` by `h`: a cookie, a circle, a rounded square and
 *  a tall pill, centred. The design is 390 by 420. */
export function collage(w: number, h: number): { scale: number; pieces: Piece[] } {
  const s = Math.max(0, Math.min(w / 390, h / 420));
  const left = (w - 390 * s) / 2;
  const top = (h - 420 * s) / 2;
  const at = (x: number, y: number, wide: number, tall: number, shape: Shape): Piece => ({
    x: left + x * s,
    y: top + y * s,
    w: wide * s,
    h: tall * s,
    shape: shape,
  });
  return {
    scale: s,
    pieces: [at(0, 0, 200, 200, "cookie"), at(208, 24, 166, 166, "full"), at(30, 232, 156, 156, 40 * s), at(212, 214, 150, 200, "full")],
  };
}

/** Covers in large shapes filling `w` by `h`: a circle beside a rounded square, over a
 *  square beside a long pill. With fewer pictures, fewer and larger shapes; with none,
 *  four stand-ins. `unit` scales the corners. */
export function mosaic(w: number, h: number, gap: number, pictures: number, unit: number): Piece[] {
  const n = pictures <= 0 ? 4 : Math.min(pictures, 4);
  const upper = n >= 3 ? ((h - gap) * 190) / 310 : h;
  const lower = h - gap - upper;
  const pieces: Piece[] = [];
  const first = n >= 2 ? ((w - gap) * 190) / 330 : w;
  pieces.push({ x: 0, y: 0, w: first, h: upper, shape: n === 1 ? "cookie" : "full" });
  if (n >= 2) pieces.push({ x: first + gap, y: 0, w: w - gap - first, h: upper, shape: 44 * unit });
  if (n >= 3) {
    const small = n >= 4 ? ((w - gap) * 120) / 330 : 0;
    const y = upper + gap;
    if (n >= 4) pieces.push({ x: 0, y: y, w: small, h: lower, shape: 36 * unit });
    const x = n >= 4 ? small + gap : 0;
    pieces.push({ x: x, y: y, w: w - x, h: lower, shape: "full" });
  }
  return pieces;
}

/** A wavy line from the left up to `progress` of `width`, then the straight rest after a
 *  gap: the story's progress and the snippet's. */
export function wave(width: number, progress: number, middle: number, amplitude: number, length: number, gap: number, phase: number): { played: string; rest: string } {
  const end = Math.max(0, Math.min(1, progress)) * width;
  let played = "";
  if (end > 0.5) {
    const at = (x: number) => middle + amplitude * Math.sin((2 * Math.PI * (x + phase)) / length);
    const step = length / 12;
    played = "M0 " + round(at(0));
    for (let x = step; x < end; x += step) played += "L" + round(x) + " " + round(at(x));
    played += "L" + round(end) + " " + round(at(end));
  }
  const from = end > 0.5 ? end + gap : 0;
  return { played: played, rest: from < width - 1 ? "M" + round(from) + " " + round(middle) + "L" + round(width) + " " + round(middle) : "" };
}
