// What the browser tests share: a page that is watched for errors, refused content and
// requests to anywhere but the test's own servers; scenarios; and a remote control.
import assert from "node:assert/strict";
import { mkdir } from "node:fs/promises";

export const KEYS = { webosBack: 461, tizenBack: 10009, playPause: 10252, play: 415, pause: 19, next: 10233, yellow: 405, forward: 417 };

export async function watched(browser, options) {
  const { allowed, name, ...context } = options;
  const made = await browser.newContext(context);
  const problems = [];
  await made.addInitScript(() => {
    window.__refused = [];
    document.addEventListener("securitypolicyviolation", (e) => window.__refused.push(`${e.violatedDirective} ${e.blockedURI}`));
  });
  const page = await made.newPage();
  page.on("pageerror", (e) => problems.push(`script error: ${e.message}`));
  page.on("console", (m) => {
    // A refused or missing answer is part of some tests; the browser logs each one.
    if (m.type() === "error" && !/Failed to load resource/.test(m.text())) problems.push(`console: ${m.text()}`);
  });
  page.on("request", (r) => {
    const url = r.url();
    // A saved recap picture is a blob: the page's own, not a request anywhere.
    if (url.startsWith("data:") || url.startsWith("blob:")) return;
    if (!allowed.some((origin) => url.startsWith(origin + "/"))) problems.push(`request elsewhere: ${url}`);
  });
  return {
    page,
    async done() {
      const refused = await page.evaluate(() => window.__refused).catch(() => []);
      // The Samsung library's address exists only on a Samsung TV.
      problems.push(...refused.map((r) => `refused by the policy: ${r}`));
      await made.close();
      assert.deepEqual(problems, [], `${name}: ${problems.join("\n")}`);
    },
  };
}

export function shots(folder) {
  let n = 0;
  return async (page, name) => {
    await mkdir(folder, { recursive: true });
    n += 1;
    // Covers still on their way would leave grey squares.
    await page.waitForFunction(() => Array.from(document.images).every((i) => i.complete), null, { timeout: 5000 }).catch(() => {});
    await page.screenshot({ path: `${folder}/${String(n).padStart(2, "0")}-${name}.png` });
  };
}

/** Waits until `test` (run here, not in the page) answers true. */
export async function until(test, what, ms = 15000) {
  const end = Date.now() + ms;
  while (Date.now() < end) {
    if (await test()) return;
    await new Promise((r) => setTimeout(r, 100));
  }
  throw new Error(`still not: ${what}`);
}

/** A key of a TV remote that a computer keyboard hasn't. */
export async function remote(page, code) {
  await page.evaluate((code) => {
    for (const type of ["keydown", "keyup"]) {
      const event = new KeyboardEvent(type, { bubbles: true, cancelable: true });
      Object.defineProperty(event, "keyCode", { get: () => code });
      (document.activeElement ?? document.body).dispatchEvent(event);
    }
  }, code);
}

/** What has the focus, as words. */
export function focused(page) {
  return page.evaluate(() => {
    const el = document.activeElement;
    if (!el || el === document.body) return "";
    return `${el.className} | ${el.getAttribute("aria-label") ?? ""} | ${el.textContent}`.trim();
  });
}

/** Presses `key` until what is focused matches. */
export async function press(page, key, matching, most = 12) {
  for (let i = 0; i < most; i++) {
    if (matching.test(await focused(page))) return;
    await page.keyboard.press(key);
  }
  assert.match(await focused(page), matching, `after ${most} presses of ${key}`);
}

export async function holdOk(page) {
  await page.keyboard.down("Enter");
  await page.waitForTimeout(800);
  await page.keyboard.up("Enter");
}
