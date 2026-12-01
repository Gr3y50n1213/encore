// Playlist covers: a mix of the albums in them, read from their songs.
import { coversOf, Song } from "../media/model";
import { Context } from "./app";
import { cover, fill, h } from "./dom";

/** The cover made of these cells: a 2x2 mix, one picture, or the note when there are none. */
export function coverArt(covers: string[]): HTMLElement {
  if (covers.length < 4) return cover(covers[0] || "");
  return h(
    "div",
    { class: "mosaic" },
    covers.map((c) => cover(c)),
  );
}

/** Covers already worked out, by account and playlist. */
const known: { [key: string]: string[] } = {};
/** One playlist after another, so a long list of them doesn't flood the server. */
let turn: Promise<unknown> = Promise.resolve();

function keyOf(ctx: Context, id: string): string {
  return ctx.server.session.id + "/" + ctx.server.session.userId + "/" + id;
}

export function keepCovers(ctx: Context, id: string, songs: Song[]): string[] {
  return (known[keyOf(ctx, id)] = coversOf(songs));
}

/** A playlist's cover anywhere it is listed: as last seen at once, then as it is now. */
export function playlistArt(ctx: Context, id: string): HTMLElement {
  const before = known[keyOf(ctx, id)];
  const box = h("div", { class: "playlist-art" }, [coverArt(before || [])]);
  turn = turn.then(() =>
    ctx.server.playlistSongs(id).then(
      (songs) => {
        const now = keepCovers(ctx, id, songs);
        if (now.join(" ") !== (before || []).join(" ")) fill(box, [coverArt(now)]);
      },
      () => undefined,
    ),
  );
  return box;
}
