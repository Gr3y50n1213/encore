// The recap, full screen (ADR web-0002; the story rules of Android's RecapStory.kt): timed
// screens move on by themselves, a tap on the left goes back and elsewhere forward, a hold
// or Space pauses, a swipe down or Escape closes. A screen with a song plays 12 s of it;
// the app's own music waits meanwhile and comes back.
import { holdScreen } from "../../core/platform";
import { readJson, writeJson } from "../../core/storage";
import { num, obj, str } from "../../core/util";
import { saidBy } from "../../media/server";
import * as words from "../../recap/model";
import { Ask, Page, Picture } from "../../recap/model";
import { wave } from "../../recap/shapes";
import { css, WHITE } from "../../recap/tones";
import { Context, Overlay } from "../app";
import { fill, h, icon, toggleClass, within } from "../dom";
import { ensureVisible } from "../focus";
import { reducedMotion } from "../wave";
import { svgNode } from "./art";
import { RecapData } from "./data";
import { savePicture, sharePicture, whenFontsArrive } from "./picture";
import { buildScreen, Screen, Status, titleOf, toneFor, View } from "./screens";
import { Snippets } from "./snippet";

/** Where this profile stopped, kept on this device. */
const PLACE = "recap";
const TICK_MS = 50;
/** Held this long, the controls hide. */
const HOLD_HIDES_MS = 250;
/** A finger that moves this far (in pixels) isn't tapping. */
const SLOP = 10;
/** A pull this far down (design pixels) closes the story. */
const CLOSE_PULL = 96;
/** A swipe this far across (design pixels) steps the share pictures. */
const SWIPE = 40;

interface Press {
  x: number;
  y: number;
  at: number;
  dx: number;
  dy: number;
  onButton: boolean;
  dragging: boolean;
  swiped: boolean;
  /** Something under the finger scrolls: a pull belongs to it. */
  scrolls: boolean;
}

interface Place {
  who: string;
  year: number;
  index: number;
  at: number;
  finished: boolean;
}

/** The window's layout: two panes or one column, and the size of a design pixel. */
export function layoutFor(width: number, height: number, tv: boolean): { wide: boolean; unit: number } {
  if (tv) return { wide: true, unit: width / 960 };
  const wide = width >= 700 && width > height;
  const room = wide ? Math.min(width / 960, height / 640) : Math.min(width / 390, height / 720);
  return { wide: wide, unit: Math.max(wide ? 0.75 : 0.8, Math.min(wide ? 1.6 : 1.35, room)) };
}

/** Opens the recap over the app. `closed` runs once it is gone. */
export function openRecap(ctx: Context, data: RecapData, closed: () => void): void {
  const recap = data.recap;
  const pages = words.pagesOf(recap);
  if (pages.length === 0) return;
  const tv = ctx.app.tv;
  const player = ctx.player;
  const frame = h("div", { class: "rc-frame" });
  const root = h("div", { class: "recap", attrs: { role: "dialog", "aria-modal": "true", "aria-label": words.WELCOME_TITLE } }, [frame]);

  const who = ctx.server.session.id + "/" + ctx.server.session.userId;
  const readPlace = (): Place => {
    const kept = obj(readJson(ctx.store, PLACE));
    const mine = str(kept.who) === who && num(kept.year) === recap.year;
    return { who: who, year: recap.year, index: mine ? num(kept.index) : 0, at: mine ? num(kept.at) : 0, finished: mine && kept.finished === true };
  };
  const place = readPlace();
  const finishedFrom = words.finishedFrom(pages);
  const resumedAt = words.resumeIndex(place.index, place.at, Date.now(), place.finished && place.index >= finishedFrom, pages.length);

  let index = resumedAt;
  let progress = 0;
  let phase = 0;
  let shownAt = Date.now();
  let last = Date.now();
  let held = false;
  let userPaused = false;
  let picked = "";
  let soundOn = ctx.store.get("recapSound") !== "off";
  /** Real music was started from here: screens stop playing songs over it. */
  let musicStarted = false;
  /** The song last asked of the snippets, from where, and on which screen. */
  let asked = "";
  let askedKey = "";
  let askedAt = -1;
  let gone = false;
  let shareAt = 0;
  let screen: Screen | null = null;
  let view: View | null = null;
  let current: SVGElement | null = null;
  let soundButton: HTMLElement | null = null;
  let hideTimer = 0;
  let down: Press | null = null;
  let touchedAt = 0;
  let swipedAt = 0;

  const still = () => tv || reducedMotion();
  const page = () => pages[index] as Page;
  const keepAwake = () => holdScreen(ctx.app.target, gone ? player.wanted : true);

  const sound = new Audio();
  sound.preload = "auto";
  const snippets = new Snippets({
    sound: sound,
    url: (song, startMs) => player.address(song.id, startMs),
    level: () => ({ volume: player.volume(), muted: player.muted() }),
    now: () => Date.now(),
    changed: () => update(),
    idle: () => {
      if (gone) return;
      player.unhold();
      keepAwake();
    },
  });

  const status = (): Status => ({ soundOn: soundOn, hearing: asked || pageAsk(), sound: snippets.state, paused: userPaused });

  /** The song this screen is about, whether or not it is playing. */
  function pageAsk(): string {
    if (picked) return picked;
    const own = words.askFor(recap, page().kind);
    return own ? own.item : "";
  }

  /** The song that should be heard now; null for silence. */
  function wanted(): Ask | null {
    if (!soundOn || !data.library.ready) return null;
    const own = words.askFor(recap, page().kind);
    if (picked) {
      const first = own && own.item === picked ? own.startMs : -1;
      return { item: picked, startMs: first };
    }
    return musicStarted ? null : own;
  }

  /** Brings the sound in line with the screen. The same snippet goes on from one screen
   *  to the next; one that has ended plays again only on another screen, or when asked. */
  function hear(): void {
    const ask = wanted();
    const key = ask ? ask.item + "|" + ask.startMs : "";
    const same = key === askedKey && (key === "" || snippets.busy() || askedAt === index);
    askedAt = index;
    if (same) return;
    askedKey = key;
    asked = ask ? ask.item : "";
    if (ask) {
      // A TV may play only one sound at a time: the app lets its own go.
      player.hold(tv);
      keepAwake();
    }
    snippets.play(ask, ask ? data.library.songs[ask.item] : undefined);
  }

  /** No snippet is asked for any more, as far as the next screen knows. */
  function forget(): void {
    asked = "";
    askedKey = "";
  }

  function hush(): void {
    snippets.setPaused(!!document.hidden || held || userPaused);
  }

  function update(): void {
    if (gone || !screen) return;
    screen.update(status());
    if (soundButton) {
      const label = soundOn ? "Sound on" : "Sound off";
      if (soundButton.getAttribute("aria-label") !== label) {
        soundButton.setAttribute("aria-label", label);
        soundButton.setAttribute("title", label);
        fill(soundButton, [icon(soundOn ? "volume_up" : "volume_off")]);
      }
    }
    root.setAttribute("data-sound", snippets.state);
    toggleClass(root, "rc-paused", userPaused);
  }

  // --- Drawing. ---

  function drawBar(): void {
    if (!current) return;
    const holder = current.parentNode as HTMLElement | null;
    const w = holder ? holder.clientWidth : 0;
    if (w <= 0 || !view) return;
    const u = view.unit;
    const t = view.tones;
    const shape = wave(w, progress, 7 * u, 3 * u, 18 * u, 4 * u, phase);
    current.setAttribute("width", String(w));
    current.setAttribute("height", String(Math.round(14 * u)));
    while (current.firstChild) current.removeChild(current.firstChild);
    current.appendChild(svgNode("path", { class: "rc-rest", d: shape.rest || "M0 0", stroke: css(t.track), "stroke-width": 4 * u }));
    current.appendChild(svgNode("path", { class: "rc-played", d: shape.played || "M0 0", stroke: css(t.accent), "stroke-width": 4 * u }));
  }

  function progressBar(v: View): HTMLElement {
    const all = words.segments(pages);
    current = null;
    if (page().seconds <= 0 || all.length <= 1) return h("div", { class: "rc-nobar" });
    const here = Math.max(0, all.indexOf(index));
    return h(
      "div",
      { class: "rc-bar", label: "Screen " + (here + 1) + " of " + all.length, attrs: { role: "img" } },
      all.map((_, i) => {
        if (i === here) {
          current = svgNode("svg", { "aria-hidden": "true", focusable: "false" });
          const holder = h("div", { class: "rc-now" });
          holder.appendChild(current);
          return holder;
        }
        const done = h("i");
        done.style.backgroundColor = css(i < here ? v.tones.accent : v.tones.track);
        return done;
      }),
    );
  }

  function iconPress(name: string, label: string, run: () => void, colour: number, key: string): HTMLElement {
    const el = h("button", { class: "rc-icon", label: label, onClick: run, attrs: { title: label, "data-key": key } }, [icon(name)]);
    el.style.color = css(colour);
    return el;
  }

  function topRow(v: View): HTMLElement {
    const kind = page().kind;
    const large = kind === "songs" || kind === "share";
    const title = titleOf(kind, recap);
    const t = v.tones;
    const heading = h("h2", { class: "rc-top-title" + (large ? " rc-large" : "") }, [title]);
    heading.style.color = css(large ? WHITE : t.accent);
    const row = h("div", { class: "rc-top" }, [title !== "" ? heading : h("div", { class: "rc-top-title" })]);
    if (resumedAt > 0 && index === resumedAt) {
      const over = h("button", { class: "rc-start-over", onClick: () => go(0), attrs: { "data-key": "start-over" } }, [h("span", {}, ["Start over"])]);
      over.style.color = css(t.text);
      row.appendChild(over);
    }
    soundButton = null;
    if (kind === "artist" || kind === "songs" || kind === "album") {
      soundButton = iconPress(soundOn ? "volume_up" : "volume_off", soundOn ? "Sound on" : "Sound off", toggleSound, t.text, "sound");
      row.appendChild(soundButton);
    }
    row.appendChild(iconPress("close", "Close your " + recap.year, () => ctx.app.close(), t.text, "close"));
    return row;
  }

  /** Draws the screen: anew (`arriving`, with its entrance), or again with what has come
   *  in since, keeping the focus and the scroll. */
  function render(arriving: boolean): void {
    if (gone) return;
    const size = layoutFor(window.innerWidth, window.innerHeight, tv);
    document.documentElement.style.fontSize = (10 * size.unit).toFixed(3) + "px";
    const active = document.activeElement as HTMLElement | null;
    const key = !arriving && active && within(active, root) ? active.getAttribute("data-key") : null;
    const scrolled: number[] = [];
    const before = frame.querySelectorAll(".scroll");
    for (let i = 0; i < before.length; i++) scrolled.push((before[i] as HTMLElement).scrollTop);
    const kind = page().kind;
    view = {
      data: data,
      tones: toneFor(data, kind),
      tv: tv,
      wide: size.wide,
      still: still(),
      unit: size.unit,
      shareAt: shareAt,
      actions: actions,
    };
    screen = buildScreen(kind, view);
    root.setAttribute(
      "class",
      "recap rc-page-" + kind + (size.wide ? " rc-wide" : " rc-narrow") + (view.still ? " rc-still" : " rc-moving") + (arriving ? " rc-arriving" : ""),
    );
    root.setAttribute("data-page", kind);
    root.style.backgroundColor = css(view.tones.ground);
    const head = [progressBar(view), topRow(view)];
    fill(frame, head.concat(screen.body));
    frame.style.transform = "";
    frame.style.webkitTransform = "";
    // Words first (a line under a name takes room), then the pictures get what is left.
    update();
    screen.layout();
    drawBar();
    update();
    if (arriving) {
      const first = frame.querySelector("[data-primary]") as HTMLElement | null;
      const target = first && !(first as HTMLButtonElement).disabled ? first : (frame.querySelector("button:not([disabled])") as HTMLElement | null);
      if (target) {
        target.focus();
        if (tv) ensureVisible(target);
      }
    } else {
      const after = frame.querySelectorAll(".scroll");
      for (let i = 0; i < after.length; i++) (after[i] as HTMLElement).scrollTop = scrolled[i] || 0;
      const found = key ? (frame.querySelector('[data-key="' + key + '"]') as HTMLElement | null) : null;
      if (found) found.focus();
      else if (tv && !within(document.activeElement, root)) {
        const first = frame.querySelector("[data-primary]") as HTMLElement | null;
        if (first) first.focus();
      }
    }
  }

  // --- Moving. ---

  function keep(): void {
    const finished = place.finished || index >= finishedFrom;
    place.index = index;
    place.at = Date.now();
    place.finished = finished;
    writeJson(ctx.store, PLACE, place);
  }

  function go(to: number): void {
    index = Math.max(0, Math.min(pages.length - 1, to));
    progress = 0;
    shownAt = Date.now();
    last = shownAt;
    userPaused = false;
    picked = "";
    // Share starts at its first picture each time it is reached.
    shareAt = 0;
    keep();
    hush();
    // Within the press that asked for it, so a browser lets the sound start.
    hear();
    render(true);
  }

  const next = () => {
    if (index < pages.length - 1) go(index + 1);
  };
  /** Back a screen; on the first, it starts again. */
  const previous = () => go(index - 1);

  function toggleSound(): void {
    soundOn = !soundOn;
    ctx.store.set("recapSound", soundOn ? "on" : "off");
    if (soundOn) musicStarted = false;
    hear();
    update();
  }

  function togglePause(): void {
    userPaused = !userPaused;
    hush();
    update();
  }

  /** Real music through the app's player: the snippets make way for good. */
  function startMusic(label: string, run: () => void): void {
    musicStarted = true;
    picked = "";
    forget();
    snippets.close();
    run();
    keepAwake();
    ctx.app.toast("Playing " + label);
    update();
  }

  const actions: View["actions"] = {
    next: next,
    close: () => ctx.app.close(),
    hear: (item) => {
      const same = soundOn && asked === item && snippets.busy();
      if (same && snippets.state === "playing" && !userPaused) {
        userPaused = true;
        hush();
      } else {
        soundOn = true;
        ctx.store.set("recapSound", "on");
        userPaused = false;
        picked = item;
        hush();
        // Asking again plays a finished snippet once more.
        if (!same) forget();
        hear();
      }
      update();
    },
    playAlbum: () => {
      const songs = data.library.albumSongs;
      if (songs.length === 0) return;
      startMusic(recap.album ? recap.album.name : "the album", () => player.playList(songs, 0, { from: "album", context: data.library.albumId }));
    },
    playPlaylist: (shuffle) => {
      const songs = data.library.playlist;
      if (songs.length === 0) return;
      startMusic(words.playlistTitle(recap), () => {
        const source = { from: "other" as const, context: "" };
        if (shuffle) player.playShuffled(songs, source);
        else player.playList(songs, 0, source);
      });
    },
    playFrom: (at) => {
      const songs = data.library.playlist;
      if (!songs[at]) return;
      startMusic(words.playlistTitle(recap), () => player.playList(songs, at, { from: "other", context: "" }));
    },
    toPlaylist: () => {
      for (let i = 0; i < pages.length; i++) {
        if ((pages[i] as Page).kind === "playlist") go(i);
      }
    },
    watchAgain: () => go(0),
    save: (canvas, kind: Picture) => {
      savePicture(canvas, fileName(kind)).then(
        () => ctx.app.toast("Picture saved to your downloads"),
        () => ctx.app.toast("Couldn't save the picture"),
      );
    },
    share: (canvas, kind: Picture) => {
      sharePicture(canvas, fileName(kind), words.WELCOME_TITLE).then(undefined, (error) => {
        ctx.app.toast(error && error.name ? "Couldn't share the picture" : saidBy(error));
      });
    },
    showing: (at) => (shareAt = at),
  };

  const fileName = (kind: Picture) => "Encore " + recap.year + " " + kind + ".png";

  // --- Time. ---

  function tick(): void {
    const now = Date.now();
    const passed = Math.max(0, Math.min(250, now - last));
    last = now;
    hush();
    snippets.tick();
    const seconds = page().seconds;
    // Choosing songs to hear stops that screen moving on.
    const choosing = page().kind === "songs" && picked !== "";
    const moving = seconds > 0 && !choosing && !document.hidden && !held && !userPaused;
    if (moving) {
      progress = Math.min(1, progress + passed / (seconds * 1000));
      if (view && !view.still) phase += (passed * 18 * view.unit) / 1000;
      if (progress >= 1 && index < pages.length - 1) {
        next();
        return;
      }
      drawBar();
    }
    root.setAttribute("data-progress", progress.toFixed(2));
    if (screen && screen.tick && view) screen.tick(snippets.progress, view.still ? 0 : snippets.progress * 600 * view.unit);
  }

  // --- Fingers and the mouse. ---

  const find = (from: Node | null, test: (el: HTMLElement) => boolean): HTMLElement | null => {
    for (let node = from; node && node !== root; node = node.parentNode) {
      if (node.nodeType === 1 && test(node as HTMLElement)) return node as HTMLElement;
    }
    return null;
  };

  const chrome = (hidden: boolean) => toggleClass(root, "rc-bare", hidden);

  function pressed(x: number, y: number, target: Node): void {
    const scroller = find(target, (el) => /\bscroll\b/.test(el.getAttribute("class") || "") && el.scrollHeight > el.clientHeight + 1);
    down = {
      x: x,
      y: y,
      at: Date.now(),
      dx: 0,
      dy: 0,
      onButton: !!find(target, (el) => el.nodeName === "BUTTON"),
      dragging: false,
      swiped: false,
      scrolls: !!scroller,
    };
    held = true;
    hush();
    window.clearTimeout(hideTimer);
    if (page().seconds > 0) {
      hideTimer = window.setTimeout(() => {
        if (down && !down.dragging) chrome(true);
      }, HOLD_HIDES_MS);
    }
  }

  /** True when the movement is the story's own, so the page mustn't scroll with it. */
  function moved(x: number, y: number): boolean {
    const p = down;
    if (!p || !view) return false;
    p.dx = x - p.x;
    p.dy = y - p.y;
    const across = Math.abs(p.dx) > Math.abs(p.dy);
    if (page().kind === "share" && !p.swiped && !p.dragging && across && Math.abs(p.dx) > SWIPE * view.unit) {
      const stage = frame.querySelector(".rc-stage") as (HTMLElement & { recapStep?: (by: number) => void }) | null;
      p.swiped = true;
      swipedAt = Date.now();
      if (stage && stage.recapStep) stage.recapStep(p.dx < 0 ? 1 : -1);
    }
    if (!p.dragging && !p.scrolls && !p.swiped && p.dy > SLOP && !across) p.dragging = true;
    if (p.dragging) {
      chrome(false);
      if (!view.still) {
        const to = "translate(0, " + Math.max(0, p.dy) + "px)";
        frame.style.webkitTransform = to;
        frame.style.transform = to;
      }
    }
    return p.dragging;
  }

  function released(cancelled: boolean): void {
    const p = down;
    if (!p || !view) return;
    down = null;
    held = false;
    window.clearTimeout(hideTimer);
    chrome(false);
    hush();
    if (p.dragging) {
      swipedAt = Date.now();
      if (!cancelled && p.dy > CLOSE_PULL * view.unit) {
        ctx.app.close();
        return;
      }
      frame.style.webkitTransform = "";
      frame.style.transform = "";
      return;
    }
    if (cancelled || p.swiped || p.onButton || page().seconds <= 0) return;
    const quick = Date.now() - p.at <= words.TAP_MAX_MS;
    if (!quick || Math.abs(p.dx) > SLOP || Math.abs(p.dy) > SLOP || !words.tapCounts(Date.now() - shownAt)) return;
    const box = root.getBoundingClientRect();
    if (words.tapZone(p.x - box.left, box.width) === "back") previous();
    else next();
  }

  const mouseMove = (e: MouseEvent) => moved(e.clientX, e.clientY);
  const mouseUp = () => {
    window.removeEventListener("mousemove", mouseMove);
    window.removeEventListener("mouseup", mouseUp);
    released(false);
  };
  root.addEventListener("mousedown", (e) => {
    // A finger sends a mouse's events after its own.
    if (e.button !== 0 || Date.now() - touchedAt < 800) return;
    if (!find(e.target as Node, (el) => el.nodeName === "BUTTON")) e.preventDefault();
    pressed(e.clientX, e.clientY, e.target as Node);
    window.addEventListener("mousemove", mouseMove);
    window.addEventListener("mouseup", mouseUp);
  });
  root.addEventListener("touchstart", (e) => {
    touchedAt = Date.now();
    const finger = e.changedTouches[0];
    if (finger && e.touches.length === 1) pressed(finger.clientX, finger.clientY, e.target as Node);
  });
  root.addEventListener("touchmove", (e) => {
    touchedAt = Date.now();
    const finger = e.changedTouches[0];
    if (finger && moved(finger.clientX, finger.clientY)) e.preventDefault();
  });
  root.addEventListener("touchend", () => {
    touchedAt = Date.now();
    released(false);
  });
  root.addEventListener("touchcancel", () => {
    touchedAt = Date.now();
    released(true);
  });
  // The click that ends a swipe isn't a press of what it ended on.
  root.addEventListener(
    "click",
    (e) => {
      if (Date.now() - swipedAt < 100) {
        e.stopPropagation();
        e.preventDefault();
      }
    },
    true,
  );

  // --- Coming and going. ---

  const resized = () => render(false);
  let pending = 0;
  const arrived = () => {
    window.clearTimeout(pending);
    pending = window.setTimeout(() => {
      hear();
      render(false);
    }, 60);
  };
  const stopData = data.subscribe(arrived);
  const stopPlayer = player.subscribe((change) => {
    if (change !== "state" && change !== "song") return;
    // Music started some other way (a media key): the snippets make way.
    if (player.wanted && snippets.busy()) {
      musicStarted = true;
      picked = "";
      forget();
      snippets.close();
      update();
    }
    keepAwake();
  });
  let timer = 0;

  const overlay: Overlay = {
    el: root,
    history: true,
    key: (key) => {
      if (key === "back") return false;
      if (key === "toggle" || key === "play" || key === "pause" || key === "stop") {
        userPaused = key === "toggle" ? !userPaused : key !== "play";
        hush();
        update();
        return true;
      }
      if (key === "next" || key === "forward") {
        next();
        return true;
      }
      if (key === "previous" || key === "rewind") {
        previous();
        return true;
      }
      // A TV's arrows move between the buttons; a keyboard's step through the screens.
      if (!tv && (key === "left" || key === "right")) {
        if (key === "left") previous();
        else next();
        return true;
      }
      return false;
    },
    space: () => {
      if (page().seconds <= 0) return false;
      togglePause();
      return true;
    },
    closed: () => {
      gone = true;
      window.clearInterval(timer);
      window.clearTimeout(pending);
      window.clearTimeout(hideTimer);
      window.removeEventListener("resize", resized);
      window.removeEventListener("mousemove", mouseMove);
      window.removeEventListener("mouseup", mouseUp);
      stopData();
      stopPlayer();
      snippets.close();
      player.unhold();
      document.documentElement.style.fontSize = "";
      keepAwake();
      closed();
    },
  };

  ctx.app.open(overlay);
  data.load();
  keep();
  keepAwake();
  hear();
  render(true);
  whenFontsArrive(() => render(false));
  window.addEventListener("resize", resized);
  timer = window.setInterval(tick, TICK_MS);
}
