// An album, artist, playlist or mix: its cover, Play and Shuffle, and what is in it.
import { Card, Item, Song } from "../../media/model";
import { Context, Page } from "../app";
import { failure, itemMenu, loading, note, play, shuffle, songRow, sourceOf, tile, withSongs } from "../components";
import { button, cover, fill, h, iconButton } from "../dom";
import { askName, moveChoices, moveEntry } from "../playlist";

/** A playlist's cover as the phone draws it: four different albums in the playlist's
 *  order; with fewer than four, the first song's alone. */
export function coversOf(songs: Song[]): string[] {
  const seen: { [id: string]: boolean } = {};
  const firsts: string[] = [];
  for (let i = 0; i < songs.length; i++) {
    const song = songs[i] as Song;
    const album = "=" + (song.albumId || song.id);
    if (seen[album]) continue;
    seen[album] = true;
    firsts.push(song.art);
    if (firsts.length === 4) return firsts;
  }
  return songs[0] ? [songs[0].art] : [];
}

export function collectionPage(ctx: Context, card: Card): Page {
  const art = h("div", { class: "head-art " + (card.kind === "artist" ? "round-art" : "") }, [cover(card.art)]);
  const count = h("div", { class: "sub count" });
  let songs: Song[] = [];

  const run = (shuffled: boolean) => {
    const go = (list: Song[]) => {
      if (shuffled) shuffle(ctx, list, sourceOf(card));
      else play(ctx, list, 0, sourceOf(card));
    };
    if (songs.length > 0) go(songs);
    else withSongs(ctx, card, go);
  };

  const start = button("Play", "play_arrow_fill", () => run(false), "pill strong first");
  const actions = h("div", { class: "actions" }, [
    start,
    button("Shuffle", "shuffle", () => run(true)),
    iconButton("more_vert", "More", () => itemMenu(ctx, card)),
  ]);
  const content = h("div", { class: "content" }, [loading()]);
  const heading = h("h1", {}, [card.title]);
  const el = h("div", { class: "page scroll collection" }, [
    h("header", { class: "head" }, [
      art,
      h("div", { class: "head-words" }, [heading, h("div", { class: "sub" }, [card.subtitle]), count, actions]),
    ]),
    content,
  ]);
  // A playlist can be renamed, and put in another order where the server allows it.
  const ordered = card.kind === "playlist" && ctx.server.canReorder();
  let ordering = false;
  let order: HTMLButtonElement | null = null;
  if (card.kind === "playlist") {
    const more = actions.lastChild as Node;
    actions.insertBefore(
      button(
        "Rename",
        "edit",
        () =>
          askName(ctx, card, () => {
            heading.textContent = card.title;
          }),
        "pill rename",
      ),
      more,
    );
    // A TV moves songs from their menus (hold OK).
    if (ordered && !ctx.app.tv) {
      order = button(
        "Change order",
        "sort",
        () => {
          ordering = !ordering;
          (order!.querySelector(".in > span") as HTMLElement).textContent = ordering ? "Done" : "Change order";
          order!.setAttribute("aria-pressed", ordering ? "true" : "false");
          show(songs);
        },
        "pill order",
      );
      actions.insertBefore(order, more);
    }
  }
  const page: Page = { section: "library", el: el, first: () => start };

  const show = (list: Song[]) => {
    songs = list;
    count.textContent = list.length === 1 ? "1 song" : list.length + " songs";
    if (card.kind === "playlist") {
      const covers = coversOf(list);
      if (covers.length === 4) {
        fill(art, [
          h(
            "div",
            { class: "mosaic" },
            covers.map((c) => cover(c)),
          ),
        ]);
      } else if (covers.length === 1) {
        fill(art, [cover(covers[0] as string)]);
      }
    }
    fill(content, [
      list.length === 0
        ? note("There are no songs in it.")
        : h("div", { class: "rows" }, list.map(row)),
    ]);
    ctx.app.ready(page);
  };

  const move = (from: number, to: number, kind: string) => {
    moveEntry(ctx, card, songs, from, to, (next) => {
      show(next);
      // The focus follows the song.
      const moved = content.querySelectorAll(".row")[to] as HTMLElement | undefined;
      const again = moved && ((moved.getElementsByClassName(kind)[0] || moved.querySelector("button")) as HTMLElement | null);
      if (again && !(again as HTMLButtonElement).disabled) again.focus();
      else if (moved) (moved.querySelector("button") as HTMLElement).focus();
    });
  };

  const row = (s: Song, i: number, list: Song[]): HTMLElement => {
    const extra: HTMLElement[] = [];
    if (ordering) {
      if (i > 0) extra.push(iconButton("expand_less", "Move " + s.title + " up", () => move(i, i - 1, "up"), "round small up"));
      if (i < list.length - 1) {
        extra.push(iconButton("expand_more", "Move " + s.title + " down", () => move(i, i + 1, "down"), "round small down"));
      }
    }
    return songRow(ctx, s, {
      numbered: card.kind === "album",
      onPlay: () => play(ctx, list, i, sourceOf(card)),
      extra: extra,
      menu: ordered && s.entryId ? () => itemMenu(ctx, s, moveChoices(i, list.length, move)) : undefined,
    });
  };

  const albums = (found: Item[]) => {
    count.textContent = found.length === 1 ? "1 album" : found.length + " albums";
    const cards = found.filter((i): i is Card => i.kind !== "song");
    fill(content, [
      cards.length === 0
        ? note("No albums are listed for this artist.")
        : h(
            "div",
            { class: "tiles" },
            cards.map((c) => tile(ctx, c)),
          ),
    ]);
    ctx.app.ready(page);
  };

  const load = () => {
    fill(content, [loading()]);
    const failed = (error: unknown) => fill(content, [failure(error, load)]);
    if (card.kind === "artist") ctx.server.artistAlbums(card.id).then(albums, failed);
    else if (card.kind === "album") ctx.server.albumSongs(card.id).then(show, failed);
    else if (card.kind === "playlist") ctx.server.playlistSongs(card.id).then(show, failed);
    else ctx.server.songs(card.songIds || []).then(show, failed);
  };

  load();
  return page;
}
