// Signing in: the server's address, then Quick Connect (Jellyfin) or the password once.
import { Http } from "../../core/http";
import { normalizeAddress } from "../../core/url";
import { Device, passwordSignIn, probe, quickPoll, quickStart, saidBy, ServerError, ServerInfo, Session } from "../../media/server";
import { App, Page } from "../app";
import { note } from "../components";
import { button, fill, h, logo } from "../dom";

export interface SignIn {
  app: App;
  http: Http;
  device: Device;
  /** The address to start with. */
  address: string;
  /** Why the sign-in is shown again. */
  message: string;
  done: (session: Session) => void;
}

const POLL_MS = 3000;

function field(label: string, type: string, value: string = ""): HTMLInputElement {
  const input = h("input", {
    class: "field",
    label: label,
    attrs: { type: type, placeholder: label, autocomplete: "off", autocapitalize: "off", spellcheck: "false", maxlength: "300" },
  });
  input.value = value;
  return input;
}

function submit(text: string): HTMLButtonElement {
  return h("button", { class: "pill strong", attrs: { type: "submit" } }, [h("span", {}, [text])]);
}

export function signInPage(options: SignIn): Page {
  const app = options.app;
  const step = h("div", { class: "step" });
  const el = h("div", { class: "page scroll signin" }, [h("div", { class: "welcome" }, [logo(), h("h1", {}, ["Encore"])]), step]);
  let timer = 0;
  /** Replies to a step left behind are dropped. */
  let turn = 0;
  let first: HTMLElement | null = null;
  const page: Page = {
    section: "home",
    el: el,
    first: () => first,
    destroy: () => {
      turn += 1;
      window.clearTimeout(timer);
    },
  };

  const next = () => {
    turn += 1;
    window.clearTimeout(timer);
    return turn;
  };

  const focusFirst = (target: HTMLElement) => {
    first = target;
    if (app.tv || target.tagName === "INPUT") target.focus();
  };

  const addressStep = (typed: string, problem: string) => {
    next();
    const input = field("Jellyfin or Emby address", "url", typed);
    const said = h("p", { class: "note problem", attrs: { role: "alert" } }, [problem]);
    const form = h("form", { class: "form", attrs: { novalidate: "" } }, [input, submit("Continue")]);
    form.addEventListener("submit", (e) => {
      e.preventDefault();
      const address = normalizeAddress(input.value);
      if (address === "") {
        said.textContent = "That isn't a server address.";
        return;
      }
      const mine = next();
      said.textContent = "Looking…";
      probe(options.http, address).then(
        (info) => {
          if (mine === turn) quickStep(info);
        },
        (error) => {
          if (mine !== turn) return;
          let why = saidBy(error);
          if (location.protocol === "https:" && address.indexOf("http:") === 0) {
            why += " This page is on https, so the browser blocks a plain http server: use its https address.";
          }
          said.textContent = why;
        },
      );
    });
    fill(step, [
      note("Your music, from your own server. For example http://computer:8096"),
      form,
      said,
    ]);
    focusFirst(input);
  };

  const quickStep = (info: ServerInfo) => {
    const mine = next();
    if (info.kind === "emby") {
      passwordStep(info, false);
      return;
    }
    fill(step, [note("Asking " + info.name + " for a code…")]);
    quickStart(options.http, info, options.device).then(
      (quick) => {
        if (mine !== turn) return;
        if (!quick) {
          passwordStep(info, false);
          return;
        }
        const other = button("Use a password instead", "lock", () => passwordStep(info, true), "pill use-password");
        const said = h("p", { class: "note", attrs: { role: "status" } }, ["Waiting for you to approve it…"]);
        fill(step, [
          h("p", { class: "note" }, ["Sign in to " + info.name + " with Quick Connect:"]),
          h("div", { class: "code" }, [quick.code]),
          note("Enter this code in the Encore app (Settings, Servers, Sign in a TV), or in Jellyfin: your profile, then Quick Connect."),
          said,
          h("div", { class: "actions" }, [other, button("Another server", "dns", () => addressStep(info.address, ""), "pill another")]),
        ]);
        focusFirst(other);
        const wait = () => {
          timer = window.setTimeout(() => {
            quickPoll(options.http, info, options.device, quick.secret).then(
              (session) => {
                if (mine !== turn) return;
                if (session) options.done(session);
                else wait();
              },
              (error) => {
                if (mine !== turn) return;
                // The code ran out: a new one.
                if (error instanceof ServerError && (error.status === 404 || error.status === 400)) quickStep(info);
                else {
                  said.textContent = saidBy(error);
                  said.className = "note problem";
                  wait();
                }
              },
            );
          }, POLL_MS);
        };
        wait();
      },
      () => {
        if (mine === turn) passwordStep(info, false);
      },
    );
  };

  const passwordStep = (info: ServerInfo, couldQuick: boolean) => {
    next();
    const name = field("User name", "text");
    const password = field("Password", "password");
    const said = h("p", { class: "note problem", attrs: { role: "alert" } });
    const form = h("form", { class: "form", attrs: { novalidate: "" } }, [name, password, submit("Sign in")]);
    form.addEventListener("submit", (e) => {
      e.preventDefault();
      if (name.value === "") {
        said.textContent = "Type your user name.";
        return;
      }
      const mine = next();
      said.textContent = "Signing in…";
      const typed = password.value;
      // The password is sent once and not kept, here either.
      password.value = "";
      passwordSignIn(options.http, info, options.device, name.value, typed).then(
        (session) => {
          if (mine === turn) options.done(session);
        },
        (error) => {
          if (mine === turn) said.textContent = saidBy(error);
        },
      );
    });
    fill(step, [
      note("Sign in to " + info.name + ". The password is sent to your server once and never stored."),
      form,
      said,
      h("div", { class: "actions" }, [
        couldQuick ? button("Use Quick Connect", "check", () => quickStep(info), "pill use-quick") : null,
        button("Another server", "dns", () => addressStep(info.address, ""), "pill another"),
      ]),
    ]);
    focusFirst(name);
  };

  addressStep(options.address, options.message);
  return page;
}
