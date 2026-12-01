// Drawing the recap's pictures in their shapes: as SVG on the screens (every engine the
// player knows can clip a picture there, which CSS shapes can't), on a canvas for the
// share pictures.
import { cookie, Ink, pathData, Shape, standIn, Step } from "../../recap/shapes";
import { css, Tones } from "../../recap/tones";

/** A picture that has arrived: its address, and the loaded image where the server let the
 *  player read it (needed for a canvas that is saved). */
export interface Pic {
  url: string;
  image?: HTMLImageElement;
}

const SVG = "http://www.w3.org/2000/svg";
const XLINK = "http://www.w3.org/1999/xlink";

export function svgNode(name: string, attrs: { [name: string]: string | number }): SVGElement {
  const el = document.createElementNS(SVG, name) as SVGElement;
  Object.keys(attrs).forEach((key) => el.setAttribute(key, String(attrs[key])));
  return el;
}

let clips = 0;

function radiusOf(shape: Shape, w: number, h: number): number {
  const half = Math.min(w, h) / 2;
  return typeof shape === "number" ? Math.min(shape, half) : half;
}

function inkNode(ink: Ink): SVGElement {
  if (ink.circle) return svgNode("circle", { cx: ink.circle[0], cy: ink.circle[1], r: ink.circle[2], fill: css(ink.fill) });
  return svgNode("path", { d: pathData(ink.path || []), fill: css(ink.fill) });
}

/** A picture `w` by `h` pixels in `shape`, cropped to fill it; with none, stand-in art. */
export function artwork(w: number, h: number, shape: Shape, picture: Pic | undefined, variant: number, tones: Tones, extra: string = ""): SVGElement {
  const wide = Math.max(1, Math.round(w));
  const tall = Math.max(1, Math.round(h));
  const id = "rc-clip-" + ++clips;
  const svg = svgNode("svg", {
    class: "rc-art " + extra,
    width: wide,
    height: tall,
    viewBox: "0 0 " + wide + " " + tall,
    "aria-hidden": "true",
    focusable: "false",
  });
  const clip = svgNode("clipPath", { id: id });
  if (shape === "cookie" || shape === "badge") {
    clip.appendChild(svgNode("path", { d: pathData(cookie(shape === "cookie" ? 9 : 12, wide, tall)) }));
  } else {
    const r = radiusOf(shape, wide, tall);
    clip.appendChild(svgNode("rect", { x: 0, y: 0, width: wide, height: tall, rx: r, ry: r }));
  }
  const defs = svgNode("defs", {});
  defs.appendChild(clip);
  svg.appendChild(defs);
  const inside = svgNode("g", { "clip-path": "url(#" + id + ")" });
  if (picture) {
    const image = svgNode("image", { x: 0, y: 0, width: wide, height: tall, preserveAspectRatio: "xMidYMid slice" });
    image.setAttributeNS(XLINK, "xlink:href", picture.url);
    inside.appendChild(image);
    svg.setAttribute("data-picture", picture.url);
  } else {
    standIn(variant, wide, tall, tones).forEach((ink) => inside.appendChild(inkNode(ink)));
  }
  svg.appendChild(inside);
  return svg;
}

/** A plain filled shape, such as the playlist's cookie. */
export function blob(size: number, shape: "cookie" | "badge", fill: number): SVGElement {
  const side = Math.max(1, Math.round(size));
  const svg = svgNode("svg", { class: "rc-blob", width: side, height: side, viewBox: "0 0 " + side + " " + side, "aria-hidden": "true", focusable: "false" });
  svg.appendChild(svgNode("path", { d: pathData(cookie(shape === "cookie" ? 9 : 12, side, side)), fill: css(fill) }));
  return svg;
}

// --- Canvas. ---

function trace(ctx: CanvasRenderingContext2D, steps: Step[], x: number, y: number): void {
  steps.forEach((s) => {
    if (s[0] === "M") ctx.moveTo(x + s[1], y + s[2]);
    else if (s[0] === "L") ctx.lineTo(x + s[1], y + s[2]);
    else if (s[0] === "C") ctx.bezierCurveTo(x + s[1], y + s[2], x + s[3], y + s[4], x + s[5], y + s[6]);
    else ctx.closePath();
  });
}

function outline(ctx: CanvasRenderingContext2D, shape: Shape, x: number, y: number, w: number, h: number): void {
  ctx.beginPath();
  if (shape === "cookie" || shape === "badge") {
    trace(ctx, cookie(shape === "cookie" ? 9 : 12, w, h), x, y);
    return;
  }
  const r = radiusOf(shape, w, h);
  ctx.moveTo(x + r, y);
  ctx.arcTo(x + w, y, x + w, y + h, r);
  ctx.arcTo(x + w, y + h, x, y + h, r);
  ctx.arcTo(x, y + h, x, y, r);
  ctx.arcTo(x, y, x + w, y, r);
  ctx.closePath();
}

/** The same picture on a canvas. A picture the player may not read would spoil the canvas
 *  for saving, so stand-in art takes its place. */
export function paintArt(
  ctx: CanvasRenderingContext2D,
  x: number,
  y: number,
  w: number,
  h: number,
  shape: Shape,
  picture: Pic | undefined,
  variant: number,
  tones: Tones,
): void {
  ctx.save();
  outline(ctx, shape, x, y, w, h);
  ctx.clip();
  const image = picture && picture.image;
  const wide = image ? image.naturalWidth || image.width : 0;
  const tall = image ? image.naturalHeight || image.height : 0;
  if (image && wide > 0 && tall > 0) {
    // Cropped to fill, from the middle.
    const scale = Math.max(w / wide, h / tall);
    const cut = w / scale;
    const high = h / scale;
    ctx.drawImage(image, (wide - cut) / 2, (tall - high) / 2, cut, high, x, y, w, h);
  } else {
    standIn(variant, w, h, tones).forEach((ink) => {
      ctx.fillStyle = css(ink.fill);
      ctx.beginPath();
      if (ink.circle) ctx.arc(x + ink.circle[0], y + ink.circle[1], ink.circle[2], 0, 2 * Math.PI);
      else trace(ctx, ink.path || [], x, y);
      ctx.fill();
    });
  }
  ctx.restore();
}
