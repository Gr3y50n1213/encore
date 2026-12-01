// What the screens share: tiles, song rows and the menu of a song, album or playlist.
import { clockText } from "../core/util";
import { Card, Item, Song } from "../media/model";
import { saidBy } from "../media/server";
import { Source } from "../player/queue";
import { Choice, Context } from "./app";
import { playlistArt } from "./covers";
import { button, cover, h, icon, iconButton, setMenu } from "./dom";
import { collectionPage } from "./pages/collection";

export function sourceOf(card: Card): Source {
  return { from: card.kind, context: card.id };
}

export function songsFor(ctx: Context, card: Card): Promise<Song[]> {
  if (card.kind === "album") return ctx.server.albumSongs(card.id);
  if (card.kind === "playlist") return ctx.server.playlistSongs(card.id);
  if (card.kind === "mix") return ctx.server.songs(card.songIds || []);
  return ctx.server.artistSongs(card.id, 100);
}

/** Does something with an item's songs, saying so when they don't arrive. */
export function withSongs(ctx: Context, item: Item, then: (songs: Song[], source: Source) => void): void {
  if (item.kind === "song") {
    then([item], { from: "songs", context: "" });
    return;
  }
  songsFor(ctx, item).then(
    (songs) => {
      if (songs.length === 0) ctx.app.toast("There are no songs in it.");
      else then(songs, sourceOf(item));
    },
    (error) => ctx.app.toast(saidBy(error)),
  );
}

export function play(ctx: Context, songs: Song[], from: number, source: Source): void {
  ctx.player.playList(songs, from, source);
  ctx.app.section("playing");
}

export function shuffle(ctx: Context, songs: Song[], source: Source): void {
  ctx.player.playShuffled(songs, source);
  ctx.app.section("playing");
}

function albumOf(song: Song): Card {
  return { kind: "album", id: song.albumId, title: song.album, subtitle: song.artist, art: song.art, favourite: false, artistId: song.artistId };
}

function artistOf(id: string, name: string, art: string): Card {
  return { kind: "artist", id: id, title: name, subtitle: "Artist", art: art, favourite: false, artistId: id };
}

function addToPlaylist(ctx: Context, item: Item): void {
  ctx.server.playlists().then(
    (playlists) => {
      if (playlists.length === 0) {
        ctx.app.toast("There are no playlists on the server yet.");
        return;
      }
      ctx.app.menu(
        "Add to playlist",
        playlists.map((p) => {
          const card = p as Card;
          return {
            label: card.title,
            icon: "queue_music",
            run: () =>
              withSongs(ctx, item, (songs) => {
                ctx.server.addToPlaylist(
                  card.id,
                  songs.map((s) => s.id),
                ).then((how) =>
                  ctx.app.toast(
                    how === "added" ? "Added to " + card.title : how === "refused" ? "That playlist isn't yours to change." : "Adding didn't work.",
                  ),
                );
              }),
          };
        }),
      );
    },
    (error) => ctx.app.toast(saidBy(error)),
  );
}

/** The menu of a song, album, artist, playlist or mix. */
export function itemMenu(ctx: Context, item: Item, extra: Choice[] = []): void {
  const choices: Choice[] = extra.slice();
  const add = (label: string, iconName: string, run: () => void) => choices.push({ label: label, icon: iconName, run: run });
  if (item.kind !== "song") {
    add("Play", "play_arrow_fill", () => withSongs(ctx, item, (songs, source) => play(ctx, songs, 0, source)));
    add("Shuffle", "shuffle", () => withSongs(ctx, item, (songs, source) => shuffle(ctx, songs, source)));
  }
  add("Play next", "queue_play_next", () =>
    withSongs(ctx, item, (songs, source) => {
      ctx.player.add(songs, source, "next");
      ctx.app.toast("Plays next");
    }),
  );
  add("Add to queue", "queue_music", () =>
    withSongs(ctx, item, (songs, source) => {
      ctx.player.add(songs, source, "end");
      ctx.app.toast("Added to the queue");
    }),
  );
  if (item.kind !== "artist" && item.kind !== "playlist") add("Add to playlist", "playlist_add", () => addToPlaylist(ctx, item));
  if (item.kind !== "mix") {
    const liked = item.favourite;
    add(liked ? "Remove from Liked Songs" : "Like", liked ? "favorite_fill" : "favorite", () => {
      ctx.player.setFavourite(item.id, !liked).then((ok) => {
        if (!ok) return;
        item.favourite = !liked;
        ctx.app.toast(liked ? "Removed from Liked Songs" : "Added to Liked Songs");
      });
    });
  }
  if (item.kind === "song" && item.albumId) add("Go to album", "album", () => ctx.app.go(collectionPage(ctx, albumOf(item))));
  if (item.kind === "song" && item.artistId) {
    add("Go to artist", "person", () => ctx.app.go(collectionPage(ctx, artistOf(item.artistId, item.keyArtist, item.art))));
  }
  if (item.kind === "album" && item.artistId) {
    add("Go to artist", "person", () => ctx.app.go(collectionPage(ctx, artistOf(item.artistId, item.subtitle, item.art))));
  }
  add("Play similar songs", "radio", () => {
    const seed = item.id;
    ctx.server.instantMix(seed).then(
      (songs) => {
        if (songs.length === 0) ctx.app.toast("The server found nothing similar.");
        else play(ctx, songs, 0, { from: "other", context: seed });
      },
      (error) => ctx.app.toast(saidBy(error)),
    );
  });
  // A mix is no item on the server.
  if (item.kind === "mix") choices.pop();
  ctx.app.menu(item.title, choices);
}

export function tile(ctx: Context, card: Card): HTMLElement {
  const props = {
    class: "tile tile-" + card.kind,
    onClick: () => ctx.app.go(collectionPage(ctx, card)),
    attrs: { "data-card": card.id },
  };
  const el = h("button", props, [
    card.kind === "playlist" ? playlistArt(ctx, card.id) : cover(card.art),
    h("div", { class: "title" }, [card.title]),
    h("div", { class: "sub" }, [card.subtitle]),
  ]);
  setMenu(el, () => itemMenu(ctx, card));
  return el;
}

export function songRow(
  ctx: Context,
  song: Song,
  options: { onPlay: () => void; numbered?: boolean; mark?: string; extra?: Node[]; menu?: () => void },
): HTMLElement {
  const menu = options.menu || (() => itemMenu(ctx, song));
  const main = h("button", { class: "song", onClick: options.onPlay, attrs: { "data-id": song.id } }, [
    options.numbered ? h("span", { class: "number" }, [song.number > 0 ? String(song.number) : "–"]) : cover(song.art, "small"),
    h("span", { class: "words" }, [
      h("span", { class: "title" }, [song.title]),
      h("span", { class: "sub" }, [(options.mark ? options.mark + " · " : "") + song.artist]),
    ]),
    song.favourite ? icon("favorite_fill") : null,
    h("span", { class: "length" }, [song.ms > 0 ? clockText(song.ms) : ""]),
  ]);
  setMenu(main, menu);
  const row = h("div", { class: "row" }, [main]);
  if (!ctx.app.tv) {
    (options.extra || []).forEach((node) => row.appendChild(node));
    row.appendChild(iconButton("more_vert", "More for " + song.title, menu, "round more"));
    row.addEventListener("contextmenu", (e) => {
      e.preventDefault();
      menu();
    });
  }
  return row;
}

export function items(ctx: Context, found: Item[], onSong: (song: Song) => void): HTMLElement {
  const cards = found.filter((i): i is Card => i.kind !== "song");
  const songs = found.filter((i): i is Song => i.kind === "song");
  return h("div", {}, [
    cards.length > 0
      ? h(
          "div",
          { class: "tiles" },
          cards.map((c) => tile(ctx, c)),
        )
      : null,
    songs.length > 0
      ? h(
          "div",
          { class: "rows" },
          songs.map((s) => songRow(ctx, s, { onPlay: () => onSong(s) })),
        )
      : null,
  ]);
}

export function loading(): HTMLElement {
  return h("p", { class: "note loading" }, ["Loading…"]);
}

export function note(text: string): HTMLElement {
  return h("p", { class: "note" }, [text]);
}

export function failure(error: unknown, again: () => void): HTMLElement {
  return h("div", { class: "failure" }, [note(saidBy(error)), button("Try again", "sync", again)]);
}
