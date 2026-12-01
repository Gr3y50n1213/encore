// The recap's screens (ADR web-0002): each built from what is known now, then sized to the
// window. A window at least 700 wide and wider than it is tall gets two panes; the rest
// one column. The picture gives way to the words, and a screen scrolls only when it
// still doesn't fit. Sizes are in rem, ten design pixels each (story.ts sets the rem).
import { Song } from "../../media/model";
import * as words from "../../recap/model";
import { Picture, picturesOf, Recap, TopSong } from "../../recap/model";
import { collage, mosaic, Piece, wave } from "../../recap/shapes";
import { css, Role, screenTones, Tones, WHITE } from "../../recap/tones";
import { Child, fill, h, icon, setCover, toggleClass } from "../dom";
import { artwork, blob, Pic, svgNode } from "./art";
import { RecapData } from "./data";
import { canShare, drawPicture, PICTURE_H, PICTURE_W } from "./picture";
import { SnippetState } from "./snippet";

export interface Status {
  soundOn: boolean;
  /** The song this screen's sound is on; "" for none. */
  hearing: string;
  sound: SnippetState;
  paused: boolean;
}

export interface Actions {
  next(): void;
  close(): void;
  hear(item: string): void;
  playAlbum(): void;
  playPlaylist(shuffle: boolean): void;
  playFrom(index: number): void;
  toPlaylist(): void;
  watchAgain(): void;
  share(canvas: HTMLCanvasElement, kind: Picture): void;
  save(canvas: HTMLCanvasElement, kind: Picture): void;
  /** Which share picture is in the middle. */
  showing(index: number): void;
}

export interface View {
  data: RecapData;
  tones: Tones;
  tv: boolean;
  wide: boolean;
  /** TVs and reduced motion: nothing moves by itself. */
  still: boolean;
  /** Pixels per design pixel. */
  unit: number;
  /** The share picture in the middle. */
  shareAt: number;
  actions: Actions;
}

export interface Screen {
  /** Under the top row. */
  body: HTMLElement[];
  /** Sizes what depends on the room, once on screen. */
  layout(): void;
  update(status: Status): void;
  /** Draws what moves: the snippet's line. */
  tick?(progress: number, phase: number): void;
}

export function toneFor(data: RecapData, role: Role): Tones {
  return screenTones(data.recap.colours, role, data.pictures.seeds[role]);
}

// --- Pieces. ---

function ink<T extends HTMLElement>(el: T, colour: number, ground?: number): T {
  el.style.color = css(colour);
  if (ground !== undefined) el.style.backgroundColor = css(ground);
  return el;
}

/** A name set apart, so one written right to left keeps its own direction and doesn't turn
 *  the line around. */
function named(text: string): HTMLElement {
  return h("span", { class: "rc-name", attrs: { dir: "auto" } }, [text]);
}

interface Fit {
  el: HTMLElement;
  size: number;
  smallest: number;
  most: number;
  one: boolean;
  prefer: boolean;
}

interface HeadOptions {
  tag?: "h1" | "h2" | "p" | "div";
  colour?: number;
  smallest?: number;
  most?: number;
  /** A number: one line, as small as it takes. */
  one?: boolean;
  /** A short name keeps to one line if a little smaller does it. */
  prefer?: boolean;
  extra?: string;
  /** Always read from the left (the year's mark). */
  ltr?: boolean;
}

/** The least size, of its own, at which a name is still kept to one line. */
const ONE_LINE_FROM = 0.72;
const SHRINK = 0.94;
const LINE = 1.1;

/** Big words, sized once they are on screen: never cut off. */
function headline(fits: Fit[], text: string, size: number, o: HeadOptions = {}): HTMLElement {
  const latin = words.tight(text);
  const design = latin ? size : size * words.OTHER_SCRIPTS;
  const el = h(o.tag || "div", { class: "rc-head" + (latin ? "" : " rc-roomy") + (o.extra ? " " + o.extra : ""), attrs: { dir: o.ltr ? "ltr" : "auto" } }, [text]);
  ink(el, o.colour === undefined ? WHITE : o.colour);
  el.style.fontSize = design / 10 + "rem";
  if (latin) el.style.letterSpacing = (size >= 80 ? -0.05 : size >= 40 ? -0.035 : -0.015) + "em";
  fits.push({ el: el, size: design, smallest: Math.min(design, o.smallest || 24), most: o.most || 3, one: !!o.one, prefer: !!o.prefer });
  return el;
}

function fitHeadline(f: Fit, unit: number): void {
  const el = f.el;
  if (el.clientWidth <= 0) return;
  let size = f.size;
  const set = () => (el.style.fontSize = size / 10 + "rem");
  const across = () => el.scrollWidth <= el.clientWidth + 1;
  const shrink = (floor: number) => {
    size = Math.max(floor, size * SHRINK);
    set();
  };
  set();
  el.style.wordWrap = "normal";
  if (f.one || f.prefer) {
    el.style.whiteSpace = "nowrap";
    const floor = f.one ? 16 : f.size * ONE_LINE_FROM;
    while (!across() && size > floor) shrink(floor);
    if (f.one || across()) return;
    size = f.size;
    set();
  }
  el.style.whiteSpace = "normal";
  const roomy = /\brc-roomy\b/.test(el.className);
  const lines = () => Math.round(el.clientHeight / (size * unit * (roomy ? 1.4 : LINE)));
  while ((!across() || lines() > f.most) && size > f.smallest) shrink(f.smallest);
  // A word wider than the screen even so: it breaks, rather than be lost.
  if (!across()) el.style.wordWrap = "break-word";
}

function para(cls: string, colour: number, children: Child[]): HTMLElement {
  return ink(h("p", { class: cls }, children), colour);
}

interface Press {
  label: string;
  icon?: string;
  run: () => void;
  ground: number;
  colour: number;
  extra?: string;
  /** Its name for keeping the focus. */
  key: string;
  primary?: boolean;
  /** The icon alone shows; the label is spoken. */
  bare?: boolean;
  disabled?: boolean;
  weight?: number;
}

function press(p: Press): HTMLButtonElement {
  const attrs: { [name: string]: string } = { "data-key": p.key };
  if (p.primary) attrs["data-primary"] = "";
  if (p.bare) attrs.title = p.label;
  const el = h("button", { class: p.extra || "rc-pill", label: p.bare ? p.label : undefined, onClick: p.run, attrs: attrs }, [
    p.icon ? icon(p.icon) : null,
    p.bare ? null : h("span", {}, [p.label]),
  ]);
  if (p.disabled) el.disabled = true;
  if (p.weight) {
    el.style.flexGrow = String(p.weight);
    el.style.webkitFlexGrow = String(p.weight);
  }
  return ink(el, p.colour, p.ground) as HTMLButtonElement;
}

/** Buttons side by side as one: round at the ends, small corners between. */
function group(presses: Press[]): HTMLElement {
  return h(
    "div",
    { class: "rc-group" },
    presses.map((p, i) => {
      p.extra = "rc-part" + (i === 0 ? " rc-first" : "") + (i === presses.length - 1 ? " rc-last" : "") + (p.bare ? " rc-only" : "");
      return press(p);
    }),
  );
}

/** Where a picture goes: sized and drawn by `layout`. */
function room(extra: string, children: Child[] = []): HTMLElement {
  return h("div", { class: "rc-room " + extra }, children);
}

function place(el: HTMLElement, x: number, y: number, w: number, tall: number): HTMLElement {
  el.style.left = x + "px";
  el.style.top = y + "px";
  el.style.width = w + "px";
  el.style.height = tall + "px";
  return el;
}

function enters<T extends HTMLElement | SVGElement>(el: T, after: number): T {
  el.setAttribute("class", (el.getAttribute("class") || "") + " rc-enter");
  const style = (el as HTMLElement).style as CSSStyleDeclaration & { webkitAnimationDelay: string };
  style.animationDelay = after + "ms";
  style.webkitAnimationDelay = after + "ms";
  return el;
}

/** A shaped picture placed in a box of its own, which can move without being redrawn. */
function framed(piece: Piece, picture: Pic | undefined, variant: number, t: Tones, extra: string): HTMLElement {
  const box = h("div", { class: "rc-piece " + extra }, []);
  place(box, piece.x, piece.y, piece.w, piece.h);
  box.appendChild(artwork(piece.w, piece.h, piece.shape, picture, variant, t));
  return box;
}

/** In one column, a picture's room ends where the picture does, so the words follow. */
function settle(el: HTMLElement, height: number): void {
  el.style.flex = "0 0 auto";
  el.style.minHeight = "0";
  el.style.height = height + "px";
}

/** A small cover in a list; shapes in the screen's colours where there is none. */
function thumb(song: Song | undefined, t: Tones, variant: number, extra: string = ""): HTMLElement {
  const box = h("span", { class: "rc-thumb " + extra });
  const shapes = artwork(48, 48, 0, undefined, variant, t);
  box.appendChild(shapes);
  if (song && song.art !== "") {
    setCover(box, song.art);
    // Once the cover is there, nothing shows from behind round its corners.
    const img = box.querySelector("img");
    if (img) {
      img.addEventListener("load", () => {
        if (shapes.parentNode === box) box.removeChild(shapes);
      });
    }
  }
  return box;
}

/** The square play button with round corners. */
function squircle(item: string, title: string, t: Tones, run: () => void, extra: string): { el: HTMLButtonElement; set(playing: boolean): void } {
  const el = press({ label: "Play " + title, icon: "play_arrow_fill", run: run, ground: t.accent, colour: t.onAccent, extra: "rc-squircle " + extra, key: "hear-" + item, bare: true });
  let on = false;
  return {
    el: el,
    set: (playing) => {
      if (playing === on) return;
      on = playing;
      fill(el, [icon(playing ? "pause_fill" : "play_arrow_fill")]);
      el.setAttribute("aria-label", playing ? "Pause" : "Play " + title);
      el.setAttribute("title", playing ? "Pause" : "Play " + title);
    },
  };
}

function playingNow(status: Status, item: string): boolean {
  return item === status.hearing && status.soundOn && !status.paused && status.sound === "playing";
}

/** Why a song is quiet; "" when it isn't. */
export function quietNote(status: Status, item: string): string {
  if (!status.soundOn) return "Sound off";
  if (item !== status.hearing) return "";
  return status.sound === "offline" ? "Offline" : status.sound === "gone" ? "Not in your library now" : "";
}

// --- Layouts. ---

/** One column: what scrolls, and the buttons that stay at the foot. */
function column(content: Child[], foot: Child[], footClass: string = ""): HTMLElement[] {
  const mid = h("div", { class: "rc-mid" }, [h("div", { class: "rc-scroll scroll" }, content)]);
  return foot.length > 0 ? [mid, h("div", { class: "rc-foot " + footClass }, foot)] : [mid];
}

/** Two panes: the picture in one half, the words and buttons in the other. */
function panes(left: HTMLElement, right: HTMLElement): HTMLElement[] {
  return [h("div", { class: "rc-panes" }, [left, right])];
}

function picturePane(content: Child[]): HTMLElement {
  return h("div", { class: "rc-pane" }, content);
}

function wordPane(content: Child[]): HTMLElement {
  return h("div", { class: "rc-pane rc-words scroll" }, [h("div", { class: "rc-centre" }, content)]);
}

interface Parts {
  fits: Fit[];
  /** Run after the words are sized, so the pictures get what is left. */
  sizes: Array<() => void>;
}

function screen(view: View, parts: Parts, body: HTMLElement[], update?: (status: Status) => void, tick?: (progress: number, phase: number) => void): Screen {
  return {
    body: body,
    layout: () => {
      parts.fits.forEach((f) => fitHeadline(f, view.unit));
      parts.sizes.forEach((size) => size());
    },
    update: update || (() => undefined),
    tick: tick,
  };
}

// --- 1, welcome. ---

function welcome(view: View): Screen {
  const r = view.data.recap;
  const t = view.tones;
  const parts: Parts = { fits: [], sizes: [] };
  const art = room("rc-collage");
  const note = words.welcomeNote(r);
  const text = h("div", { class: "rc-welcome" }, [
    headline(parts.fits, words.mark(r), 128, { colour: t.text, one: true, extra: "rc-mark", ltr: true }),
    headline(parts.fits, words.WELCOME_TITLE, 30, { tag: "h1" }),
    note !== "" ? para("rc-note", t.text, [note]) : null,
  ]);
  const play = press({
    label: words.WELCOME_BUTTON,
    icon: "play_arrow_fill",
    run: view.actions.next,
    ground: t.accent,
    colour: t.onAccent,
    extra: "rc-pill rc-big",
    key: "play-year",
    primary: true,
  });
  parts.sizes.push(() => {
    const pictures = view.data.collagePictures();
    const found = collage(art.clientWidth, art.clientHeight);
    fill(
      art,
      found.pieces.map((piece, i) => {
        const motion = i === 0 ? "rc-spin" : "rc-bob rc-bob-" + i;
        const box = framed(piece, pictures[i], i, t, "");
        const moving = h("div", { class: "rc-moves " + motion }, [box.firstChild]);
        box.appendChild(moving);
        return enters(box, i * 90);
      }),
    );
  });
  const body = view.wide
    ? panes(wordPane([text, h("div", { class: "rc-start rc-gap" }, [play])]), picturePane([art]))
    : column([art, text], [play], "rc-start");
  return screen(view, parts, body);
}

// --- 2, top artist. ---

function artist(view: View): Screen {
  const r = view.data.recap;
  const a = r.artist as words.Artist;
  const t = view.tones;
  const u = view.unit;
  const parts: Parts = { fits: [], sizes: [] };
  const art = room("rc-portrait");
  // The song it plays; with none of theirs among the year's, no card.
  const song = a.song !== "" ? view.data.library.songs[a.song] : undefined;
  const text = h("div", { class: "rc-words-block" }, [
    headline(parts.fits, a.name, 64, { tag: "h2", smallest: 26, prefer: true }),
    enters(
      h(
        "div",
        { class: "rc-chips" },
        words.artistChips(a).map((chip, i) => ink(h("span", { class: "rc-chip" + (i % 2 ? " rc-chip-round" : "") }, [chip]), t.text, t.containerHigh)),
      ),
      160,
    ),
  ]);
  let snippet: HTMLElement | null = null;
  let button: ReturnType<typeof squircle> | null = null;
  let line: HTMLElement | null = null;
  let waves: SVGElement | null = null;
  let playing = false;
  if (song) {
    button = squircle(a.song, song.title, t, () => view.actions.hear(a.song), "rc-small");
    waves = svgNode("svg", { class: "rc-snip-wave", "aria-hidden": "true", focusable: "false" });
    line = h("div", { class: "rc-snip-line" });
    ink(line, t.text);
    snippet = enters(
      ink(
        h("div", { class: "rc-snip" }, [
          thumb(song, t, 1, "rc-snip-cover"),
          h("div", { class: "rc-snip-words" }, [headline(parts.fits, song.title, 16, { smallest: 12, most: 2, extra: "rc-snip-title" }), line]),
          button.el,
        ]),
        WHITE,
        t.containerHigh,
      ),
      260,
    );
  }
  // A way on besides a tap: with no song, and on a TV.
  const next =
    !song || view.tv
      ? press({ label: "Next", run: view.actions.next, ground: t.soft, colour: t.onSoft, key: "next", primary: true })
      : null;
  if (button && !next) button.el.setAttribute("data-primary", "");
  parts.sizes.push(() => {
    const w = art.clientWidth;
    const tall = art.clientHeight;
    const side = view.wide ? Math.min(w, tall) : Math.min(tall - 28 * u, w - 48 * u);
    if (side <= 0) return;
    if (!view.wide) settle(art, side + 28 * u);
    const piece: Piece = { x: (w - side) / 2, y: view.wide ? (tall - side) / 2 : 4 * u, w: side, h: side, shape: "cookie" };
    const box = enters(framed(piece, view.data.pictures.artist, 0, t, "rc-photo"), 0);
    box.setAttribute("role", "img");
    box.setAttribute("aria-label", "Picture of your top artist");
    fill(art, [box]);
  });
  const draw = (progress: number, phase: number) => {
    if (!waves || !line || !line.contains(waves)) return;
    const w = line.clientWidth;
    if (w <= 0) return;
    const shape = wave(w - 4 * u, progress, 7 * u, playing ? 3 * u : 0, 24 * u, 4 * u, phase);
    waves.setAttribute("width", String(w));
    waves.setAttribute("height", String(Math.round(14 * u)));
    fill(waves as unknown as HTMLElement, [
      svgNode("path", { d: shape.rest || "M0 0", stroke: css(t.track), "stroke-width": 3.5 * u, class: "rc-rest" }),
      svgNode("path", { d: shape.played || "M0 0", stroke: css(t.accent), "stroke-width": 3.5 * u, class: "rc-played" }),
    ]);
    waves.setAttribute("data-progress", progress.toFixed(2));
  };
  let seen = 0;
  let shift = 0;
  const update = (status: Status) => {
    playing = playingNow(status, a.song);
    if (button) button.set(playing);
    if (!line || !waves) return;
    const note = quietNote(status, a.song);
    if (note !== "") {
      line.textContent = note;
    } else if (!line.contains(waves)) {
      line.textContent = "";
      line.appendChild(waves);
    }
    draw(seen, shift);
  };
  const body = view.wide
    ? panes(
        picturePane([art]),
        wordPane([text, h("div", { class: "rc-stack rc-gap" }, [snippet, next])]),
      )
    : column([art, text], snippet || next ? [snippet, next] : []);
  return screen(view, parts, body, update, (progress, phase) => {
    seen = progress;
    shift = phase;
    draw(progress, phase);
  });
}

// --- 3, your songs. ---

function songs(view: View): Screen {
  const r = view.data.recap;
  const s = r.songs as words.Songs;
  const first = s.top[0] as TopSong;
  const t = view.tones;
  const u = view.unit;
  const parts: Parts = { fits: [], sizes: [] };
  const art = room("rc-hero-room");
  const hero = h("div", { class: "rc-hero" });
  const play = squircle(first.item, first.title, t, () => view.actions.hear(first.item), "rc-hero-play");
  const line = para("rc-hero-line", t.text, []);
  const name = h("div", { class: "rc-hero-name" }, [headline(parts.fits, first.title, 28, { tag: "h2", smallest: 20, prefer: true }), line]);
  const rows: HTMLElement[] = [];
  const marks: Array<{ item: string; row: HTMLElement; sub: HTMLElement; pause: Element; artist: string }> = [];
  s.top.slice(1).forEach((song, i) => {
    const sub = h("span", { class: "rc-sub", attrs: { dir: "auto" } }, [song.artist]);
    ink(sub, t.text);
    const pause = icon("pause_fill");
    const row = press({
      label: "",
      run: () => view.actions.hear(song.item),
      ground: t.container,
      colour: WHITE,
      extra: "rc-row" + (i === 0 ? " rc-first" : "") + (i === s.top.length - 2 ? " rc-last" : ""),
      key: "song-" + song.item,
    });
    fill(row, [
      h("span", { class: "rc-rank" }, [String(i + 2)]),
      thumb(view.data.library.songs[song.item], t, i + 1),
      h("span", { class: "rc-row-words" }, [h("span", { class: "rc-title", attrs: { dir: "auto" } }, [song.title]), sub]),
      pause,
    ]);
    pause.setAttribute("class", "icon icon-pause_fill rc-pause");
    (pause as unknown as HTMLElement).style.color = css(t.accent);
    marks.push({ item: song.item, row: row, sub: sub, pause: pause, artist: song.artist });
    rows.push(enters(row, 120 + 60 * i));
  });
  const list = h("div", { class: "rc-rows" }, rows);
  const next = press({ label: "Next", run: view.actions.next, ground: t.soft, colour: t.onSoft, key: "next", primary: true });
  const nameFit = parts.fits[0] as Fit;
  const nameLong = () => /\brc-long-name\b/.test(name.className);
  parts.sizes.push(() => {
    // A name of more than one line goes under the play button, with the whole width.
    if (nameFit.el.clientHeight > parseFloat(nameFit.el.style.fontSize) * 16 * u) {
      toggleClass(name, "rc-long-name", true);
      fitHeadline(nameFit, u);
    }
    const w = art.clientWidth;
    const tall = art.clientHeight;
    if (w <= 0 || (!view.wide && tall <= 0)) return;
    let box: Piece;
    if (view.wide) {
      const pane = art.parentNode!.parentNode as HTMLElement;
      // The name is as wide as the cover above it, and the cover as tall as the name
      // leaves: twice round settles it.
      // A short name is as wide as the cover above it; a long one runs to the pane's edge.
      // The cover is as tall as the name leaves: a few times round settles it.
      const widthFor = (across: number) => (nameLong() ? w - (w - across) / 2 : across);
      const least = Math.min(w, 180 * u);
      let across = Math.min(w, pane.clientHeight - 110 * u);
      for (let pass = 0; pass < 3; pass++) {
        across = Math.max(least, across);
        name.style.width = widthFor(across) + "px";
        name.style.marginLeft = (w - across) / 2 + "px";
        fitHeadline(nameFit, u);
        across = Math.min(across, pane.clientHeight - name.offsetHeight - 24 * u);
      }
      across = Math.max(least, across);
      art.style.height = across + "px";
      box = { x: (w - across) / 2, y: 0, w: across, h: across, shape: 44 * u };
      name.style.width = widthFor(across) + "px";
      name.style.marginLeft = box.x + "px";
    } else {
      const wide = Math.min(w - 48 * u, 420 * u);
      const high = Math.min(tall, wide);
      settle(art, high);
      box = { x: (w - wide) / 2, y: 0, w: wide, h: high, shape: 44 * u };
    }
    place(hero, box.x, box.y, box.w, box.h);
    const number = ink(h("div", { class: "rc-one", label: "Number 1" }, ["1"]), t.onAccent, WHITE);
    const cover = artwork(box.w, box.h, box.shape, view.data.pictures.songs[first.item], 0, t, "rc-enter");
    cover.removeAttribute("aria-hidden");
    cover.setAttribute("role", "img");
    cover.setAttribute("aria-label", "Cover of your number one song");
    fill(hero, [
      cover,
      number,
      play.el,
    ]);
  });
  fill(art, [hero]);
  const update = (status: Status) => {
    play.set(playingNow(status, first.item));
    const note = quietNote(status, first.item);
    fill(line, note !== "" ? [note] : [named(first.artist), (first.artist !== "" ? " · " : "") + words.playsWords(first.plays)]);
    marks.forEach((m) => {
      const chosen = status.hearing === m.item;
      m.row.style.backgroundColor = css(chosen ? t.containerHigh : t.container);
      const why = chosen ? quietNote(status, m.item) : "";
      m.sub.textContent = why || m.artist;
      m.pause.setAttribute("class", "icon icon-pause_fill rc-pause" + (playingNow(status, m.item) ? " rc-on" : ""));
      m.row.setAttribute("aria-pressed", playingNow(status, m.item) ? "true" : "false");
    });
  };
  const body = view.wide
    ? panes(
        h("div", { class: "rc-pane rc-hero-pane scroll" }, [h("div", { class: "rc-centre" }, [art, name])]),
        wordPane([list, h("div", { class: "rc-stack rc-gap" }, [next])]),
      )
    : column([art, name, list], [next]);
  return screen(view, parts, body, update);
}

// --- 4, top album. ---

function album(view: View): Screen {
  const r = view.data.recap;
  const a = r.album as words.Album;
  const t = view.tones;
  const u = view.unit;
  const parts: Parts = { fits: [], sizes: [] };
  const art = room("rc-album-room");
  const text = h("div", { class: "rc-words-block" }, [
    headline(parts.fits, a.name, 52, { tag: "h2", smallest: 26, prefer: true }),
    para("rc-line", t.text, [named(a.artist), (a.artist !== "" ? " · " : "") + words.albumSecond(a)]),
  ]);
  const library = view.data.library;
  const playable = library.albumSongs.length > 0;
  const buttons: Press[] = [];
  if (!library.ready || playable) {
    buttons.push({ label: "Play album", run: view.actions.playAlbum, ground: t.accent, colour: t.onAccent, key: "play-album", primary: true, weight: 2.05, disabled: !playable });
  }
  buttons.push({ label: "Next", run: view.actions.next, ground: t.soft, colour: t.onSoft, key: "next", primary: buttons.length === 0 });
  const actions = group(buttons);
  parts.sizes.push(() => {
    const w = art.clientWidth;
    const tall = art.clientHeight;
    const side = view.wide ? Math.min(w - 24 * u, tall - 56 * u) : Math.min(tall - 60 * u, w - 48 * u);
    if (side <= 0) return;
    const x = (w - side) / 2;
    const y = view.wide ? Math.max(0, (tall - side - 40 * u) / 2) : 8 * u;
    // The badge hangs below the cover, into the room under it.
    if (!view.wide) settle(art, side + 60 * u);
    const picture = enters(framed({ x: x, y: y, w: side, h: side, shape: 56 * u }, view.data.pictures.album, 0, t, ""), 0);
    picture.setAttribute("role", "img");
    picture.setAttribute("aria-label", "Cover of your top album");
    const mark = words.albumBadge(a);
    const badge = h("div", { class: "rc-badge", label: words.albumBadgeSays(a), attrs: { role: "img" } }, []);
    place(badge, x + side - 80 * u, y + side - 56 * u, 96 * u, 96 * u);
    const number = h("div", { class: "rc-badge-number" + (mark[0].length > 4 ? " rc-long" : "") }, [mark[0]]);
    fill(badge, [
      blob(96 * u, "badge", t.badge),
      ink(h("div", { class: "rc-badge-words" }, [number, mark[1] !== "" ? h("div", { class: "rc-badge-under" }, [mark[1]]) : null]), t.onBadge),
    ]);
    fill(art, [picture, enters(badge, 220)]);
  });
  const body = view.wide ? panes(picturePane([art]), wordPane([text, h("div", { class: "rc-gap" }, [actions])])) : column([art, text], [actions]);
  return screen(view, parts, body);
}

// --- 5, time listened. ---

function minutes(view: View): Screen {
  const r = view.data.recap;
  const time = r.time as words.Time;
  const t = view.tones;
  const u = view.unit;
  const parts: Parts = { fits: [], sizes: [] };
  const art = room("rc-mosaic");
  const line = words.minutesLine(time);
  const text = h("div", { class: "rc-minutes" }, [
    enters(headline(parts.fits, words.count(time.minutes), 116, { colour: t.accent, one: true, extra: "rc-number" }), 0),
    headline(parts.fits, words.minutesLabel(time.minutes), 36, { tag: "h2", most: 2 }),
    line !== "" ? para("rc-line", t.text, [line]) : null,
  ]);
  const next = press({ label: "Next", run: view.actions.next, ground: t.accent, colour: t.onAccent, key: "next", primary: true });
  parts.sizes.push(() => {
    const side = view.wide ? 0 : 24 * u;
    const w = art.clientWidth - 2 * side;
    const room = art.clientHeight;
    const high = view.wide ? Math.min(room - 24 * u, w * 0.86) : Math.min(room - 8 * u, 408 * u);
    if (w <= 0 || high <= 0) return;
    const top = view.wide ? (room - high) / 2 : 0;
    if (!view.wide) settle(art, high + 8 * u);
    const pictures = view.data.collagePictures();
    fill(
      art,
      mosaic(w, high, 12 * u, pictures.length, u).map((p, i) =>
        enters(framed({ x: p.x + side, y: p.y + top, w: p.w, h: p.h, shape: p.shape }, pictures[i], i, t, ""), 100 + 80 * i),
      ),
    );
  });
  const body = view.wide ? panes(wordPane([text, h("div", { class: "rc-start rc-gap" }, [next])]), picturePane([art])) : column([text, art], [next]);
  return screen(view, parts, body);
}

// --- 6, share. ---

const PEEK = 40;

function share(view: View): Screen {
  const r = view.data.recap;
  const t = view.tones;
  const u = view.unit;
  const parts: Parts = { fits: [], sizes: [] };
  const pictures = picturesOf(r);
  let shown = Math.max(0, Math.min(view.shareAt, pictures.length - 1));
  const stage = h("div", { class: "rc-stage" });
  const canvases: HTMLCanvasElement[] = [];
  const cards = pictures.map((kind, i) => {
    const role = toneFor(view.data, kind);
    const canvas = h("canvas", { class: "rc-canvas", attrs: { width: String(view.tv ? 540 : 1080), height: String(view.tv ? 960 : 1920) } });
    canvases.push(canvas);
    const card = h("button", { class: "rc-card", label: words.pictureSays(kind), attrs: { "data-key": "card-" + kind, "data-picture": kind } }, []);
    card.appendChild(canvas);
    card.style.backgroundColor = css(role.containerHigh);
    const select = () => choose(i);
    card.addEventListener("click", select);
    // A remote moving onto a card brings it to the middle.
    if (view.tv) card.addEventListener("focus", select);
    stage.appendChild(card);
    return card;
  });
  const dots = h(
    "div",
    { class: "rc-dots", attrs: { "aria-hidden": "true" } },
    pictures.map(() => h("i")),
  );
  const arrange = () => {
    const w = stage.clientWidth;
    const tall = stage.clientHeight;
    if (w <= 0 || tall <= 0) return;
    const cardW = Math.max(60, Math.min((tall - 8 * u) * (PICTURE_W / PICTURE_H), w * 0.68, 360 * u));
    const cardH = (cardW * PICTURE_H) / PICTURE_W;
    const left = (w - cardW) / 2;
    const top = Math.max(0, (tall - cardH) / 2);
    cards.forEach((card, i) => {
      const away = i - shown;
      toggleClass(card, "rc-here", away === 0);
      toggleClass(card, "rc-side", Math.abs(away) === 1);
      toggleClass(card, "rc-gone", Math.abs(away) > 1);
      const wide = away === 0 ? cardW : PEEK * u;
      const x = away === 0 ? left : away < 0 ? left - 8 * u - PEEK * u : left + cardW + 8 * u;
      place(card, x, top, wide, cardH);
      card.style.borderRadius = (away === 0 ? 40 : 20) * u + "px";
      const canvas = canvases[i] as HTMLCanvasElement;
      canvas.style.width = cardW + "px";
      canvas.style.height = cardH + "px";
      card.setAttribute("aria-current", away === 0 ? "true" : "false");
    });
    const marks = dots.children;
    for (let i = 0; i < marks.length; i++) {
      const dot = marks[i] as HTMLElement;
      toggleClass(dot, "rc-on", i === shown);
      dot.style.backgroundColor = css(i === shown ? t.accent : t.track);
    }
    stage.setAttribute("data-showing", pictures[shown] as string);
  };
  const choose = (i: number) => {
    const to = Math.max(0, Math.min(pictures.length - 1, i));
    if (to === shown) return;
    shown = to;
    view.actions.showing(to);
    arrange();
  };
  const paint = () => pictures.forEach((kind, i) => drawPicture(canvases[i] as HTMLCanvasElement, kind, view.data, toneFor(view.data, kind)));
  parts.sizes.push(() => {
    paint();
    arrange();
  });
  const playlist = !!r.playlist;
  const ready = view.data.pictures.ready;
  const send: Press[] = [];
  if (!view.tv) {
    const current = () => canvases[shown] as HTMLCanvasElement;
    const kind = () => pictures[shown] as Picture;
    const sharing = canShare();
    if (sharing) {
      send.push({ label: "Share", icon: "share", run: () => view.actions.share(current(), kind()), ground: t.accent, colour: t.onAccent, key: "share", weight: 2.05, disabled: !ready });
    }
    send.push({
      label: "Save",
      icon: sharing ? undefined : "download",
      run: () => view.actions.save(current(), kind()),
      ground: sharing ? t.containerHigh : t.accent,
      colour: sharing ? t.text : t.onAccent,
      key: "save",
      disabled: !ready,
    });
  }
  const onward = press({
    label: playlist ? words.playlistButton(r) : "Watch again",
    run: playlist ? view.actions.toPlaylist : view.actions.watchAgain,
    ground: view.tv ? t.containerHigh : t.ground,
    colour: t.text,
    extra: "rc-pill rc-text",
    key: "onward",
    primary: true,
  });
  const foot: Child[] = [send.length > 0 ? group(send) : null, onward];
  const body = [stage, dots, h("div", { class: "rc-foot" + (view.wide ? " rc-across" : "") }, foot)];
  const made = screen(view, parts, body);
  // A swipe across steps the pictures (story.ts).
  (stage as HTMLElement & { recapStep?: (by: number) => void }).recapStep = (by) => choose(shown + by);
  return made;
}

// --- 7, the playlist. ---

function playlist(view: View): Screen {
  const r = view.data.recap;
  const t = view.tones;
  const u = view.unit;
  const parts: Parts = { fits: [], sizes: [] };
  const library = view.data.library;
  const tracks = library.playlist;
  const art = h("div", { class: "rc-crest", attrs: { "aria-hidden": "true" } });
  const mark = words.mark(r);
  const title = h("div", { class: "rc-list-title" }, [
    headline(parts.fits, words.playlistTitle(r), 26, { tag: "h2", smallest: 20 }),
    para("rc-list-line", t.text, [library.ready ? words.playlistLine(tracks.map((s) => s.ms)) : "Loading…"]),
  ]);
  const can = tracks.length > 0;
  const buttons = group([
    { label: "Play", icon: "play_arrow_fill", run: () => view.actions.playPlaylist(false), ground: t.accent, colour: t.onAccent, key: "play", primary: true, weight: 2.4, disabled: !can },
    { label: "Shuffle", icon: "shuffle", run: () => view.actions.playPlaylist(true), ground: t.containerHigh, colour: t.text, key: "shuffle", bare: true, disabled: !can },
  ]);
  const again = press({ label: "Watch again", run: view.actions.watchAgain, ground: t.soft, colour: t.onSoft, extra: "rc-pill rc-low", key: "again" });
  const rows = h(
    "div",
    { class: "rc-rows" },
    tracks.map((song, i) => {
      const row = press({
        label: "",
        run: () => view.actions.playFrom(i),
        ground: t.container,
        colour: WHITE,
        extra: "rc-row" + (i === 0 ? " rc-first" : "") + (i === tracks.length - 1 ? " rc-last" : ""),
        key: "track-" + song.id,
      });
      const sub = h("span", { class: "rc-sub", attrs: { dir: "auto" } }, [song.artist]);
      fill(row, [thumb(song, t, i), h("span", { class: "rc-row-words" }, [h("span", { class: "rc-title", attrs: { dir: "auto" } }, [song.title]), ink(sub, t.text)])]);
      return row;
    }),
  );
  const head = h("div", { class: "rc-list-head" }, [art, title, buttons]);
  parts.sizes.push(() => {
    const holder = (view.wide ? head.parentNode && head.parentNode.parentNode : head.parentNode) as HTMLElement;
    const w = head.clientWidth;
    const tall = holder.clientHeight;
    let side: number;
    if (view.wide) {
      const rest = title.offsetHeight + (buttons as HTMLElement).offsetHeight + again.offsetHeight + 74 * u;
      side = Math.max(110 * u, Math.min(w * 0.8, 320 * u, tall - rest));
    } else {
      side = Math.max(150 * u, Math.min(w - 78 * u, tall * 0.44, 340 * u));
    }
    place(art, 0, 0, side, side);
    art.style.left = "auto";
    const letters = ink(h("div", { class: "rc-crest-mark", attrs: { dir: "ltr" } }, [mark]), t.onAccent);
    letters.style.fontSize = (side / u) * 0.034 + "rem";
    letters.style.lineHeight = side + "px";
    fill(art, [blob(side, "cookie", t.accent), letters]);
    enters(art.firstChild as SVGElement, 0);
  });
  const body = view.wide
    ? panes(
        h("div", { class: "rc-pane rc-list-pane scroll" }, [h("div", { class: "rc-centre" }, [head, h("div", { class: "rc-stack rc-again" }, [again])])]),
        h("div", { class: "rc-pane rc-list scroll" }, [rows]),
      )
    : column([head, rows], [again]);
  return screen(view, parts, body);
}

export function buildScreen(kind: words.PageKind, view: View): Screen {
  const all: { [kind in words.PageKind]: (view: View) => Screen } = {
    welcome: welcome,
    artist: artist,
    songs: songs,
    album: album,
    minutes: minutes,
    share: share,
    playlist: playlist,
  };
  return all[kind](view);
}

/** The title in the top row, if the screen has one there. */
export function titleOf(kind: words.PageKind, r: Recap): string {
  if (kind === "artist") return "Your top artist";
  if (kind === "songs") return r.songs ? words.songsTitle(r.songs) : "";
  if (kind === "album") return "Your top album";
  return kind === "share" ? words.SHARE_TITLE : "";
}
