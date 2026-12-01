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
    await messageClear(page, name);
  };
}

/** A message on the screen covers no control, stays above where pages begin and shows all
 *  of its words. Nothing to check without one. */
export async function messageClear(page, what) {
  const wrong = await page.evaluate(() => {
    const toast = document.querySelector(".toast");
    if (!toast) return [];
    const found = [];
    const t = toast.getBoundingClientRect();
    if (t.top < -0.5 || t.left < -0.5 || t.right > window.innerWidth + 0.5) found.push("off the screen");
    const shown = document.querySelector(".main .page");
    if (shown && t.bottom > shown.getBoundingClientRect().top + 0.5) found.push("over the page");
    const words = toast.querySelector("span");
    if (words.scrollWidth > words.clientWidth + 1 || words.scrollHeight > words.clientHeight + 1) found.push("words cut");
    for (const el of document.querySelectorAll("button, input, [tabindex]")) {
      const r = el.getBoundingClientRect();
      const left = Math.max(r.left, t.left);
      const right = Math.min(r.right, t.right);
      const top = Math.max(r.top, t.top);
      const bottom = Math.min(r.bottom, t.bottom);
      if (right - left < 0.5 || bottom - top < 0.5) continue;
      // The message takes no pointer, so this finds what is under it: not the control,
      // when that is scrolled out of sight or behind something else.
      const under = document.elementFromPoint((left + right) / 2, (top + bottom) / 2);
      if (under && el.contains(under)) found.push(`over ${el.className}: ${el.getAttribute("aria-label") || el.textContent}`);
    }
    return found.map((f) => `"${toast.textContent}" ${f}`);
  });
  assert.deepEqual(wrong, [], `the message on ${what}`);
}

/** Waits until every entrance and fade on the page has finished, so a picture doesn't
 *  catch one halfway. What turns or bobs for ever doesn't count. */
export async function arrived(page) {
  await page.waitForFunction(
    () => document.getAnimations().every((a) => a.playState !== "running" || a.effect.getComputedTiming().iterations === Infinity),
    null,
    { timeout: 10000 },
  );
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
