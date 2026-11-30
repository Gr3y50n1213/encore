// The progress bar of Now Playing: the phone's wavy one (Material 3 with Encore's tall
// handle, ui/player/ScrubBar.kt and the Roku's WaveBar). The wave stops a gap short of
// the handle and the faint track starts a gap after it, ending in a dot. It lies flat in
// a song's first moments, rises as the played part grows, and settles again before the
// end, so there is never a stub of a wave at either side. Pausing flattens it; with
// reduced motion it stays flat.
import { within } from "./dom";

export interface WaveShape {
  /** The played line, "" while there is none. */
  played: string;
  /** The track after the handle, "" when there is no room for it. */
  track: string;
  /** The handle's centre. */
  head: number;
  /** Whether the dot at the end shows. */
  dot: boolean;
  /** The wave's height above and below the middle. */
  amplitude: number;
}

function smooth(t: number): number {
  const x = Math.max(0, Math.min(1, t));
  return x * x * (3 - 2 * x);
}

function px(n: number): string {
  return String(Math.round(n * 100) / 100);
}

/**
 * The bar `width` pixels wide at `progress` (0 to 1). `unit` is one design pixel (the bar
 * is 32 of them high); `risen` is how far the wave is up (0 paused, 1 playing); `shift`
 * is how far it has travelled, in design pixels.
 */
export function waveShape(width: number, progress: number, unit: number, risen: number, shift: number): WaveShape {
  const u = unit;
  const middle = 16 * u;
  const length = 40 * u;
  const p = isFinite(progress) ? Math.max(0, Math.min(1, progress)) : 0;
  const head = Math.max(2 * u, Math.min(width - 2 * u, p * width));
  // The line's ends, whose round caps reach 2 further: 4 clear of the handle.
  const from = 2 * u;
  const to = head - 8 * u;
  const eased = smooth((to - from - length / 2) / (length * 1.5)) * smooth((width - 2 * u - head) / (length * 1.5));
  const amplitude = 3 * u * Math.max(0, Math.min(1, risen)) * eased;
  let played = "";
  if (to - from >= 6 * u) {
    const at = (x: number) => middle + amplitude * Math.sin((2 * Math.PI * (x + shift * u)) / length);
    if (amplitude < 0.05) {
      played = "M" + px(from) + " " + px(middle) + "L" + px(to) + " " + px(middle);
    } else {
      const step = 2 * u;
      played = "M" + px(from) + " " + px(at(from));
      for (let x = from + step; x < to; x += step) played += "L" + px(x) + " " + px(at(x));
      played += "L" + px(to) + " " + px(at(to));
    }
  }
  const first = head + 8 * u;
  const end = width - 2 * u;
  return {
    played: played,
    track: first < end - 2 * u ? "M" + px(first) + " " + px(middle) + "L" + px(end) + " " + px(middle) : "",
    head: head,
    dot: head + 6 * u <= end,
    amplitude: amplitude,
  };
}

const SVG = "http://www.w3.org/2000/svg";

function node(name: string, cls: string): SVGElement {
  const el = document.createElementNS(SVG, name) as SVGElement;
  el.setAttribute("class", cls);
  return el;
}

/** Whether the system asks for less movement. */
export function reducedMotion(): boolean {
  return !!window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
}

export interface WaveBar {
  el: SVGElement;
  /** Draws again; starts or stops the movement as needed. */
  update(): void;
  destroy(): void;
}

/** The bar, drawn from what `state` says each time. */
export function waveBar(state: () => { progress: number; playing: boolean }): WaveBar {
  const svg = node("svg", "wave");
  svg.setAttribute("aria-hidden", "true");
  svg.setAttribute("focusable", "false");
  const track = node("path", "wave-track");
  const played = node("path", "wave-played");
  const dot = node("circle", "wave-dot");
  const handle = node("rect", "wave-handle");
  [track, played, dot, handle].forEach((n) => svg.appendChild(n));
  const animated = !!window.requestAnimationFrame;
  let risen = -1;
  let shift = 0;
  let last = 0;
  let frame = 0;
  let gone = false;

  const draw = () => {
    // The layout's size (a TV's focus ring scales nothing here).
    const parent = svg.parentNode as HTMLElement | null;
    const width = parent ? parent.clientWidth : 0;
    const tall = parent ? parent.clientHeight : 0;
    if (width <= 0 || tall <= 0) return;
    const u = tall / 32;
    const shape = waveShape(width, state().progress, u, Math.max(0, risen), shift);
    track.setAttribute("d", shape.track || "M0 0");
    track.setAttribute("stroke-width", px(4 * u));
    played.setAttribute("d", shape.played || "M0 0");
    played.setAttribute("stroke-width", px(4 * u));
    played.setAttribute("data-amplitude", px(shape.amplitude / u));
    dot.setAttribute("cx", px(width - 2 * u));
    dot.setAttribute("cy", px(16 * u));
    dot.setAttribute("r", shape.dot ? px(2 * u) : "0");
    handle.setAttribute("x", px(shape.head - 2 * u));
    handle.setAttribute("y", px(4 * u));
    handle.setAttribute("width", px(4 * u));
    handle.setAttribute("height", px(24 * u));
    handle.setAttribute("rx", px(2 * u));
  };

  const step = (time: number) => {
    frame = 0;
    if (gone || !within(svg, document.body)) return;
    // About 30 pictures a second: enough for a slow wave, and kind to a TV.
    if (last !== 0 && time - last < 30) {
      frame = window.requestAnimationFrame(step);
      return;
    }
    const passed = last === 0 ? 0 : Math.min(100, time - last);
    last = time;
    const playing = state().playing;
    risen = playing ? Math.min(1, risen + passed / 500) : Math.max(0, risen - passed / 500);
    // One wavelength (40) every 1.33 s, toward the start.
    shift = (shift + passed * 0.03) % 40;
    // Under Sleep mode nothing of it can be seen.
    if (!document.querySelector(".layer .sleep")) draw();
    if (playing || risen > 0) frame = window.requestAnimationFrame(step);
  };

  const update = () => {
    if (gone) return;
    const still = !animated || reducedMotion();
    if (still) risen = 0;
    // Shown for the first time: as it should be, with no rising.
    else if (risen < 0) risen = state().playing ? 1 : 0;
    draw();
    if (!still && frame === 0 && (state().playing || risen > 0) && within(svg, document.body)) {
      last = 0;
      frame = window.requestAnimationFrame(step);
    }
  };

  window.addEventListener("resize", update);

  return {
    el: svg,
    update: update,
    destroy: () => {
      gone = true;
      if (frame !== 0) window.cancelAnimationFrame(frame);
      window.removeEventListener("resize", update);
    },
  };
}
