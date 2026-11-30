// Sleep mode: a black screen with the words dim, buttons only when asked for, and a
// timer that pauses the music.
import { clockText } from "../../core/util";
import { areTimed, lineAt } from "../../media/lyrics";
import { SleepTimer } from "../../player/player";
import { Context, Overlay } from "../app";
import { button, fill, h, icon, iconButton, toggleClass } from "../dom";
import { marquee } from "../marquee";

const MINUTES = [15, 30, 45, 60];
const CONTROLS_MS = 6000;

/** The timer's choices in turn: off, 15 to 60 minutes, the end of the song. */
export function nextSleep(now: SleepTimer, time: number): SleepTimer {
  if (now.kind === "off") return { kind: "at", at: time + (MINUTES[0] as number) * 60000 };
  if (now.kind === "end") return { kind: "off" };
  const left = (now.at - time) / 60000;
  for (let i = 0; i < MINUTES.length; i++) {
    const m = MINUTES[i] as number;
    if (m > left + 0.5) return { kind: "at", at: time + m * 60000 };
  }
  return { kind: "end" };
}

export function sleepWords(sleep: SleepTimer, time: number): string {
  if (sleep.kind === "off") return "Sleep timer: off";
  if (sleep.kind === "end") return "Sleep timer: end of song";
  return "Sleep timer: " + clockText(Math.max(0, sleep.at - time));
}

export function sleepView(ctx: Context): Overlay {
  const player = ctx.player;
  const far = h("p", { class: "far" });
  const near = h("p", { class: "near" });
  const sung = h("p", { class: "now" });
  const after = h("p", { class: "near" });
  const name = marquee("div", "song-name");
  // Without words to follow, the song's name, on one line.
  const only = marquee("p", "now only");
  const play = iconButton("pause_fill", "Pause", () => player.toggle(), "round play");
  const timer = button("", "bedtime", () => player.setSleep(nextSleep(player.sleep, Date.now())), "pill timer");
  const bar = h("div", { class: "sleep-bar" }, [
    iconButton("skip_previous_fill", "Previous", () => player.previous()),
    play,
    iconButton("skip_next_fill", "Next", () => player.next()),
    timer,
    button("Wake", "close", () => ctx.app.close(), "pill wake"),
  ]);
  const el = h("div", { class: "sleep", attrs: { role: "dialog", "aria-modal": "true", "aria-label": "Sleep mode" } }, [
    h("div", { class: "sleep-words" }, [far, near, sung, only.el, after]),
    name.el,
    bar,
  ]);

  let shown = true;
  let hide = 0;
  const showBar = (on: boolean) => {
    shown = on;
    toggleClass(el, "quiet", !on);
    window.clearTimeout(hide);
    if (on) hide = window.setTimeout(() => showBar(false), CONTROLS_MS);
  };

  const words = () => {
    const song = player.current();
    const lines = player.lines || [];
    const timed = areTimed(lines);
    const at = timed ? lineAt(lines, player.position() + 150) : -1;
    const line = (i: number) => (timed && lines[i] ? (lines[i] as { text: string }).text : "");
    far.textContent = line(at - 2);
    near.textContent = line(at - 1);
    // Without words to follow, the song's name stands in the middle.
    toggleClass(el, "unsung", !timed);
    sung.textContent = timed ? line(at) || "♪" : "";
    only.set(!timed && song ? song.title : "");
    after.textContent = timed ? line(at + 1) : song ? song.artist : "";
    name.set(timed && song ? song.title + " · " + song.artist : "");
    (timer.querySelector(".in > span") as HTMLElement).textContent = sleepWords(player.sleep, Date.now());
  };
  const state = () => {
    fill(play, [icon(player.wanted ? "pause_fill" : "play_arrow_fill")]);
    play.setAttribute("aria-label", player.wanted ? "Pause" : "Play");
    words();
  };

  const stop = player.subscribe(state);
  const every = window.setInterval(words, 1000);
  el.addEventListener("mousemove", () => showBar(true));
  el.addEventListener(
    "click",
    (e) => {
      // The first touch only brings the buttons.
      if (shown) return;
      e.stopPropagation();
      showBar(true);
    },
    true,
  );
  state();
  showBar(true);

  return {
    el: el,
    key: (key) => {
      if (key === "back") return false;
      const asked = key === "up" || key === "down" || key === "left" || key === "right" || key === "ok" || key === "menu";
      if (!asked) return false;
      const was = shown;
      showBar(true);
      if (!was) play.focus();
      // The first press only brings the buttons.
      return !was;
    },
    closed: () => {
      stop();
      only.destroy();
      name.destroy();
      window.clearInterval(every);
      window.clearTimeout(hide);
      // Waking starts the idle clock again.
      ctx.app.usedAt = Date.now();
    },
  };
}
