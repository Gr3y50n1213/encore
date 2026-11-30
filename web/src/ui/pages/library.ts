// The library: albums, artists, playlists, songs and favourites, a page at a time.
import { Item, Song, songsOnly } from "../../media/model";
import { Tab } from "../../media/server";
import { Context, Page } from "../app";
import { failure, items, loading, note, play } from "../components";
import { add, button, fill, h, toggleClass } from "../dom";

const TABS: Array<[Tab, string]> = [
  ["albums", "Albums"],
  ["artists", "Artists"],
  ["playlists", "Playlists"],
  ["songs", "Songs"],
  ["favourites", "Favourites"],
];

export function libraryPage(ctx: Context): Page {
  let tab: Tab = "albums";
  let found: Item[] = [];
  let total = 0;
  let busy = false;
  /** Replies for a tab left behind are dropped. */
  let turn = 0;

  const content = h("div", { class: "content" });
  const more = h("div", { class: "more-holder" });
  const tabs = h(
    "div",
    { class: "chips", attrs: { role: "tablist" } },
    TABS.map((t) =>
      h("button", { class: "chip", onClick: () => open(t[0]), attrs: { "data-tab": t[0], role: "tab" } }, [t[1]]),
    ),
  );
  const el = h("div", { class: "page scroll library" }, [h("h1", {}, ["Library"]), tabs, content, more]);
  const page: Page = { section: "library", el: el, first: () => tabs.querySelector(".chip.on") as HTMLElement | null };

  const onSong = (song: Song) => {
    const songs = songsOnly(found);
    play(ctx, songs, songs.indexOf(song), { from: "songs", context: "" });
  };

  const load = () => {
    if (busy) return;
    busy = true;
    const mine = turn;
    fill(more, [loading()]);
    ctx.server.library(tab, found.length).then(
      (next) => {
        if (mine !== turn) return;
        busy = false;
        const first = found.length === 0;
        found = found.concat(next.items);
        total = next.items.length === 0 ? found.length : next.total;
        if (found.length === 0) fill(content, [note(tab === "favourites" ? "Nothing is marked as a favourite yet." : "Nothing here yet.")]);
        else if (tab === "favourites" || first) fill(content, [items(ctx, found, onSong)]);
        else append(next.items);
        fill(more, found.length < total ? [button("Show more", "expand_more", load, "pill more-button")] : []);
        ctx.app.ready(page);
      },
      (error) => {
        if (mine !== turn) return;
        busy = false;
        fill(more, [failure(error, load)]);
      },
    );
  };

  /** Adds a later page to what is shown, so the focus stays where it is. */
  const append = (next: Item[]) => {
    const holder = content.querySelector(tab === "songs" ? ".rows" : ".tiles");
    const made = items(ctx, next, onSong).querySelector(tab === "songs" ? ".rows" : ".tiles");
    if (!holder || !made) return;
    const nodes: Node[] = [];
    for (let i = 0; i < made.childNodes.length; i++) nodes.push(made.childNodes[i] as Node);
    add(holder, nodes);
  };

  const open = (wanted: Tab) => {
    tab = wanted;
    turn += 1;
    busy = false;
    found = [];
    const chips = tabs.querySelectorAll(".chip");
    for (let i = 0; i < chips.length; i++) {
      const chip = chips[i] as HTMLElement;
      const on = chip.getAttribute("data-tab") === tab;
      toggleClass(chip, "on", on);
      chip.setAttribute("aria-selected", on ? "true" : "false");
    }
    fill(content, []);
    load();
  };

  // Near the end, the next page comes by itself.
  const near = () => {
    if (found.length < total && el.scrollHeight - el.scrollTop - el.clientHeight < el.clientHeight) load();
  };
  el.addEventListener("scroll", near);

  open("albums");
  return page;
}
