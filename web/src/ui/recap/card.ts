// Home's way into the recap: a card in the year's colours, there only when the companion
// server has a recap this player may show.
import { readJson } from "../../core/storage";
import { num, obj, str } from "../../core/util";
import * as words from "../../recap/model";
import { css, screenTones, WHITE } from "../../recap/tones";
import { Context } from "../app";
import { h, icon } from "../dom";
import { blob } from "./art";
import { RecapData } from "./data";
import { openRecap } from "./story";

/** Whether this profile has already got to the end of this year's story here. */
function finished(ctx: Context, year: number): boolean {
  const kept = obj(readJson(ctx.store, "recap"));
  return str(kept.who) === ctx.server.session.id + "/" + ctx.server.session.userId && num(kept.year) === year && kept.finished === true;
}

export function recapCard(ctx: Context, data: RecapData, redraw: () => void): HTMLElement {
  const r = data.recap;
  const t = screenTones(r.colours, "welcome");
  const fresh = !finished(ctx, r.year);
  const line = r.soFar ? "So far, to " + words.countedThrough(r) : "Your " + r.year + " is ready";
  const open = () =>
    openRecap(ctx, data, () => {
      // Once the story is gone: its card may now say "Play it again". It is a new card,
      // so a remote goes back to it.
      window.setTimeout(() => {
        redraw();
        const card = document.querySelector(".recap-card") as HTMLElement | null;
        if (card && ctx.app.tv) card.focus();
      }, 0);
    });
  const mark = h("span", { class: "recap-mark", attrs: { "aria-hidden": "true" } });
  mark.appendChild(blob(88, "cookie", t.accent));
  const letters = h("span", { class: "recap-mark-words", attrs: { dir: "ltr" } }, [words.mark(r)]);
  letters.style.color = css(t.onAccent);
  mark.appendChild(letters);
  const fresher = h("span", { class: "recap-new" }, ["New"]);
  fresher.style.color = css(t.badge);
  const sub = h("span", { class: "recap-line" }, [line]);
  sub.style.color = css(t.text);
  const go = h("span", { class: "recap-go" }, [icon("play_arrow_fill"), h("span", {}, [fresh ? "Play your year" : "Play it again"])]);
  go.style.color = css(t.onAccent);
  go.style.backgroundColor = css(t.accent);
  const card = h(
    "button",
    {
      class: "recap-card",
      label: "Your " + r.year + " in music. " + line + "." + (fresh ? " New." : ""),
      onClick: open,
      attrs: { "data-year": String(r.year) },
    },
    [mark, h("span", { class: "recap-words" }, [fresh ? fresher : null, h("span", { class: "recap-title" }, [words.WELCOME_TITLE]), sub, go])],
  );
  card.style.color = css(WHITE);
  card.style.backgroundColor = css(t.ground);
  return card;
}
