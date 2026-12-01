// The frame around the screens: the menu on the left (a bar at the bottom on a phone),
// pages and Back, menus, messages, Sleep mode and the keys.
import { Companion, Mix } from "../companion/companion";
import { holdScreen, Key, keyOf, leaveApp, Target } from "../core/platform";
import { Store, writeJson, readJson } from "../core/storage";
import { clockText, obj } from "../core/util";
import { MediaServer } from "../media/server";
import { Player } from "../player/player";
import { add, button, cover, empty, Extras, fill, h, icon, iconButton, logo, setCover, toggleClass, within } from "./dom";
import { Direction, ensureVisible, focus, focusables, moveFocus } from "./focus";
import { RecapData } from "./recap/data";
import { volumeControl } from "./volume";

export interface Settings {
  opens: "home" | "playing";
  sleepAfter: number;
  smaller: boolean;
}

export function readSettings(store: Store): Settings {
  const kept = obj(readJson(store, "settings"));
  const after = Number(kept.sleepAfter);
  return {
    opens: kept.opens === "playing" ? "playing" : "home",
    sleepAfter: after === 2 || after === 5 || after === 15 ? after : 0,
    smaller: kept.smaller === true,
  };
}

export interface Page {
  /** Which entry of the menu is marked. */
  section: Section;
  el: HTMLElement;
  /** Drawn behind the whole screen while the page is on it. */
  behind?: HTMLElement;
  /** Where the focus goes first. */
  first?: () => HTMLElement | null;
  shown?: () => void;
  destroy?: () => void;
  /** The focus when the page was left. */
  last?: HTMLElement;
  /** One of the menu's own screens. */
  root?: boolean;
  /** Its number in the browser's history. */
  id?: number;
}

export type Section = "home" | "library" | "search" | "playing" | "settings";

export interface Choice {
  label: string;
  icon: string;
  run: () => void;
}

export interface Overlay {
  el: HTMLElement;
  /** True when it took the key. */
  key(key: Key): boolean;
  /** The space bar; true when it took it. With this, it never plays or pauses the music
   *  underneath. */
  space?: () => boolean;
  /** A whole screen: the browser's Back closes it and stays on the page below. */
  history?: boolean;
  closed?: () => void;
}

export interface Context {
  app: App;
  server: MediaServer;
  player: Player;
  companion: Companion;
  store: Store;
  settings: Settings;
  /** The mixes last heard of. */
  mixes: Mix[];
  mixesAt: number;
  /** The year recap last heard of, with what is known of its songs. */
  recap?: RecapData;
  recapAt: number;
}

export type Pages = { [section in Section]: () => Page };

const SECTIONS: Array<[Section, string, string]> = [
  ["home", "Home", "home_fill"],
  ["library", "Library", "library_music_fill"],
  ["search", "Search", "search"],
  ["playing", "Playing", "play_arrow_fill"],
  ["settings", "Settings", "settings"],
];

const HOLD_MS = 600;
const DEEPEST = 30;

export class App {
  readonly tv: boolean;
  readonly el: HTMLElement;
  private readonly rail: HTMLElement;
  private readonly main: HTMLElement;
  private readonly mini: HTMLElement;
  private readonly toasts: HTMLElement;
  private readonly layer: HTMLElement;
  private stack: Page[] = [];
  private pages: Pages | null = null;
  private overlays: Overlay[] = [];
  private before: Array<HTMLElement | null> = [];
  private toastTimer = 0;
  private holdTimer = 0;
  private held: HTMLElement | null = null;
  private holding = false;
  private leaveAsked = 0;
  /** The space bar's press went to an overlay: its release goes nowhere either. */
  private spaced = false;
  private numbered = 0;
  private context: Context | null = null;
  private behind: HTMLElement | undefined;
  private unsubscribe: () => void = () => undefined;
  /** The last time a key, the pointer or a finger was used. */
  usedAt = Date.now();
  /** Opens Sleep mode (set once signed in). */
  sleepView: () => Overlay | null = () => null;

  constructor(
    readonly target: Target,
    host: HTMLElement,
  ) {
    this.tv = target !== "web";
    this.rail = h("nav", { class: "rail", label: "Encore" });
    this.main = h("main", { class: "main" });
    this.mini = h("div", { class: "mini" });
    this.toasts = h("div", { class: "toasts", attrs: { role: "status" } });
    this.layer = h("div", { class: "layer" });
    this.el = h("div", { class: "app " + (this.tv ? "tv" : "web") }, [this.rail, this.main, this.mini, this.toasts, this.layer]);
    add(host, [this.el]);
    document.addEventListener("keydown", (e) => this.keyDown(e as KeyboardEvent), true);
    document.addEventListener("keyup", (e) => this.keyUp(e as KeyboardEvent), true);
    const used = () => (this.usedAt = Date.now());
    ["mousedown", "mousemove", "touchstart", "wheel"].forEach((name) => document.addEventListener(name, used, true));
    // With a mouse or a finger a browser needs no focus ring.
    if (!this.tv) document.addEventListener("mousedown", () => toggleClass(this.el, "keys", false), true);
    window.addEventListener("popstate", (e) => this.popped(e as PopStateEvent));
  }

  // --- Pages. ---

  /** A screen of its own with no menu: signing in. */
  alone(page: Page): void {
    this.leaveSession();
    this.stack = [page];
    toggleClass(this.el, "bare", true);
    this.show();
  }

  signedIn(context: Context, pages: Pages): void {
    this.leaveSession();
    this.context = context;
    this.pages = pages;
    toggleClass(this.el, "bare", false);
    fill(
      this.rail,
      ([h("div", { class: "brand" }, [logo(), h("span", {}, ["Encore"])])] as Node[]).concat(
        SECTIONS.map((s) =>
          h("button", { class: "tab tab-" + s[0], onClick: () => this.section(s[0]), attrs: { "data-section": s[0] } }, [icon(s[2]), h("span", {}, [s[1]])]),
        ),
      ),
    );
    const player = context.player;
    const mini = this.buildMini(player);
    this.unsubscribe = player.subscribe((change) => {
      mini();
      if (change === "state" || change === "song") holdScreen(this.target, player.wanted);
    });
    mini();
  }

  private leaveSession(): void {
    this.unsubscribe();
    this.unsubscribe = () => undefined;
    while (this.overlays.length > 0) this.close();
    this.stack.forEach((p) => p.destroy && p.destroy());
    this.stack = [];
    this.context = null;
    this.pages = null;
    this.setBehind(undefined);
    empty(this.rail);
    empty(this.mini);
    toggleClass(this.el, "has-mini", false);
  }

  /** A new name for what is shown on screens already made. */
  renamed(id: string, title: string): void {
    this.stack.forEach((p) => {
      const found = p.el.querySelectorAll('[data-card="' + id + '"] .title');
      for (let i = 0; i < found.length; i++) (found[i] as HTMLElement).textContent = title;
    });
  }

  private page(): Page | undefined {
    return this.stack[this.stack.length - 1];
  }

  /** One of the menu's screens. */
  section(name: Section): void {
    if (!this.pages) return;
    const now = this.page();
    if (now && now.root && now.section === name) {
      this.focusPage();
      return;
    }
    const page = this.pages[name]();
    page.root = true;
    if (this.tv) {
      this.stack.forEach((p) => p.destroy && p.destroy());
      this.stack = [];
    }
    this.go(page);
  }

  go(page: Page): void {
    this.remember();
    page.id = ++this.numbered;
    this.stack.push(page);
    if (this.stack.length > DEEPEST) {
      const gone = this.stack.splice(1, 1)[0];
      if (gone && gone.destroy) gone.destroy();
    }
    if (!this.tv && this.context) {
      if (this.stack.length === 1) history.replaceState({ p: page.id }, "");
      else history.pushState({ p: page.id }, "");
    }
    this.show();
  }

  private remember(): void {
    const now = this.page();
    const active = document.activeElement as HTMLElement | null;
    if (now && active && within(active, now.el)) now.last = active;
  }

  private show(): void {
    const page = this.page();
    if (!page) return;
    fill(this.main, [page.el]);
    this.setBehind(page.behind);
    const tabs = this.rail.querySelectorAll(".tab");
    for (let i = 0; i < tabs.length; i++) {
      const tab = tabs[i] as HTMLElement;
      const on = tab.getAttribute("data-section") === page.section;
      toggleClass(tab, "on", on);
      tab.setAttribute("aria-current", on ? "page" : "false");
    }
    toggleClass(this.el, "on-playing", page.section === "playing");
    if (page.shown) page.shown();
    if (this.tv || !this.context) this.focusPage();
  }

  private setBehind(next: HTMLElement | undefined): void {
    if (this.behind === next) return;
    if (this.behind) this.el.removeChild(this.behind);
    this.behind = next;
    if (next) this.el.insertBefore(next, this.el.firstChild);
  }

  focusPage(): void {
    const page = this.page();
    if (!page) return;
    const last = page.last;
    const wanted = last && within(last, page.el) ? last : (page.first && page.first()) || focusables(page.el)[0];
    if (wanted) {
      focus(wanted);
    } else if (this.tv) {
      const tab = this.rail.querySelector(".tab.on") as HTMLElement | null;
      if (tab) tab.focus();
    }
  }

  /** A page's content has arrived: on a TV the focus moves to it, unless it is in use. */
  ready(page: Page): void {
    if (!this.tv || this.page() !== page || this.overlays.length > 0) return;
    const active = document.activeElement;
    if (!active || active === document.body || (within(active, this.rail) && !page.last)) this.focusPage();
    else if (within(active, page.el)) ensureVisible(active);
  }

  back(): void {
    if (this.overlays.length > 0) {
      this.close();
      return;
    }
    if (this.stack.length > 1) {
      if (this.tv) {
        const gone = this.stack.pop();
        if (gone && gone.destroy) gone.destroy();
        this.show();
      } else {
        history.back();
      }
      return;
    }
    if (!this.tv) return;
    const page = this.page();
    if (this.context && page && page.section !== "home") {
      this.section("home");
    } else if (this.target === "webos") {
      leaveApp(this.target);
    } else if (Date.now() - this.leaveAsked < 4000) {
      leaveApp(this.target);
    } else {
      this.leaveAsked = Date.now();
      this.toast("Press Back again to leave Encore");
    }
  }

  private popped(event: PopStateEvent): void {
    if (!this.context) return;
    while (this.overlays.length > 0) this.close();
    const wanted = Number(obj(event.state).p) || 0;
    const top = this.page();
    // Forward to a page already gone: stay.
    if (!top || wanted >= (top.id || 0)) return;
    let keep = 1;
    while (keep < this.stack.length && ((this.stack[keep] as Page).id || 0) <= wanted) keep++;
    this.stack.splice(keep).forEach((p) => p.destroy && p.destroy());
    this.show();
  }

  // --- Over the page. ---

  open(overlay: Overlay): void {
    const page = this.page();
    if (overlay.history && !this.tv && this.context && page) history.pushState({ p: page.id, over: true }, "");
    this.before.push(document.activeElement as HTMLElement | null);
    this.overlays.push(overlay);
    add(this.layer, [overlay.el]);
    const first = focusables(overlay.el)[0];
    if (first) first.focus();
  }

  close(): void {
    const overlay = this.overlays.pop();
    if (!overlay) return;
    this.layer.removeChild(overlay.el);
    if (overlay.closed) overlay.closed();
    const was = this.before.pop();
    if (was && within(was, document.body)) was.focus();
    else if (this.tv) this.focusPage();
    // Closed on screen, not by the browser's Back: its entry goes too.
    if (overlay.history && !this.tv && obj(history.state).over === true) history.back();
  }

  /** A list of things to do, over the page. */
  menu(title: string, choices: Choice[]): void {
    const rows = choices.map((c) =>
      button(
        c.label,
        c.icon,
        () => {
          this.close();
          c.run();
        },
        "choice",
      ),
    );
    const panel = h("div", { class: "menu scroll", attrs: { role: "dialog", "aria-modal": "true", "aria-label": title } }, [
      h("h2", {}, [title]),
    ]);
    add(panel, rows);
    add(panel, [button("Close", "close", () => this.close(), "choice quiet")]);
    const el = h("div", { class: "shade" }, [panel]);
    el.addEventListener("click", (e) => {
      if (e.target === el) this.close();
    });
    this.open({ el: el, key: () => false });
  }

  /** A short message, in the strip above the page (layout.css): over no control. */
  toast(message: string): void {
    window.clearTimeout(this.toastTimer);
    fill(this.toasts, [h("div", { class: "toast" }, [h("span", {}, [message])])]);
    this.toastTimer = window.setTimeout(() => empty(this.toasts), 3500);
  }

  // --- The mini player (browsers; a TV has Playing in its menu). ---

  private buildMini(player: Player): () => void {
    if (this.tv) return () => undefined;
    const art = cover("", "mini-art");
    const title = h("div", { class: "title" });
    const artist = h("div", { class: "sub" });
    const info = h("button", { class: "mini-info", label: "Open Now Playing", onClick: () => this.section("playing") }, [
      art,
      h("div", { class: "words" }, [title, artist]),
    ]);
    const play = iconButton("play_arrow_fill", "Play", () => player.toggle(), "round play");
    const time = h("div", { class: "mini-time" });
    const line = h("i");
    fill(this.mini, [
      h("div", { class: "mini-line" }, [line]),
      info,
      h("div", { class: "mini-controls" }, [
        iconButton("skip_previous_fill", "Previous", () => player.previous(), "round side"),
        play,
        iconButton("skip_next_fill", "Next", () => player.next(), "round"),
      ]),
      time,
      volumeControl(this.context as Context, "mini-volume").el,
    ]);
    let playing: boolean | null = null;
    return () => {
      const song = player.current();
      toggleClass(this.el, "has-mini", !!song);
      if (!song) return;
      setCover(art, song.art);
      title.textContent = song.title;
      artist.textContent = song.artist;
      if (playing !== player.wanted) {
        playing = player.wanted;
        fill(play, [icon(playing ? "pause_fill" : "play_arrow_fill")]);
        play.setAttribute("aria-label", playing ? "Pause" : "Play");
        play.setAttribute("title", playing ? "Pause" : "Play");
      }
      const length = player.duration();
      line.style.width = (length > 0 ? Math.min(100, (player.position() / length) * 100) : 0) + "%";
      time.textContent = clockText(player.position()) + " / " + clockText(length);
    };
  }

  // --- Keys. ---

  private keyDown(event: KeyboardEvent): void {
    this.usedAt = Date.now();
    const code = event.keyCode;
    const active = document.activeElement as (HTMLElement & Extras) | null;
    const typing = !!active && active.tagName === "INPUT";
    toggleClass(this.el, "keys", true);
    // The on-screen keyboard's Done and Cancel.
    if (this.tv && typing && (code === 65376 || code === 65385)) {
      active!.blur();
      this.focusPage();
      return;
    }
    // Backspace deletes in a text field.
    if (typing && code === 8) return;
    const key = keyOf(code, this.tv);
    const take = () => {
      event.preventDefault();
      event.stopPropagation();
    };
    const overlay = this.overlays[this.overlays.length - 1];
    if (!key) {
      const player = this.context && this.context.player;
      if (code === 32 && overlay && overlay.space && !typing) {
        // Held down, it counts once.
        if (this.spaced && event.repeat) take();
        else if (overlay.space()) {
          this.spaced = true;
          take();
        }
        return;
      }
      // The space bar plays and pauses, where it doesn't press something else.
      if (code === 32 && player && !typing && (!active || active.tagName !== "BUTTON")) {
        take();
        player.toggle();
      }
      return;
    }
    if (this.holding && key === "ok") {
      take();
      return;
    }
    if (overlay && overlay.key(key)) {
      take();
      return;
    }
    const player = this.context && this.context.player;
    if (key === "back") {
      take();
      this.back();
      return;
    }
    if (key === "ok") {
      // On a TV, holding OK opens the menu of what is focused.
      if (this.tv && active && active.encoreMenu) {
        take();
        this.holding = true;
        this.held = active;
        const menu = active.encoreMenu;
        this.holdTimer = window.setTimeout(() => {
          this.held = null;
          menu();
        }, HOLD_MS);
      }
      return;
    }
    if (key === "menu") {
      if (active && active.encoreMenu) {
        take();
        active.encoreMenu();
      }
      return;
    }
    if (key === "up" || key === "down" || key === "left" || key === "right") {
      if (active && active.encoreKey && active.encoreKey(key)) {
        take();
        return;
      }
      if (typing && (key === "left" || key === "right")) return;
      // A browser keeps its own arrows, except in menus.
      if (this.tv || overlay) {
        take();
        moveFocus(overlay ? overlay.el : this.el, key as Direction);
      }
      return;
    }
    if (!player) return;
    // In a browser with its own media controls, those take the media keys.
    if (!this.tv && (navigator as unknown as { mediaSession?: unknown }).mediaSession) return;
    take();
    if (key === "toggle") player.toggle();
    else if (key === "play") player.resume();
    else if (key === "pause" || key === "stop") player.pause();
    else if (key === "next") player.next();
    else if (key === "previous") player.previous();
    else if (key === "rewind") player.seek(player.position() - 10000);
    else if (key === "forward") player.seek(player.position() + 10000);
  }

  private keyUp(event: KeyboardEvent): void {
    if (this.spaced && event.keyCode === 32) {
      // Or a focused button would be pressed by the release.
      this.spaced = false;
      event.preventDefault();
      return;
    }
    if (!this.holding || keyOf(event.keyCode, this.tv) !== "ok") return;
    event.preventDefault();
    this.holding = false;
    window.clearTimeout(this.holdTimer);
    const pressed = this.held;
    this.held = null;
    // Let go early: an ordinary press.
    if (pressed && pressed === document.activeElement) pressed.click();
  }

  /** Called every second. */
  tick(): void {
    const context = this.context;
    if (!context || this.overlays.length > 0) return;
    const after = context.settings.sleepAfter;
    if (after > 0 && context.player.wanted && Date.now() - this.usedAt >= after * 60000) this.sleep();
  }

  sleep(): void {
    const view = this.sleepView();
    if (view) this.open(view);
  }

  keep(settings: Settings): void {
    if (this.context) writeJson(this.context.store, "settings", settings);
  }
}
