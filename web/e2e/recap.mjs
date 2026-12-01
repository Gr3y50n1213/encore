// The year recap in the browser tests (ui/recap/): every screen in the computer, phone,
// tablet and TV looks, with their pictures in dist/shots/recap-*, and the story's rules.
import assert from "node:assert/strict";
import { copyFile, readFile } from "node:fs/promises";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { arrived, focused, holdOk, KEYS, press, remote, until, watched } from "./lib.mjs";
import { shownAs, standIn } from "./recap-standin.mjs";

const out = join(dirname(fileURLToPath(import.meta.url)), "..", "dist", "shots");

export function recapScenarios({ chrome, fox, allowed, asked, signedIn, app, companion }) {
  /** A page signed in and connected to the companion, on Home. */
  async function opened(browser, name, options, target = "web", before = null) {
    const w = await watched(browser, { name, allowed, ...options });
    const { page } = w;
    await signedIn(page.context());
    await page.context().addInitScript(
      ([url, key]) => {
        if (!sessionStorage.getItem("linked")) {
          localStorage.setItem("encore.companion", JSON.stringify({ url: url, refresh: key, device: "dev1" }));
          sessionStorage.setItem("linked", "1");
        }
      },
      [companion, standIn.seeded],
    );
    if (before) await page.context().addInitScript(before);
    await page.route("**/$WEBAPIS/**", (route) => route.fulfill({ body: "", contentType: "text/javascript" }));
    await page.goto(`${app}/${target}/`);
    await page.getByRole("heading", { name: "Recently added" }).waitFor({ timeout: 20000 });
    return w;
  }

  const on = (page, kind) => page.locator(`.recap[data-page="${kind}"]`).waitFor();
  const pictures = (page, selector, count = 1) =>
    until(async () => (await page.locator(`${selector} svg[data-picture]`).count()) >= count, `pictures in ${selector}`);
  const settle = (page, ms = 1300) => page.waitForTimeout(ms);
  const progress = (page) => page.locator(".recap").getAttribute("data-progress").then(Number);
  const attribute = (page, name) => page.locator(".recap").getAttribute(name);

  /** Nothing sticks out sideways, no words are cut, and the buttons that don't scroll are
   *  wholly on screen. */
  async function fits(page, what) {
    const wrong = await page.evaluate(() => {
      const found = [];
      const w = window.innerWidth;
      const h = window.innerHeight;
      for (const el of document.querySelectorAll(".recap .rc-head")) {
        if (el.scrollWidth > el.clientWidth + 1) found.push(`words cut: ${el.textContent}`);
      }
      for (const el of document.querySelectorAll(".recap .scroll")) {
        if (el.scrollWidth > el.clientWidth + 1) found.push(`too wide by ${el.scrollWidth - el.clientWidth}: ${el.className}`);
      }
      // On a computer or a TV the words and the cover need no scrolling.
      if (w > h && h >= 640) {
        for (const el of document.querySelectorAll(".recap .rc-words, .recap .rc-hero-pane, .recap .rc-list-pane")) {
          if (el.scrollHeight > el.clientHeight + 1) found.push(`too tall by ${el.scrollHeight - el.clientHeight}: ${el.className}`);
        }
      }
      // The first song's name stands under its cover, not behind it.
      const hero = document.querySelector(".recap .rc-hero");
      const name = document.querySelector(".recap .rc-hero-name .rc-head");
      if (hero && name && name.getBoundingClientRect().top < hero.getBoundingClientRect().bottom - 1) found.push("the name is under the cover");
      for (const el of document.querySelectorAll(".recap button:not(.rc-card)")) {
        const r = el.getBoundingClientRect();
        if (!r.width) continue;
        const scrolls = el.closest(".scroll");
        if (r.left < -1 || r.right > w + 1 || (!scrolls && (r.top < -1 || r.bottom > h + 1))) found.push(`off screen: ${el.className} ${el.textContent}`);
      }
      return found;
    });
    assert.deepEqual(wrong, [], what);
  }

  /** The pictures have arrived, the pieces have settled: a screenshot that fits. */
  async function picture(page, shot, name, wait = 1300) {
    await settle(page, wait);
    await arrived(page);
    await fits(page, name);
    await shot(page, name);
  }

  /** The screen, with its pictures (`covers`: how many the welcome's shapes have). */
  async function ready(page, kind, noArt = false, covers = 4) {
    await on(page, kind);
    if (noArt) return;
    if (kind === "welcome") await pictures(page, ".rc-collage", covers);
    if (kind === "artist") await pictures(page, ".rc-portrait");
    if (kind === "songs") await pictures(page, ".rc-hero");
    if (kind === "album") await pictures(page, ".rc-album-room");
    if (kind === "minutes") await pictures(page, ".rc-mosaic", 4);
  }

  /** Saves the picture in the middle and checks it is a 1080 by 1920 PNG. */
  async function save(page, name, kind) {
    const [download] = await Promise.all([page.waitForEvent("download"), page.getByRole("button", { name: "Save", exact: true }).click()]);
    assert.equal(download.suggestedFilename(), `Encore 2026 ${kind}.png`);
    const path = await download.path();
    const data = await readFile(path);
    assert.deepEqual([...data.subarray(0, 4)], [137, 80, 78, 71], "a PNG");
    assert.deepEqual([data.readUInt32BE(16), data.readUInt32BE(20)], [1080, 1920]);
    await copyFile(path, join(out, name, `saved-${kind}.png`));
  }

  /** Every screen with a mouse or a finger, and every picture saved. */
  async function walk(page, shot, name, { mode = "full", noArt = false, saves = true, onward = "Next" } = {}) {
    const next = () => page.locator(".recap").getByRole("button", { name: onward, exact: true }).click();
    await page.locator(".recap-card").waitFor();
    await shot(page, "home-card");
    await page.locator(".recap-card").click();
    await ready(page, "welcome", noArt, mode === "short" ? 1 : 4);
    await picture(page, shot, "1-welcome");
    await page.getByRole("button", { name: "Play my year" }).click();
    await ready(page, "artist", noArt);
    await until(async () => (await attribute(page, "data-sound")) === "playing", "the artist's song");
    await picture(page, shot, "2-artist");
    await page.keyboard.press("ArrowRight");
    await ready(page, "songs", noArt);
    if (mode !== "short") await until(async () => (await attribute(page, "data-sound")) === "playing", "the first song");
    await picture(page, shot, "3-songs");
    if (mode !== "short") {
      await page.keyboard.press("ArrowRight");
      await ready(page, "album", noArt);
      await picture(page, shot, "4-album");
      await page.keyboard.press("ArrowRight");
      await ready(page, "minutes", noArt);
      await picture(page, shot, "5-minutes");
      await next();
    } else {
      await next();
    }
    await ready(page, "share");
    const save1 = page.getByRole("button", { name: "Save", exact: true });
    await until(async () => await save1.isEnabled(), "the pictures ready to save");
    await picture(page, shot, "6-share");
    const kinds = mode === "short" ? ["artist", "songs"] : ["artist", "songs", "album", "minutes"];
    for (let i = 0; i < kinds.length; i++) {
      if (i > 0) {
        await page.locator(`.rc-card[data-picture="${kinds[i]}"]`).click();
        await page.locator(`.rc-stage[data-showing="${kinds[i]}"]`).waitFor();
        await picture(page, shot, `6-share-${kinds[i]}`, 600);
      }
      if (saves) await save(page, name, kinds[i]);
    }
    if (mode === "short") {
      assert.equal(await page.getByRole("button", { name: /playlist/ }).count(), 0);
      await page.getByRole("button", { name: "Watch again" }).click();
      await ready(page, "welcome", noArt, 1);
    } else {
      await page.getByRole("button", { name: "Your ’26 playlist" }).click();
      await ready(page, "playlist");
      await until(async () => (await page.locator(".recap .rc-row").count()) > 40, "the playlist's songs");
      await picture(page, shot, "7-playlist");
      // Saving it as a playlist: the web player can't make playlists, so there is no button.
      assert.equal(await page.getByRole("button", { name: /Save/ }).count(), 0);
    }
  }

  /** A computer: the whole story, and its rules. */
  async function computer(browser, shot) {
    const name = "recap-computer";
    const w = await opened(browser, name, { viewport: { width: 1280, height: 800 }, colorScheme: "light" });
    const { page } = w;
    // Music playing as the story opens.
    await page.locator(".jump").click();
    await page.locator('.controls [aria-label="Pause"]').waitFor();
    await page.locator('.tab[data-section="home"]').click();
    await page.locator(".recap-card").waitFor();
    const plays = () => asked("/tv/plays").flatMap((r) => r.body.plays).length;
    const reports = asked("/Sessions/Playing", "POST").length;

    await walk(page, shot, name);
    // The snippets streamed the screens' songs; the first was never told as a play.
    for (const item of ["s0x0", "s0x2"]) assert.ok(asked(`/Audio/${item}/universal`).length > 0, `a snippet of ${item}`);
    assert.ok(asked("/Sessions/Playing", "POST").every((r) => r.body.ItemId === "s0x1"), "snippets are no plays");
    assert.ok(asked("/Sessions/Playing", "POST").length >= reports);
    assert.equal(plays(), 0);
    // Quiet screens give the music back.
    await page.locator('.mini [aria-label="Pause"]').waitFor({ state: "attached" });

    // Play takes the playlist to the app's player; the story stays.
    await page.locator(".recap").getByRole("button", { name: "Play", exact: true }).click();
    await page.getByText("Playing Your Top Songs 2026").waitFor();
    await until(() => asked("/Sessions/Playing", "POST").some((r) => r.body.ItemId === "s0x0"), "the playlist playing");
    await shot(page, "playing-the-playlist");
    await page.locator(".recap .rc-row").nth(3).click();
    await page.getByRole("button", { name: "Shuffle" }).click();
    await page.getByRole("button", { name: "Watch again" }).click();
    await ready(page, "welcome");

    // After real music was started from the story, screens stay quiet.
    await page.getByRole("button", { name: "Play my year" }).click();
    await ready(page, "artist");
    await settle(page, 800);
    assert.equal(await attribute(page, "data-sound"), "silent");
    await page.locator('.mini [aria-label="Pause"]').waitFor({ state: "attached" });
    // The sound button asks for the snippets again.
    await page.getByRole("button", { name: "Sound on" }).click();
    await page.getByText("Sound off").first().waitFor();
    await page.getByRole("button", { name: "Sound off" }).click();
    await until(async () => (await attribute(page, "data-sound")) === "playing", "the snippet again");
    await page.locator('.mini [aria-label="Play"]').waitFor({ state: "attached" });

    // Space pauses and goes on.
    await page.keyboard.press("Space");
    await page.locator(".recap.rc-paused").waitFor();
    const stopped = await progress(page);
    await page.waitForTimeout(900);
    assert.equal(await progress(page), stopped);
    await shot(page, "paused");
    await page.keyboard.press("Space");
    await until(async () => (await progress(page)) > stopped, "going on");

    // A hold pauses and hides the controls.
    await page.mouse.move(900, 130);
    await page.mouse.down();
    await page.locator(".recap.rc-bare").waitFor();
    const held = await progress(page);
    await page.waitForTimeout(700);
    assert.equal(await progress(page), held);
    await shot(page, "held");
    await page.mouse.up();
    assert.equal(await page.locator(".recap.rc-bare").count(), 0);
    await on(page, "artist");

    // Taps: the left third goes back, the rest forward.
    await page.mouse.click(1100, 130);
    await ready(page, "songs");
    await settle(page, 500);
    await page.mouse.click(200, 90);
    await ready(page, "artist");
    await settle(page, 500);
    await page.keyboard.press("ArrowRight");
    await ready(page, "songs");
    // A chosen song plays, and the screen stays.
    await page.locator(".recap .rc-row").first().click();
    await until(async () => (await page.locator('.recap .rc-row[aria-pressed="true"]').count()) === 1, "the chosen song");
    assert.ok(asked("/Audio/s2x1/universal").length > 0);
    // Chosen while the screen's pieces may still be arriving: the picture waits for them.
    await arrived(page);
    await shot(page, "chosen-song");
    await page.waitForTimeout(10500);
    await on(page, "songs");

    // Escape closes.
    await page.keyboard.press("Escape");
    assert.equal(await page.locator(".recap").count(), 0);
    await settle(page, 400);

    // A story not finished goes on where it was left.
    await page.evaluate(() => localStorage.removeItem("encore.recap"));
    await page.locator('.tab[data-section="library"]').click();
    await page.locator('.tab[data-section="home"]').click();
    await page.locator(".recap-card", { hasText: "Play your year" }).click();
    await page.getByRole("button", { name: "Play my year" }).click();
    await page.keyboard.press("ArrowRight");
    await ready(page, "songs");
    // The browser's own Back closes it and stays on Home.
    await page.goBack();
    await until(async () => (await page.locator(".recap").count()) === 0, "closed by Back");
    await page.getByRole("heading", { name: "Recently added" }).waitFor();
    await page.locator(".recap-card").click();
    await ready(page, "songs");
    await page.getByRole("button", { name: "Start over" }).waitFor();
    await arrived(page);
    await shot(page, "resumed");
    await page.getByRole("button", { name: "Start over" }).click();
    await ready(page, "welcome");

    // A timed screen moves on by itself.
    await page.getByRole("button", { name: "Play my year" }).click();
    await ready(page, "artist");
    await page.locator('.recap[data-page="songs"]').waitFor({ timeout: 12000 });

    // Play album.
    await page.keyboard.press("ArrowRight");
    await ready(page, "album");
    await page.getByRole("button", { name: "Play album" }).click();
    await page.getByText("Playing Low Tide").waitFor();
    await arrived(page);
    await shot(page, "playing-the-album");

    // A pull down closes.
    await page.mouse.move(640, 200);
    await page.mouse.down();
    await page.mouse.move(640, 300, { steps: 4 });
    await shot(page, "pulling-down");
    await page.mouse.move(640, 520, { steps: 4 });
    await page.mouse.up();
    await until(async () => (await page.locator(".recap").count()) === 0, "closed by a pull");
    await page.getByRole("heading", { name: "Recently added" }).waitFor();
    // The page below is as it was: its size, its history.
    assert.equal(await page.evaluate(() => document.documentElement.style.fontSize), "");
    await page.locator('.tab[data-section="library"]').click();
    await page.goBack();
    await page.getByRole("heading", { name: "Recently added" }).waitFor();
    await w.done();
  }

  /** Another look of the whole story. */
  async function look(browser, shot, name, options, extra = {}) {
    standIn.recap = extra.mode || "full";
    shownAs.noArt = !!extra.noArt;
    try {
      const w = await opened(browser, name, options, "web", extra.before);
      await walk(w.page, shot, name, extra);
      if (extra.check) await extra.check(w.page);
      await w.done();
    } finally {
      standIn.recap = "full";
      shownAs.noArt = false;
    }
  }

  /** A TV and its remote. */
  async function television(browser, shot, target, viewport, mode = "full") {
    standIn.recap = mode;
    const name = `recap-${target}${mode === "full" ? "" : "-" + mode}`;
    const before = () => {
      window.tizen = window.tizen || { tvinputdevice: { registerKey: () => {} }, application: { getCurrentApplication: () => ({ exit: () => {} }) } };
    };
    try {
      const w = await opened(browser, name, { viewport }, target, target === "tizen" ? before : null);
      const { page } = w;
      const back = target === "webos" ? KEYS.webosBack : KEYS.tizenBack;
      const has = (what) => until(async () => what.test(await focused(page)), `${what} focused`);
      await page.locator(".recap-card").waitFor();
      await press(page, "ArrowDown", /recap-card/);
      await settle(page, 600);
      await shot(page, "home-card");
      await page.keyboard.press("Enter");
      await ready(page, "welcome");
      await has(/Play my year/);
      await picture(page, shot, "1-welcome");
      const still = await page.locator(".recap.rc-still").count();
      assert.equal(still, 1, "a TV keeps still");
      await page.keyboard.press("Enter");
      await ready(page, "artist");
      await has(/Next/);
      await until(async () => (await attribute(page, "data-sound")) === "playing", "the artist's song");
      await picture(page, shot, "2-artist");
      // The remote's play key holds the story.
      await remote(page, KEYS.playPause);
      await page.locator(".recap.rc-paused").waitFor();
      await remote(page, KEYS.playPause);
      await page.keyboard.press("Enter");
      await ready(page, "songs");
      await has(/Next/);
      await picture(page, shot, "3-songs");
      await press(page, "ArrowUp", /rc-row/);
      await page.keyboard.press("Enter");
      await until(async () => (await page.locator('.recap .rc-row[aria-pressed="true"]').count()) === 1, "the chosen song");
      await shot(page, "3-songs-chosen");
      await press(page, "ArrowDown", /Next/);
      await page.keyboard.press("Enter");
      await ready(page, "album");
      await has(/Play album/);
      await picture(page, shot, "4-album");
      await page.keyboard.press("ArrowRight");
      await has(/Next/);
      await page.keyboard.press("Enter");
      await ready(page, "minutes");
      await has(/Next/);
      await picture(page, shot, "5-minutes");
      await page.keyboard.press("Enter");
      await ready(page, "share");
      await has(/playlist/);
      // A TV has nowhere to send or save a picture.
      assert.equal(await page.getByRole("button", { name: /^(Share|Save)$/ }).count(), 0);
      await picture(page, shot, "6-share");
      await press(page, "ArrowUp", /rc-card/);
      await page.keyboard.press("ArrowRight");
      await page.locator('.rc-stage[data-showing="songs"]').waitFor();
      await picture(page, shot, "6-share-songs", 500);
      await page.keyboard.press("ArrowRight");
      await page.locator('.rc-stage[data-showing="album"]').waitFor();
      await shot(page, "6-share-album");
      await page.keyboard.press("ArrowRight");
      await page.locator('.rc-stage[data-showing="minutes"]').waitFor();
      await shot(page, "6-share-minutes");
      await press(page, "ArrowDown", /playlist/);
      await page.keyboard.press("Enter");
      await ready(page, "playlist");
      await has(/rc-part.*Play/);
      await until(async () => (await page.locator(".recap .rc-row").count()) > 40, "the playlist's songs");
      await picture(page, shot, "7-playlist");
      await press(page, "ArrowRight", /rc-row/);
      for (let i = 0; i < 12; i++) await page.keyboard.press("ArrowDown");
      assert.match(await focused(page), /rc-row/);
      assert.ok(await page.evaluate(() => {
        const box = document.activeElement.getBoundingClientRect();
        return box.top >= 0 && box.bottom <= window.innerHeight;
      }), "the focused song is on screen");
      await shot(page, "7-playlist-down");
      // Holding OK on a recap's song asks for nothing odd.
      await holdOk(page);
      await page.getByText("Playing Your Top Songs 2026").waitFor();
      // Back closes the story, onto its card.
      await remote(page, back);
      await until(async () => (await page.locator(".recap").count()) === 0, "closed");
      await has(/recap-card.*Play it again/);
      await shot(page, "home-card-after");
      await w.done();
    } finally {
      standIn.recap = "full";
    }
  }

  /** No recap to show: no card, and the mixes as ever. */
  async function absent(browser, shot) {
    for (const mode of ["none", "private", "old"]) {
      standIn.recap = mode;
      const w = await opened(browser, `recap-${mode}`, { viewport: { width: 1280, height: 800 } });
      await w.page.getByRole("heading", { name: "Made for you" }).waitFor();
      await until(() => asked("/tv/recap").length > 0, "the recap asked for");
      await settle(w.page, 700);
      assert.equal(await w.page.locator(".recap-card").count(), 0, mode);
      await shot(w.page, `no-card-${mode}`);
      await w.page.locator('.tab[data-section="settings"]').click();
      // An older server, or a recap kept back, says nothing odd about the connection.
      await w.page.locator('[data-setting="companion"]', { hasText: "Connected to" }).waitFor();
      await w.done();
      asked("/tv/recap").forEach((r) => (r.path = "/seen"));
    }
    standIn.recap = "full";
    // Disconnecting takes the card away.
    const w = await opened(browser, "recap-disconnect", { viewport: { width: 1280, height: 800 } });
    await w.page.locator(".recap-card").waitFor();
    await w.page.locator('.tab[data-section="settings"]').click();
    await w.page.locator('[data-setting="companion"]').click();
    await w.page.locator('[data-setting="companion"]').click();
    await w.page.locator('[data-setting="companion"] .value', { hasText: "Connect" }).waitFor();
    await w.page.locator('.tab[data-section="home"]').click();
    await w.page.getByRole("heading", { name: "Recently added" }).waitFor();
    await settle(w.page, 500);
    assert.equal(await w.page.locator(".recap-card").count(), 0);
    await w.done();
  }

  /** Swipes with a finger on a phone: across the share pictures, and down to close. */
  async function swipes(page) {
    await page.getByRole("button", { name: "Watch again" }).click();
    await ready(page, "welcome");
    await page.getByRole("button", { name: "Play my year" }).click();
    await ready(page, "artist");
    for (const kind of ["songs", "album", "minutes", "share"]) {
      await page.keyboard.press("ArrowRight");
      await on(page, kind);
    }
    const stage = await page.locator(".rc-stage").boundingBox();
    const middle = stage.y + stage.height / 2;
    const swipe = async (from, to) => {
      await page.mouse.move(from[0], from[1]);
      await page.mouse.down();
      await page.mouse.move(to[0], to[1], { steps: 6 });
      await page.mouse.up();
    };
    const first = await page.locator(".rc-stage").getAttribute("data-showing");
    await swipe([300, middle], [80, middle]);
    await until(async () => (await page.locator(".rc-stage").getAttribute("data-showing")) !== first, "the next picture");
    await swipe([80, middle], [300, middle]);
    await until(async () => (await page.locator(".rc-stage").getAttribute("data-showing")) === first, "the first picture");
    await swipe([195, 120], [195, 600]);
    await until(async () => (await page.locator(".recap").count()) === 0, "closed by a swipe down");
  }

  /** A browser that can share: the picture goes to the system's sheet. */
  const sharer = () => {
    window.__shared = [];
    navigator.canShare = (data) => !!(data && data.files && data.files.length === 1);
    navigator.share = (data) => {
      window.__shared.push({ name: data.files[0].name, type: data.files[0].type, size: data.files[0].size });
      return Promise.resolve();
    };
  };
  const shares = async (page) => {
    await page.getByRole("button", { name: "Watch again" }).click();
    await ready(page, "welcome");
    for (const kind of ["artist", "songs", "album", "minutes", "share"]) {
      await page.keyboard.press("ArrowRight");
      await on(page, kind);
    }
    await page.getByRole("button", { name: "Share", exact: true }).click();
    await until(() => page.evaluate(() => window.__shared.length === 1), "the picture shared");
    const sent = await page.evaluate(() => window.__shared[0]);
    assert.equal(sent.type, "image/png");
    assert.match(sent.name, /^Encore 2026 \w+\.png$/);
    assert.ok(sent.size > 10000, `${sent.size} bytes`);
  };

  const phone = { viewport: { width: 390, height: 844 }, hasTouch: true, isMobile: true };
  return [
    ["recap-computer", (s) => computer(chrome, s)],
    ["recap-phone", (s) => look(chrome, s, "recap-phone", phone, { check: swipes })],
    ["recap-phone-share", (s) => look(chrome, s, "recap-phone-share", phone, { before: sharer, check: shares, saves: false })],
    ["recap-small-phone", (s) => look(chrome, s, "recap-small-phone", { viewport: { width: 360, height: 640 } }, { saves: false })],
    ["recap-tablet", (s) => look(chrome, s, "recap-tablet", { viewport: { width: 768, height: 1024 } }, { saves: false })],
    ["recap-wide", (s) => look(chrome, s, "recap-wide", { viewport: { width: 1920, height: 960 } }, { saves: false })],
    ["recap-landscape-phone", (s) => look(chrome, s, "recap-landscape-phone", { viewport: { width: 844, height: 390 } }, { saves: false })],
    ["recap-long-phone", (s) => look(chrome, s, "recap-long-phone", { viewport: { width: 390, height: 844 } }, { mode: "long" })],
    ["recap-long-computer", (s) => look(chrome, s, "recap-long-computer", { viewport: { width: 1366, height: 700 } }, { mode: "long", saves: false })],
    ["recap-short", (s) => look(chrome, s, "recap-short", { viewport: { width: 1100, height: 720 } }, { mode: "short", saves: false })],
    ["recap-no-art", (s) => look(chrome, s, "recap-no-art", { viewport: { width: 390, height: 844 } }, { noArt: true })],
    [
      "recap-still",
      (s) =>
        look(chrome, s, "recap-still", { viewport: { width: 1280, height: 800 }, reducedMotion: "reduce" }, {
          saves: false,
          check: async (page) => assert.equal(await page.locator(".recap.rc-still").count(), 1),
        }),
    ],
    ["recap-firefox", (s) => look(fox, s, "recap-firefox", { viewport: { width: 1000, height: 700 } })],
    ["recap-webos", (s) => television(chrome, s, "webos", { width: 1920, height: 1080 })],
    ["recap-tizen", (s) => television(chrome, s, "tizen", { width: 1280, height: 720 })],
    ["recap-webos-long", (s) => television(chrome, s, "webos", { width: 1920, height: 1080 }, "long")],
    ["recap-absent", (s) => absent(chrome, s)],
  ];
}
