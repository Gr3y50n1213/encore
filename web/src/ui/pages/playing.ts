// Now Playing: the cover and the buttons beside the words or the queue.
import { clockText } from "../../core/util";
import { areTimed, Line, lineAt } from "../../media/lyrics";
import { Entry, Mode, MODE_WORDS } from "../../player/queue";
import { Change } from "../../player/player";
import { Choice, Context, Page } from "../app";
import { itemMenu, note, songRow } from "../components";
import { button, cover, fill, h, icon, iconButton, setCover, setKeys, toggleClass, within } from "../dom";
import { backdrop } from "../backdrop";
import { ensureVisible } from "../focus";
import { marquee } from "../marquee";
import { volumeControl } from "../volume";
import { waveBar } from "../wave";

const MODE_ICONS: { [mode in Mode]: string } = {
  off: "repeat",
  shuffle: "shuffle",
  smart: "auto_awesome",
  one: "repeat_one",
  autoplay: "autoplay",
};

/** Which side panel was last chosen. */
let panelChoice: "lyrics" | "queue" = "lyrics";

export function playingPage(ctx: Context): Page {
  const player = ctx.player;
  const art = cover("", "big");
  const title = marquee("h1", "title");
  const artist = marquee("div", "sub");
  const behind = backdrop();
  const bar = h("div", {
    class: "scrub",
    label: "Position in the song",
    attrs: { role: "slider", tabindex: "0", "aria-valuemin": "0" },
  });
  const wave = waveBar(() => {
    const whole = player.duration();
    return { progress: whole > 0 ? player.position() / whole : 0, playing: player.wanted && !player.loading };
  });
  bar.appendChild(wave.el);
  // A TV's own remote sets its volume.
  const volume = ctx.app.tv ? null : volumeControl(ctx);
  const now = h("span", { class: "at" });
  const length = h("span", { class: "length" });

  const mode = iconButton("repeat", MODE_WORDS.off, () => player.cycleMode(), "round mode");
  const play = iconButton("play_arrow_fill", "Play", () => player.toggle(), "round play");
  const heart = iconButton(
    "favorite",
    "Like",
    () => {
      const song = player.current();
      if (song) player.setFavourite(song.id, !song.favourite);
    },
    "round heart",
  );
  const controls = h("div", { class: "controls" }, [
    mode,
    iconButton("skip_previous_fill", "Previous", () => player.previous(), "round previous"),
    play,
    iconButton("skip_next_fill", "Next", () => player.next(), "round next"),
    heart,
  ]);
  const lyricsTab = button("Lyrics", "lyrics", () => choose("lyrics"), "chip show-lyrics");
  const queueTab = button("Queue", "queue_music", () => choose("queue"), "chip show-queue");
  const extras = h("div", { class: "extras" }, [
    lyricsTab,
    queueTab,
    button("Sleep mode", "bedtime", () => ctx.app.sleep(), "chip sleep-button"),
    button(
      "More",
      "more_vert",
      () => {
        const song = player.current();
        if (song) itemMenu(ctx, song);
      },
      "chip more-button",
    ),
  ]);
  const panel = h("div", { class: "panel scroll" });
  const body = h("div", { class: "np" }, [
    h("div", { class: "np-left" }, [
      art,
      title.el,
      artist.el,
      bar,
      h("div", { class: "times" }, [now, length]),
      controls,
      volume ? volume.el : null,
      extras,
    ]),
    h("div", { class: "np-right" }, [panel]),
  ]);
  const nothing = h("div", { class: "nothing" }, [
    h("h1", {}, ["Nothing is playing"]),
    note("Choose something from Home, your library or Search."),
    button("Go to Home", "home_fill", () => ctx.app.section("home"), "pill strong"),
  ]);
  const el = h("div", { class: "page scroll playing" });

  let lines: HTMLElement[] = [];
  let singing = -2;
  let drawn: Line[] | null | undefined;
  let shownPlaying: boolean | null = null;

  const times = () => {
    const at = player.position();
    const whole = player.duration();
    wave.update();
    now.textContent = clockText(at);
    length.textContent = clockText(whole);
    bar.setAttribute("aria-valuemax", String(Math.floor(whole / 1000)));
    bar.setAttribute("aria-valuenow", String(Math.floor(at / 1000)));
    bar.setAttribute("aria-valuetext", clockText(at) + " of " + clockText(whole));
    follow(at);
  };

  const follow = (at: number) => {
    if (panelChoice !== "lyrics" || !drawn) return;
    const line = lineAt(drawn, at + 150);
    if (line === singing) return;
    singing = line;
    lines.forEach((l, i) => {
      toggleClass(l, "now", i === line);
      toggleClass(l, "past", i < line);
    });
    const current = lines[line];
    if (current) panel.scrollTop = Math.max(0, current.offsetTop - panel.offsetTop - panel.clientHeight * 0.4);
    else if (areTimed(drawn)) panel.scrollTop = 0;
  };

  const drawLyrics = () => {
    drawn = player.lines;
    singing = -2;
    lines = [];
    if (!drawn) {
      fill(panel, [note("Getting the words…")]);
      return;
    }
    if (drawn.length === 0) {
      fill(panel, [note("No words for this song.")]);
      return;
    }
    const timed = areTimed(drawn);
    lines = drawn.map((l) => {
      const el = h("p", { class: "line" }, [l.text || "♪"]);
      // A press on a line goes there (a browser's pointer; a TV seeks with the bar).
      if (timed) el.addEventListener("click", () => player.seek(l.ms));
      return el;
    });
    fill(panel, [h("div", { class: "lyrics " + (timed ? "timed" : "still") }, lines)]);
    panel.scrollTop = 0;
    follow(player.position());
  };

  const queueRow = (entry: Entry, index: number): HTMLElement => {
    const coming = index > player.queue.at;
    const moves: Choice[] = [];
    const extra: HTMLElement[] = [];
    if (coming) {
      moves.push({ label: "Move up", icon: "expand_less", run: () => player.move(entry.key, -1) });
      moves.push({ label: "Move down", icon: "expand_more", run: () => player.move(entry.key, 1) });
      moves.push({ label: "Remove from queue", icon: "remove", run: () => player.remove(entry.key) });
      extra.push(iconButton("expand_less", "Move up", () => player.move(entry.key, -1), "round small up"));
      extra.push(iconButton("expand_more", "Move down", () => player.move(entry.key, 1), "round small down"));
      extra.push(iconButton("close", "Remove from queue", () => player.remove(entry.key), "round small remove"));
    }
    const row = songRow(ctx, entry, {
      onPlay: () => player.jump(entry.key),
      mark: entry.pick ? (entry.from === "smartShuffle" ? "Suggested" : "Autoplay") : undefined,
      extra: extra,
      menu: () => itemMenu(ctx, entry, moves),
    });
    row.setAttribute("data-key", entry.key);
    if (index === player.queue.at) toggleClass(row, "current", true);
    if (index < player.queue.at) toggleClass(row, "played", true);
    return row;
  };

  const drawQueue = () => {
    drawn = undefined;
    const active = document.activeElement as HTMLElement | null;
    let key = "";
    let kind = "";
    if (active && within(active, panel)) {
      for (let node: HTMLElement | null = active; node && node !== panel; node = node.parentElement) {
        key = key || node.getAttribute("data-key") || "";
      }
      kind = active.className.split(" ").pop() || "";
    }
    // The songs played long ago stay out of sight.
    const from = Math.max(0, player.queue.at - 5);
    const rows = player.queue.songs.slice(from, from + 200).map((s, i) => queueRow(s, from + i));
    fill(panel, [h("div", { class: "rows" }, rows)]);
    const current = panel.querySelector(".row.current") as HTMLElement | null;
    if (key !== "") {
      const row = panel.querySelector('[data-key="' + key + '"]');
      const again = row && ((row.getElementsByClassName(kind)[0] || row.querySelector("button")) as HTMLElement | null);
      if (again) {
        again.focus();
        ensureVisible(again);
      }
    } else if (current) {
      panel.scrollTop = Math.max(0, current.offsetTop - panel.offsetTop - current.offsetHeight);
    }
  };

  const drawPanel = () => {
    toggleClass(lyricsTab, "on", panelChoice === "lyrics");
    toggleClass(queueTab, "on", panelChoice === "queue");
    lyricsTab.setAttribute("aria-pressed", panelChoice === "lyrics" ? "true" : "false");
    queueTab.setAttribute("aria-pressed", panelChoice === "queue" ? "true" : "false");
    if (panelChoice === "lyrics") drawLyrics();
    else drawQueue();
  };

  const choose = (wanted: "lyrics" | "queue") => {
    panelChoice = wanted;
    drawPanel();
  };

  const state = () => {
    const song = player.current();
    if (!song) return;
    if (shownPlaying !== player.wanted) {
      shownPlaying = player.wanted;
      fill(play, [icon(shownPlaying ? "pause_fill" : "play_arrow_fill")]);
      play.setAttribute("aria-label", shownPlaying ? "Pause" : "Play");
      play.setAttribute("title", shownPlaying ? "Pause" : "Play");
      toggleClass(play, "on", shownPlaying);
    }
    toggleClass(play, "waiting", player.loading);
    wave.update();
    const m = player.queue.mode;
    fill(mode, [icon(MODE_ICONS[m])]);
    mode.setAttribute("aria-label", "Mode: " + MODE_WORDS[m]);
    mode.setAttribute("title", MODE_WORDS[m]);
    mode.setAttribute("data-mode", m);
    toggleClass(mode, "on", m !== "off");
    fill(heart, [icon(song.favourite ? "favorite_fill" : "favorite")]);
    heart.setAttribute("aria-label", song.favourite ? "Remove from Liked Songs" : "Like");
    heart.setAttribute("aria-pressed", song.favourite ? "true" : "false");
    toggleClass(heart, "on", song.favourite);
  };

  const song = () => {
    const current = player.current();
    if (!current) {
      if (nothing.parentNode !== el) fill(el, [nothing]);
      behind.set("");
      return;
    }
    if (body.parentNode !== el) fill(el, [body]);
    setCover(art, current.art);
    title.set(current.title);
    artist.set(current.artist + (current.album ? " · " + current.album : ""));
    behind.set(current.art);
    state();
    times();
  };

  bar.addEventListener("click", (e) => {
    const box = bar.getBoundingClientRect();
    if (box.width > 0) player.seek((((e as MouseEvent).clientX - box.left) / box.width) * player.duration());
  });
  setKeys(bar, (key) => {
    if (key !== "left" && key !== "right") return false;
    player.seek(player.position() + (key === "left" ? -10000 : 10000));
    return true;
  });

  const stop = player.subscribe((change: Change) => {
    if (change === "song") {
      song();
      drawPanel();
    } else if (change === "state") {
      state();
    } else if (change === "time") {
      times();
    } else if (change === "queue") {
      if (body.parentNode !== el) song();
      if (panelChoice === "queue") drawQueue();
    } else if (change === "words" && panelChoice === "lyrics") {
      drawLyrics();
    }
  });

  song();
  const page: Page = {
    section: "playing",
    el: el,
    behind: behind.el,
    first: () => (player.current() ? play : (nothing.querySelector("button") as HTMLElement)),
    shown: () => {
      song();
      drawPanel();
    },
    destroy: () => {
      stop();
      wave.destroy();
      title.destroy();
      artist.destroy();
      if (volume) volume.destroy();
    },
  };
  return page;
}
