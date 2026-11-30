// A playlist's name and order, changed on the music server.
import { Card, Song } from "../media/model";
import { saidBy } from "../media/server";
import { Choice, Context } from "./app";
import { button, h } from "./dom";

const NOT_YOURS = "That playlist isn't yours to change.";

/** Asks for a playlist's new name and saves it; `renamed` once the server has it. */
export function askName(ctx: Context, card: Card, renamed: () => void): void {
  const input = h("input", { class: "field", label: "Playlist name", attrs: { type: "text", autocomplete: "off", maxlength: "200" } });
  input.value = card.title;
  const save = h("button", { class: "pill strong", attrs: { type: "submit" } }, [h("span", {}, ["Save"])]);
  const form = h("form", { class: "form", attrs: { novalidate: "" } }, [
    input,
    h("div", { class: "actions" }, [save, button("Cancel", "close", () => ctx.app.close(), "pill cancel")]),
  ]);
  const panel = h("div", { class: "menu scroll", attrs: { role: "dialog", "aria-modal": "true", "aria-label": "Rename playlist" } }, [
    h("h2", {}, ["Rename playlist"]),
    form,
  ]);
  const el = h("div", { class: "shade" }, [panel]);
  let sending = false;
  form.addEventListener("submit", (e) => {
    e.preventDefault();
    const name = input.value.replace(/^\s+|\s+$/g, "");
    if (sending || name === "") return;
    if (name === card.title) {
      ctx.app.close();
      return;
    }
    sending = true;
    ctx.server.renamePlaylist(card.id, name).then(
      (how) => {
        sending = false;
        if (how !== "done") {
          ctx.app.toast(how === "refused" ? NOT_YOURS : "Renaming didn't work.");
          return;
        }
        if (el.parentNode) ctx.app.close();
        card.title = name;
        ctx.app.renamed(card.id, name);
        renamed();
        ctx.app.toast("Renamed");
      },
      (error) => {
        sending = false;
        ctx.app.toast(saidBy(error));
      },
    );
  });
  ctx.app.open({ el: el, key: () => false });
  input.select();
}

export type Move = (from: number, to: number, kind: string) => void;

/** "Move up" and "Move down" for the song at place `i`'s menu. */
export function moveChoices(i: number, length: number, move: Move): Choice[] {
  const choices: Choice[] = [];
  if (i > 0) choices.push({ label: "Move up", icon: "expand_less", run: () => move(i, i - 1, "up") });
  if (i < length - 1) choices.push({ label: "Move down", icon: "expand_more", run: () => move(i, i + 1, "down") });
  return choices;
}

/** Playlists with a move on its way: the next one waits for it. */
const moving: { [id: string]: boolean } = {};

/** Moves the song at `from` to place `to`; `moved` gets the new list once the server has it. */
export function moveEntry(ctx: Context, card: Card, songs: Song[], from: number, to: number, moved: (next: Song[]) => void): void {
  const song = songs[from];
  if (!song || !song.entryId || to < 0 || to >= songs.length || moving[card.id]) return;
  moving[card.id] = true;
  ctx.server.movePlaylistEntry(card.id, song.entryId, to).then(
    (how) => {
      moving[card.id] = false;
      if (how !== "done") {
        ctx.app.toast(how === "refused" ? NOT_YOURS : "Moving didn't work.");
        return;
      }
      const next = songs.slice();
      next.splice(from, 1);
      next.splice(to, 0, song);
      moved(next);
    },
    (error) => {
      moving[card.id] = false;
      ctx.app.toast(saidBy(error));
    },
  );
}
