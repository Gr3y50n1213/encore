// The TV build in an old Chromium (a Selenium image of 2016, WebDriver's first protocol):
// it must start, sign in, browse with the arrows and play.
//
//   node e2e/old.mjs <name>      with WebDriver on port 4444
//
// It ends with 75 when the browser never came up, or never answered while being started;
// old.sh, which CI runs, then tries again in a fresh container. Nothing of the player has
// run by then.
import assert from "node:assert/strict";
import { mkdir, writeFile } from "node:fs/promises";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { until } from "./lib.mjs";
import { standIn } from "./recap-standin.mjs";
import { companion, files, mediaServer } from "./standin.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const name = process.argv[2] ?? "old";
const out = join(here, "..", "dist", "old-shots", name);
const driver = "http://127.0.0.1:4444/wd/hub";
const log = [];
const servers = await Promise.all([files(8100), mediaServer("jellyfin", 8101, log), companion(8103, log)]);
await mkdir(out, { recursive: true });

async function call(method, path, body, ms) {
  const signal = ms ? AbortSignal.timeout(ms) : undefined;
  const reply = await fetch(driver + path, { method, signal, headers: { "Content-Type": "application/json" }, body: body && JSON.stringify(body) });
  const text = await reply.text();
  const data = text.startsWith("{") ? JSON.parse(text) : {};
  if (!reply.ok || data.status > 0) throw new Error(`WebDriver ${path}: ${reply.status} ${text.slice(0, 300)}`);
  return data;
}

// A container may still be installing what the browser needs.
try {
  await until(async () => (await fetch(`${driver}/status`, { signal: AbortSignal.timeout(10000) }).catch(() => null))?.ok, "the old browser", 300000);
} catch (error) {
  console.log(`the browser never came up: ${error.message}`);
  process.exit(75);
}
const options = { args: ["--window-size=1280,720", "--disable-gpu"] };
if (process.env.CHROME_BINARY) {
  options.binary = process.env.CHROME_BINARY;
  // Inside a throwaway container, as its only user.
  options.args.push("--no-sandbox");
}
const wanted = { desiredCapabilities: { browserName: "chrome", chromeOptions: options, loggingPrefs: { browser: "ALL" } } };
let made;
try {
  // It takes seconds when it works.
  made = await call("POST", "/session", wanted, 90000);
} catch (error) {
  // No reply at all: the driver is stuck. A reply that says no is a failure as it stands.
  if (error.name !== "TimeoutError" && !(error instanceof TypeError)) throw error;
  console.log(`no answer to starting the browser: ${error.cause?.code ?? error.name}`);
  process.exit(75);
}
const session = `/session/${made.sessionId}`;
const run = async (script) => (await call("POST", `${session}/execute`, { script, args: [] })).value;
const keys = (...value) => call("POST", `${session}/keys`, { value });
const KEY = { back: "\uE00C", enter: "", left: "", up: "", right: "", down: "" };
let n = 0;
const shot = async (what) => {
  // Asked at once, an old engine can still be showing the screen before.
  await new Promise((r) => setTimeout(r, 500));
  const picture = (await call("GET", `${session}/screenshot`)).value;
  await writeFile(join(out, `${++n}-${what}.png`), Buffer.from(picture, "base64"));
};
const focused = () => run("var e = document.activeElement; return e ? e.className + ' | ' + e.textContent : '';");
const wait = (script, what) => until(() => run(script), what, 30000);

try {
  console.log(`engine: ${await run("return navigator.userAgent;")}`);
  await call("POST", `${session}/url`, { url: `http://127.0.0.1:8100/webos/` });
  await run("window.__errors = []; window.onerror = function (m) { window.__errors.push(String(m)); };");
  await wait("return !!document.querySelector('input');", "the sign-in page");
  await shot("sign-in");
  await run("document.querySelector('input').focus();");
  await keys(..."127.0.0.1:8101".split(""), KEY.enter);
  await wait("return document.body.textContent.indexOf('482917') >= 0;", "the code");
  await shot("quick-connect");
  await wait("return document.querySelectorAll('.tile').length > 5;", "Home");
  await wait("return !!document.querySelector('.jump') && document.activeElement.className.indexOf('jump') >= 0;", "the focus");
  await shot("home");
  // The layout holds: the menu beside the page, tiles in a row at their size.
  const sizes = await run(
    "var r = document.querySelector('.rail').getBoundingClientRect(), p = document.querySelector('.page').getBoundingClientRect();" +
      "var t = document.querySelectorAll('.tiles .tile'), a = t[0].getBoundingClientRect(), b = t[1].getBoundingClientRect();" +
      "var c = t[0].querySelector('.cover').getBoundingClientRect();" +
      "return [r.right <= p.left + 1, a.top === b.top && b.left > a.right, Math.abs(a.width / window.innerWidth - 0.115) < 0.01, Math.abs(c.width - c.height) < 2];",
  );
  assert.deepEqual(sizes, [true, true, true, true], "menu, row, tile width, square cover");
  await keys(KEY.down);
  assert.match(await focused(), /tile/);
  await keys(KEY.right);
  await keys(KEY.enter);
  await wait("return document.querySelectorAll('.collection .song').length > 5;", "an album");
  await wait("return document.activeElement.className.indexOf('first') >= 0;", "Play focused");
  await shot("album");
  await keys(KEY.enter);
  await wait("var a = document.querySelector('.times .at'); return !!a && a.textContent !== '0:00';", "music");
  await wait("return !!document.querySelector('.lyrics .line.now');", "the words");
  await wait("var p = document.querySelector('.wave-played'); return !!p && p.getAttribute('d').length > 6;", "the wavy bar");
  await shot("playing");
  assert.deepEqual(await run("return window.__errors;"), []);
  assert.ok(log.some((r) => r.path === "/Sessions/Playing"), "the server was told");

  // The year recap, with the companion connected: every screen, with the remote.
  const link = JSON.stringify({ url: "http://127.0.0.1:8103", refresh: standIn.seeded, device: "dev1" });
  await run(`localStorage.setItem('encore.companion', ${JSON.stringify(link)});`);
  await call("POST", `${session}/refresh`, {});
  await run("window.__errors = []; window.onerror = function (m) { window.__errors.push(String(m)); };");
  await wait("return !!document.querySelector('.recap-card') && !!document.querySelector('.jump');", "the recap's card");
  await run("document.querySelector('.recap-card').focus();");
  await new Promise((r) => setTimeout(r, 1500));
  await shot("recap-card");
  await keys(KEY.enter);
  const screen = async (page, ready) => {
    await wait(`return !!document.querySelector('.recap[data-page="${page}"]') && (${ready});`, `the recap's ${page}`);
    await new Promise((r) => setTimeout(r, 1200));
    await shot(`recap-${page}`);
    // Nothing sticks out sideways, and no words are cut.
    assert.deepEqual(
      await run(
        "var out = [], w = window.innerWidth, h = window.innerHeight;" +
          "Array.prototype.forEach.call(document.querySelectorAll('.recap .rc-head'), function (e) { if (e.scrollWidth > e.clientWidth + 1) out.push('cut ' + e.textContent); });" +
          "Array.prototype.forEach.call(document.querySelectorAll('.recap button:not(.rc-row):not(.rc-card)'), function (e) { var r = e.getBoundingClientRect(); if (r.width && (r.left < -1 || r.right > w + 1 || r.top < -1 || r.bottom > h + 1)) out.push('outside ' + e.textContent + e.className); });" +
          "return out;",
      ),
      [],
      `${page} fits`,
    );
  };
  const onward = async (page) => {
    // The screen's main button has the focus.
    await wait("return document.activeElement.hasAttribute('data-primary');", `${page}'s button focused`);
    await keys(KEY.enter);
  };
  await screen("welcome", "document.querySelectorAll('.rc-collage svg[data-picture]').length === 4");
  await onward("welcome");
  await screen("artist", "!!document.querySelector('.rc-photo svg[data-picture]') && !!document.querySelector('.rc-snip')");
  await onward("artist");
  await screen("songs", "!!document.querySelector('.rc-hero svg[data-picture]')");
  await onward("songs");
  await screen("album", "!!document.querySelector('.rc-album-room svg[data-picture]') && !!document.querySelector('.rc-badge')");
  // Play album has the focus: Next is beside it.
  await keys(KEY.right);
  await keys(KEY.enter);
  await screen("minutes", "document.querySelectorAll('.rc-mosaic svg[data-picture]').length === 4");
  await onward("minutes");
  await screen("share", "!!document.querySelector('.rc-card.rc-here canvas')");
  await onward("share");
  await screen("playlist", "document.querySelectorAll('.rc-row').length > 10");
  await keys(KEY.back);
  assert.deepEqual(await run("return window.__errors;"), []);
  console.log(`ok ${name}`);
} catch (error) {
  await shot("failure").catch(() => {});
  console.log(await run("return window.__errors;").catch(() => "no errors to read"));
  const logged = await call("POST", `${session}/log`, { type: "browser" }).catch(() => ({ value: [] }));
  console.log(logged.value.slice(-15));
  throw error;
} finally {
  await call("DELETE", session).catch(() => {});
  servers.forEach((s) => s.close());
}
process.exit(0);
