// Home: where you left off, the day's mixes, and what is new, liked and listed.
import { Card, Item, Song } from "../../media/model";
import { saidBy } from "../../media/server";
import { Context, Page } from "../app";
import { failure, loading, note, play, tile } from "../components";
import { cover, fill, h } from "../dom";
import { recapCard } from "../recap/card";
import { RecapData } from "../recap/data";

const MIXES_FRESH_MS = 300000;

export function greeting(hour: number): string {
  if (hour >= 4 && hour < 12) return "Good morning";
  if (hour >= 12 && hour < 18) return "Good afternoon";
  return "Good evening";
}

export function homePage(ctx: Context): Page {
  const jump = h("div", { class: "jump-holder" });
  const year = h("div", { class: "recap-holder" });
  const mixes = h("section", { class: "shelf" });
  const recent = h("section", { class: "shelf" });
  const liked = h("section", { class: "shelf" });
  const lists = h("section", { class: "shelf" });
  const state = h("div", {}, [loading()]);
  const el = h("div", { class: "page scroll home" }, [
    h("h1", {}, [greeting(new Date().getHours())]),
    state,
    jump,
    year,
    mixes,
    recent,
    liked,
    lists,
  ]);
  const page: Page = {
    section: "home",
    el: el,
    first: () => el.querySelector(".jump, .recap-card, .tile, .failure button") as HTMLElement | null,
    shown: () => {
      showMixes();
      showRecap();
    },
  };

  const shelf = (into: HTMLElement, title: string, found: Item[]) => {
    const cards = found.filter((i): i is Card => i.kind !== "song");
    if (cards.length === 0) {
      fill(into, []);
      return;
    }
    fill(into, [
      h("h2", {}, [title]),
      h(
        "div",
        { class: "tiles line scroll" },
        cards.map((c) => tile(ctx, c)),
      ),
    ]);
    ctx.app.ready(page);
  };

  /** Plays the song again, within its album. */
  const resume = (song: Song) => {
    const now = ctx.player.current();
    if (now && now.id === song.id) {
      ctx.player.resume();
      ctx.app.section("playing");
      return;
    }
    const alone = () => play(ctx, [song], 0, { from: "songs", context: "" });
    if (!song.albumId) {
      alone();
      return;
    }
    ctx.server.albumSongs(song.albumId).then(
      (songs) => {
        for (let i = 0; i < songs.length; i++) {
          if ((songs[i] as Song).id === song.id) {
            play(ctx, songs, i, { from: "album", context: song.albumId });
            return;
          }
        }
        alone();
      },
      (error) => ctx.app.toast(saidBy(error)),
    );
  };

  const jumpCard = (song: Song) => {
    fill(jump, [
      h("button", { class: "jump", onClick: () => resume(song) }, [
        cover(song.art),
        h("span", { class: "words" }, [
          h("span", { class: "kicker" }, ["Jump back in"]),
          h("span", { class: "title" }, [song.title]),
          h("span", { class: "sub" }, [song.artist]),
        ]),
      ]),
    ]);
    ctx.app.ready(page);
  };

  const drawMixes = () => {
    if (ctx.mixes.length === 0) {
      fill(mixes, []);
      return;
    }
    // Each mix wears its first song's cover.
    const firsts = ctx.mixes.map((m) => m.items[0] as string);
    const draw = (covers: { [id: string]: string }) =>
      shelf(
        mixes,
        "Made for you",
        ctx.mixes.map(
          (m): Card => ({
            kind: "mix",
            id: m.id,
            title: m.title,
            subtitle: m.subtitle,
            art: covers["=" + m.items[0]] || "",
            favourite: false,
            artistId: "",
            songIds: m.items,
          }),
        ),
      );
    ctx.server.songs(firsts).then(
      (songs) => {
        const covers: { [id: string]: string } = {};
        songs.forEach((s) => (covers["=" + s.id] = s.art));
        draw(covers);
      },
      () => draw({}),
    );
  };

  const showMixes = () => {
    if (!ctx.companion.link()) {
      ctx.mixes = [];
      drawMixes();
      return;
    }
    if (Date.now() - ctx.mixesAt < MIXES_FRESH_MS) {
      drawMixes();
      return;
    }
    ctx.mixesAt = Date.now();
    ctx.companion.mixes(-new Date().getTimezoneOffset()).then((found) => {
      ctx.mixes = found;
      drawMixes();
    });
  };

  const drawRecap = () => {
    fill(year, ctx.recap ? [recapCard(ctx, ctx.recap, drawRecap)] : []);
    if (ctx.recap) ctx.app.ready(page);
  };

  /** The year's card, while a connected companion has a recap to show. */
  const showRecap = () => {
    if (!ctx.companion.link()) {
      ctx.recap = undefined;
      drawRecap();
      return;
    }
    if (Date.now() - ctx.recapAt < MIXES_FRESH_MS) {
      drawRecap();
      return;
    }
    ctx.recapAt = Date.now();
    ctx.companion.recap().then((found) => {
      // The same recap keeps what is already known of its songs and pictures.
      const same = ctx.recap && found && JSON.stringify(ctx.recap.recap) === JSON.stringify(found);
      if (!same) ctx.recap = found && new RecapData(ctx.server, found);
      // Asked about its songs now, so the story has them as it opens.
      if (ctx.recap) ctx.recap.load();
      drawRecap();
    });
  };

  const load = () => {
    fill(state, [loading()]);
    Promise.all([ctx.server.lastPlayed(), ctx.server.recentAlbums(), ctx.server.favouriteAlbums(), ctx.server.playlists()]).then(
      (found) => {
        const last = found[0] || ctx.player.current();
        const empty = !last && found[1].length === 0 && found[3].length === 0;
        fill(state, empty ? [note("There is no music on the server yet.")] : []);
        if (last) jumpCard(last);
        shelf(recent, "Recently added", found[1]);
        shelf(liked, "Liked albums", found[2]);
        shelf(lists, "Playlists", found[3]);
        ctx.app.ready(page);
      },
      (error) => {
        fill(state, [failure(error, load)]);
        ctx.app.ready(page);
      },
    );
  };

  load();
  return page;
}
