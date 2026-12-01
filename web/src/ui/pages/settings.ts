// Settings, and connecting the Encore companion server for history and mixes.
import { Platform } from "../../companion/companion";
import { companionGuess, normalizeAddress } from "../../core/url";
import { Device, saidBy } from "../../media/server";
import { Context, Page, Settings } from "../app";
import { note } from "../components";
import { button, fill, h } from "../dom";

export interface Account {
  device: Device;
  platform: Platform;
  /** The companion address to suggest when this player is served by it. */
  servedBy: string;
  signOut: () => void;
}

function row(name: string, about: string, value: string, onClick: () => void, key: string): HTMLElement {
  return h("button", { class: "setting", onClick: onClick, attrs: { "data-setting": key } }, [
    h("span", { class: "words" }, [h("span", { class: "title" }, [name]), h("span", { class: "sub" }, [about])]),
    h("span", { class: "value" }, [value]),
  ]);
}

export function settingsPage(ctx: Context, account: Account): Page {
  const rows = h("div", { class: "settings" });
  const el = h("div", { class: "page scroll" }, [h("h1", {}, ["Settings"]), rows]);
  let leaving = false;
  let signing = false;
  let gone = false;
  /** The row last pressed: where the focus comes back to. */
  let at = "";

  const change = (next: Partial<Settings>) => {
    const settings = ctx.settings;
    if (next.opens !== undefined) settings.opens = next.opens;
    if (next.sleepAfter !== undefined) settings.sleepAfter = next.sleepAfter;
    if (next.smaller !== undefined) settings.smaller = next.smaller;
    ctx.app.keep(settings);
    draw();
  };

  const draw = () => {
    const focused = document.activeElement && (document.activeElement as HTMLElement).getAttribute("data-setting");
    const s = ctx.settings;
    const linked = ctx.companion.link();
    const afters = [0, 2, 5, 15];
    fill(rows, [
      row(
        "When Encore opens",
        "Show Home, or what you had playing last",
        s.opens === "home" ? "Home" : "Now Playing",
        () => change({ opens: s.opens === "home" ? "playing" : "home" }),
        "opens",
      ),
      row(
        "Sleep mode by itself",
        ctx.app.tv ? "While music plays and the remote is untouched" : "While music plays and nothing is touched",
        s.sleepAfter === 0 ? "Off" : "After " + s.sleepAfter + " minutes",
        () => change({ sleepAfter: afters[(afters.indexOf(s.sleepAfter) + 1) % afters.length] as number }),
        "sleep",
      ),
      row(
        "Sound quality",
        "Smaller uses less of a slow network",
        s.smaller ? "Smaller" : "Original",
        () => change({ smaller: !s.smaller }),
        "quality",
      ),
      row(
        "Listening history and mixes",
        ctx.companion.words(),
        linked ? (leaving ? "Disconnect?" : "On") : "Connect",
        () => {
          at = "companion";
          if (!linked) {
            ctx.app.go(connectPage(ctx, account));
          } else if (!leaving) {
            leaving = true;
            draw();
          } else {
            leaving = false;
            ctx.companion.leave().then(() => {
              ctx.mixes = [];
              ctx.mixesAt = 0;
              ctx.recap = undefined;
              ctx.recapAt = 0;
              draw();
            });
          }
        },
        "companion",
      ),
      row(
        "Sign out",
        "Signed in to " + ctx.server.session.name + " as " + ctx.server.session.userName,
        gone ? "Signing out…" : signing ? "Press again" : "",
        () => {
          if (gone) return;
          if (signing) {
            gone = true;
            account.signOut();
          }
          signing = true;
          draw();
        },
        "signout",
      ),
      note("Encore " + __VERSION__ + " · " + account.device.name),
    ]);
    if (focused) {
      const again = rows.querySelector('[data-setting="' + focused + '"]') as HTMLElement | null;
      if (again) again.focus();
    }
  };

  draw();
  return {
    section: "settings",
    el: el,
    first: () => (rows.querySelector('[data-setting="' + at + '"]') || rows.querySelector("button")) as HTMLElement | null,
    shown: () => {
      leaving = false;
      signing = false;
      draw();
    },
  };
}

/** Two steps, as on the Roku: find the server, then say yes to sending it the sign-in. */
export function connectPage(ctx: Context, account: Account): Page {
  const input = h("input", {
    class: "field",
    label: "Encore server address",
    attrs: { type: "url", placeholder: "http://computer:8097", autocomplete: "off", spellcheck: "false", maxlength: "300" },
  });
  input.value = account.servedBy || companionGuess(ctx.server.session.address);
  const result = h("div", { class: "result" });
  const check = h("button", { class: "pill strong", attrs: { type: "submit" } }, [h("span", {}, ["Find the server"])]);
  const form = h("form", { class: "form", attrs: { novalidate: "" } }, [input, check]);
  const el = h("div", { class: "page scroll connect" }, [
    h("h1", {}, ["Listening history and mixes"]),
    note("With an Encore companion server, what plays here joins your history and your mixes show on Home."),
    form,
    result,
  ]);
  const page: Page = { section: "settings", el: el, first: () => input };

  form.addEventListener("submit", (e) => {
    e.preventDefault();
    const url = normalizeAddress(input.value);
    if (url === "") {
      fill(result, [note("That isn't a server address.")]);
      return;
    }
    fill(result, [note("Looking…")]);
    ctx.companion.check(url).then(
      (version) => {
        const connect = button(
          "Connect",
          "check",
          () => {
            fill(result, [note("Connecting…")]);
            ctx.companion.connect(url, ctx.server.session, account.device, account.platform).then(
              () => {
                ctx.mixesAt = 0;
                ctx.recap = undefined;
                ctx.recapAt = 0;
                ctx.app.toast("Connected");
                ctx.app.back();
              },
              (error) => fill(result, [note(saidBy(error))]),
            );
          },
          "pill strong connect-yes",
        );
        fill(result, [
          note("Found Encore server " + version + " at " + url + "."),
          note("Connecting sends it your music server sign-in once, so it can check who you are."),
          connect,
        ]);
        connect.focus();
      },
      (error) => fill(result, [note(saidBy(error))]),
    );
  });
  return page;
}
