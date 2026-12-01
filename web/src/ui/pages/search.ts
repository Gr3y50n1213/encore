// Search: artists, albums and songs, as you type.
import { Item, Song, songsOnly } from "../../media/model";
import { Context, Page } from "../app";
import { failure, loading, note, play, songRow, tile } from "../components";
import { fill, h, icon } from "../dom";

const WAIT_MS = 400;

export function searchPage(ctx: Context): Page {
  const input = h("input", {
    class: "field",
    label: "Search your music",
    attrs: { type: "text", placeholder: "Artists, albums and songs", autocomplete: "off", spellcheck: "false", maxlength: "100" },
  });
  const content = h("div", { class: "content" });
  const el = h("div", { class: "page scroll search" }, [
    h("h1", {}, ["Search"]),
    // The ring comes right after the field: it shows the field's focus round the whole box.
    h("div", { class: "searchbar" }, [icon("search"), input, h("span", { class: "ring" })]),
    content,
  ]);
  const page: Page = {
    section: "search",
    el: el,
    first: () => input,
    // Ready to type (on a TV the frame sees to the focus).
    shown: () => {
      if (!ctx.app.tv && input.value === "") input.focus();
    },
    destroy: () => window.clearTimeout(timer),
  };
  let timer = 0;
  let asked = "";

  const section = (title: string, found: Item[], songs: Song[]) => {
    if (found.length === 0) return null;
    const body =
      (found[0] as Item).kind === "song"
        ? h(
            "div",
            { class: "rows" },
            songs.map((s, i) => songRow(ctx, s, { onPlay: () => play(ctx, songs, i, { from: "search", context: asked.slice(0, 100) }) })),
          )
        : h(
            "div",
            { class: "tiles" },
            found.map((c) => tile(ctx, c as Exclude<Item, Song>)),
          );
    return h("section", { class: "shelf" }, [h("h2", {}, [title]), body]);
  };

  const search = () => {
    const text = input.value.replace(/^\s+|\s+$/g, "");
    if (text === asked) return;
    asked = text;
    if (text === "") {
      fill(content, []);
      return;
    }
    fill(content, [loading()]);
    ctx.server.search(text).then(
      (found) => {
        if (text !== asked) return;
        const of = (kind: string) => found.filter((i) => i.kind === kind);
        const songs = songsOnly(found);
        fill(content, [
          found.length === 0 ? note("Nothing found for “" + text + "”.") : null,
          section("Artists", of("artist"), songs),
          section("Albums", of("album"), songs),
          section("Songs", songs, songs),
        ]);
      },
      (error) => {
        if (text !== asked) return;
        asked = "";
        fill(content, [failure(error, search)]);
      },
    );
  };

  input.addEventListener("input", () => {
    window.clearTimeout(timer);
    timer = window.setTimeout(search, WAIT_MS);
  });
  input.addEventListener("keydown", (e) => {
    if ((e as KeyboardEvent).keyCode !== 13) return;
    window.clearTimeout(timer);
    search();
  });
  return page;
}
