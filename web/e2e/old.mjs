// The TV build in an old Chromium (a Selenium image of 2016, WebDriver's first protocol):
// it must start, sign in, browse with the arrows and play.
//
//   node e2e/old.mjs <name>      with WebDriver on port 4444
import assert from "node:assert/strict";
import { mkdir, writeFile } from "node:fs/promises";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { until } from "./lib.mjs";
import { files, mediaServer } from "./standin.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const name = process.argv[2] ?? "old";
const out = join(here, "..", "dist", "old-shots", name);
const driver = "http://127.0.0.1:4444/wd/hub";
const log = [];
const servers = await Promise.all([files(8100), mediaServer("jellyfin", 8101, log)]);
await mkdir(out, { recursive: true });

async function call(method, path, body) {
  const reply = await fetch(driver + path, { method, headers: { "Content-Type": "application/json" }, body: body && JSON.stringify(body) });
  const text = await reply.text();
  const data = text.startsWith("{") ? JSON.parse(text) : {};
  if (!reply.ok || data.status > 0) throw new Error(`WebDriver ${path}: ${reply.status} ${text.slice(0, 300)}`);
  return data;
}

// A container may still be installing what the browser needs.
await until(async () => (await fetch(`${driver}/status`).catch(() => null))?.ok, "the old browser", 300000);
const options = { args: ["--window-size=1280,720", "--disable-gpu"] };
if (process.env.CHROME_BINARY) {
  options.binary = process.env.CHROME_BINARY;
  // Inside a throwaway container, as its only user.
  options.args.push("--no-sandbox");
}
const made = await call("POST", "/session", { desiredCapabilities: { browserName: "chrome", chromeOptions: options, loggingPrefs: { browser: "ALL" } } });
const session = `/session/${made.sessionId}`;
const run = async (script) => (await call("POST", `${session}/execute`, { script, args: [] })).value;
const keys = (...value) => call("POST", `${session}/keys`, { value });
const KEY = { enter: "", left: "", up: "", right: "", down: "" };
let n = 0;
const shot = async (what) => {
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
