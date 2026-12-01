// The browser tests: the built players against stand-in servers, in headless Chromium and
// Firefox. Pictures go to dist/shots.
//
//   node e2e/run.mjs
import assert from "node:assert/strict";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium, firefox } from "playwright";
import { arrived, focused, holdOk, KEYS, messageClear, press, remote, shots, until, watched } from "./lib.mjs";
import { recapScenarios } from "./recap.mjs";
import { companion, files, LONG_NAME, mediaServer } from "./standin.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const out = join(here, "..", "dist", "shots");
const APP = "http://127.0.0.1:8100";
const JELLYFIN = "http://127.0.0.1:8101";
const EMBY = "http://127.0.0.1:8102";
const COMPANION = "http://127.0.0.1:8103";
const allowed = [APP, JELLYFIN, EMBY, COMPANION];

const log = [];
const servers = await Promise.all([files(8100), mediaServer("jellyfin", 8101, log), mediaServer("emby", 8102, log), companion(8103, log)]);
const asked = (path, method) => log.filter((r) => r.path && r.path.includes(path) && (!method || r.method === method));

const session = {
  kind: "jellyfin", address: JELLYFIN, id: "fakeserver1", name: "Home server", token: "jellyfin-stand-in-token", userId: "u1", userName: "Sam",
};
const signedIn = (context) =>
  context.addInitScript((s) => {
    if (!sessionStorage.getItem("seeded")) {
      localStorage.setItem("encore.session", JSON.stringify(s));
      sessionStorage.setItem("seeded", "1");
    }
  }, session);

const kept = (page) => page.evaluate(() => JSON.stringify(Object.entries(localStorage)));
const time = (page) => page.locator(".times .at").textContent();
const playing = (page) => until(async () => (await time(page)) !== "0:00", "the music playing");
const oneLine = async (page, what) => {
  const lines = await page.evaluate(() => new Set(Array.from(document.querySelectorAll(".extras .chip"), (e) => Math.round(e.getBoundingClientRect().top))).size);
  assert.equal(lines, 1, `${what}: the four buttons under the player on one line`);
};

async function computer(browser, shot) {
  const w = await watched(browser, { name: "computer", allowed, viewport: { width: 1280, height: 800 }, colorScheme: "light" });
  const { page } = w;
  await page.goto(`${APP}/web/`);
  await page.getByPlaceholder("Jellyfin or Emby address").waitFor();
  await shot(page, "sign-in");
  await page.keyboard.type("not a server");
  await page.keyboard.press("Enter");
  await page.getByText("That isn't a server address.").waitFor();
  await page.getByPlaceholder("Jellyfin or Emby address").fill("127.0.0.1:8101");
  await page.keyboard.press("Enter");
  await page.getByText("482917").waitFor();
  await shot(page, "quick-connect");

  await page.getByRole("heading", { name: "Recently added" }).waitFor({ timeout: 20000 });
  await page.getByText("Jump back in").waitFor();
  await shot(page, "home");

  await page.locator('.tab[data-section="library"]').click();
  await page.locator(".tile").first().waitFor();
  assert.equal(await page.locator(".tile").count(), 14);
  await shot(page, "library");
  // Playlists mix their albums' covers: many and two in quarters, one album whole.
  await page.getByRole("tab", { name: "Playlists" }).click();
  await until(async () => (await page.locator(".tile-playlist .mosaic").count()) === 2, "the playlists' mixed covers");
  await until(async () => (await page.locator(".tile-playlist .cover img").count()) === 9, "their pictures");
  await shot(page, "playlists");
  await page.getByRole("tab", { name: "Songs" }).click();
  await page.locator(".song").first().waitFor();
  assert.ok((await page.locator(".song").count()) >= 96);
  // Near the end, the rest comes by itself.
  await page.locator(".library").evaluate((el) => (el.scrollTop = el.scrollHeight));
  await until(async () => (await page.locator(".song").count()) === 140, "all the songs");
  // A server's text stays text.
  assert.ok((await page.getByText("<img src=x onerror=window.__broken=1>").count()) > 0);
  assert.equal(await page.evaluate(() => window.__broken), undefined);

  await page.getByRole("tab", { name: "Albums" }).click();
  await page.getByRole("button", { name: /Low Tide/ }).click();
  await page.getByRole("heading", { name: "Low Tide" }).waitFor();
  await page.locator(".song").first().waitFor();
  await shot(page, "album");
  // The browser's own Back.
  await page.goBack();
  await page.getByRole("heading", { name: "Library" }).waitFor();
  await page.goForward();
  await page.getByRole("button", { name: /Low Tide/ }).click();

  await page.locator(".actions").getByRole("button", { name: "Play", exact: true }).click();
  await playing(page);
  await page.locator(".lyrics .line.now").waitFor();
  await shot(page, "now-playing");
  await until(() => asked("/Sessions/Playing", "POST").length > 0, "the server told what plays");
  const stream = asked("/Audio/s0x0/universal")[0];
  assert.equal(stream.query.apikey, session.token);
  assert.match(stream.query.container, /mp3/);

  // Seek with the bar, pause and play.
  const bar = page.locator(".scrub");
  const box = await bar.boundingBox();
  await bar.click({ position: { x: box.width / 2, y: box.height / 2 } });
  await until(async () => /^0:1[4-9]/.test(await time(page)), "the middle of the song");
  await page.locator(".controls .play").click();
  // The last tick can still be on its way to the screen when the click returns.
  await page.waitForTimeout(400);
  const stopped = await time(page);
  await page.waitForTimeout(1300);
  assert.equal(await time(page), stopped);
  await page.keyboard.press("Tab");
  await page.locator(".controls .play").click();

  // The queue: modes, move, remove.
  await page.locator(".show-queue").click();
  await page.locator(".panel .row").first().waitFor();
  assert.equal(await page.locator(".panel .row").count(), 10);
  const titles = () => page.locator(".panel .row .title").allTextContents();
  const before = await titles();
  await page.locator(".controls .mode").click();
  await page.locator('.mode[data-mode="shuffle"]').waitFor();
  await shot(page, "queue-shuffle");
  await page.locator(".controls .mode").click();
  await page.locator('.mode[data-mode="smart"] .icon-auto_awesome').waitFor();
  await until(async () => (await page.locator(".panel .row", { hasText: "Suggested" }).count()) > 0, "Smart shuffle's suggestions");
  await shot(page, "queue-smart-shuffle");
  await page.locator(".controls .mode").click();
  await page.locator('.mode[data-mode="one"]').waitFor();
  assert.deepEqual(await titles(), before);
  await page.locator(".panel .row").nth(2).getByRole("button", { name: "Move up" }).click();
  assert.equal((await titles())[1], before[2]);
  await page.locator(".panel .row").nth(1).getByRole("button", { name: "Remove from queue" }).click();
  assert.equal(await page.locator(".panel .row").count(), 9);
  await page.locator(".controls .mode").click();
  await until(async () => (await page.locator(".panel .row", { hasText: "Autoplay" }).count()) > 0, "Autoplay's picks");
  await shot(page, "queue-autoplay");
  await page.locator(".controls .mode").click();

  await page.locator(".controls .heart").click();
  await until(() => asked("/UserFavoriteItems/s0x0", "POST").length === 1, "the favourite");
  await page.locator(".controls .next").click();
  await until(async () => (await page.locator(".np-left .title").textContent()) !== before[0], "the next song");

  // Search, a song's menu and a playlist.
  await page.locator('.tab[data-section="search"]').click();
  await page.keyboard.type("lantern");
  await page.getByRole("heading", { name: "Songs" }).waitFor();
  // Typed with the keyboard: the ring goes round the whole box, not the field inside it.
  const rings = await page.evaluate(() => ["field", "ring"].map((part) => getComputedStyle(document.querySelector(`.searchbar .${part}`)).boxShadow !== "none"));
  assert.deepEqual(rings, [false, true], "the search box's focus ring");
  await shot(page, "search");
  await page.locator(".row .more").first().click();
  await shot(page, "song-menu");
  await page.getByRole("button", { name: "Play next" }).click();
  await page.getByText("Plays next").waitFor();
  await page.locator(".row .more").first().click();
  await page.getByRole("button", { name: "Add to playlist" }).click();
  await page.getByRole("button", { name: "Long Drive" }).click();
  await page.getByText("Added to Long Drive").waitFor();
  assert.ok(asked("/Playlists/pl1/Items", "POST")[0].query.ids);
  await page.locator(".row .more").first().click();
  await page.keyboard.press("Escape");
  assert.equal(await page.locator(".menu").count(), 0);
  await shot(page, "mini-player");

  // The companion.
  await page.locator('.tab[data-section="settings"]').click();
  await shot(page, "settings");
  await page.locator('[data-setting="companion"]').click();
  // Served under /web/, the page suggests the address it came from.
  assert.equal(await page.getByLabel("Encore server address").inputValue(), APP);
  await page.getByLabel("Encore server address").fill("127.0.0.1:8103");
  await page.getByRole("button", { name: "Find the server" }).click();
  await page.getByText("Connecting sends it your music server sign-in once").waitFor();
  assert.equal(asked("/auth/exchange").length, 0, "nothing is sent before the second press");
  await shot(page, "companion-found");
  await page.getByRole("button", { name: "Connect", exact: true }).click();
  await until(() => asked("/auth/exchange").length === 1, "signing in to the companion");
  const sent = asked("/auth/exchange")[0].body;
  assert.equal(sent.platform, "web");
  assert.equal(sent.media_token, session.token);
  await page.locator('[data-setting="companion"] .value', { hasText: "On" }).waitFor();

  // A whole song reaches the history.
  await page.locator('.tab[data-section="home"]').click();
  await page.getByRole("heading", { name: "Made for you" }).waitFor();
  await shot(page, "home-mixes");
  await page.getByRole("button", { name: /Daily mix 1/ }).click();
  await page.locator(".actions").getByRole("button", { name: "Play", exact: true }).click();
  await playing(page);
  await page.waitForTimeout(1500);
  const again = await page.locator(".scrub").boundingBox();
  await page.locator(".scrub").click({ position: { x: again.width * 0.93, y: again.height / 2 } });
  await until(() => asked("/tv/plays").some((r) => r.body.plays.some((p) => p.endReason === "finished")), "the finished play", 20000);
  const play = asked("/tv/plays").flatMap((r) => r.body.plays).find((p) => p.endReason === "finished");
  assert.equal(play.itemId, "s0x0");
  assert.equal(play.startedFrom, "mix");
  assert.equal(play.chosenBy, "app");
  assert.ok(play.listenedMs >= 1000 && play.listenedMs < 20000, `listened ${play.listenedMs}`);

  // Sleep mode.
  await page.locator(".sleep-button").click();
  await page.locator(".sleep-words .now").waitFor();
  await page.getByRole("button", { name: /Sleep timer: off/ }).click();
  await page.getByRole("button", { name: /Sleep timer: 1[45]:/ }).waitFor();
  await shot(page, "sleep");
  await page.waitForTimeout(6800);
  await shot(page, "sleep-dim");
  await page.keyboard.press("Escape");
  assert.equal(await page.locator(".sleep").count(), 0);

  // The queue comes back after the page is opened again, paused.
  const song = await page.locator(".np-left .title").textContent();
  await page.reload();
  await page.locator(".mini .title", { hasText: song }).waitFor();
  assert.equal(await page.locator('.mini [aria-label="Play"]').count(), 1);
  await shot(page, "reopened");

  assert.ok(!(await kept(page)).includes("stand-in-pass"));
  await page.locator('.tab[data-section="settings"]').click();
  await page.locator('[data-setting="signout"]').click();
  await page.locator('[data-setting="signout"]').click();
  await page.getByPlaceholder("Jellyfin or Emby address").waitFor();
  await until(() => asked("/Sessions/Logout").length === 1, "signing out on the server");
  assert.ok(asked("/devices/dev1", "DELETE").length === 1);
  const left = await kept(page);
  assert.ok(!left.includes("stand-in-token") && !left.includes("refresh"), left);
  await w.done();
}

async function emby(browser, shot) {
  const w = await watched(browser, { name: "emby", allowed, viewport: { width: 1100, height: 720 }, colorScheme: "dark" });
  const { page } = w;
  await page.goto(`${APP}/web/`);
  await page.getByPlaceholder("Jellyfin or Emby address").fill("127.0.0.1:8102");
  await page.keyboard.press("Enter");
  await page.getByPlaceholder("User name").fill("sam");
  await page.getByPlaceholder("Password").fill("wrong");
  await page.keyboard.press("Enter");
  await page.getByText("didn't accept that name and password").waitFor();
  assert.equal(await page.getByPlaceholder("Password").inputValue(), "");
  await shot(page, "emby-password");
  await page.getByPlaceholder("Password").fill("stand-in-pass");
  await page.keyboard.press("Enter");
  await page.getByRole("heading", { name: "Recently added" }).waitFor();
  assert.ok(!(await kept(page)).includes("stand-in-pass"));
  await page.locator(".jump").click();
  await playing(page);
  await page.locator(".lyrics .line.now").waitFor();
  await shot(page, "emby-playing-dark");
  await page.locator(".controls .heart").click();
  await until(() => asked("/Users/u1/FavoriteItems/s0x1").length === 1, "Emby's favourite");
  await page.locator('.tab[data-section="home"]').click();
  await page.getByRole("heading", { name: "Recently added" }).waitFor();
  await shot(page, "home-dark");
  await w.done();
}

async function narrow(browser, shot, name, viewport) {
  const w = await watched(browser, { name, allowed, viewport, hasTouch: true, isMobile: name === "phone", colorScheme: "dark" });
  await signedIn(w.page.context());
  const { page } = w;
  await page.goto(`${APP}/web/`);
  await page.getByRole("heading", { name: "Recently added" }).waitFor();
  await shot(page, `${name}-home`);
  await page.locator('.tab[data-section="library"]').click();
  await page.getByRole("button", { name: /Low Tide/ }).click();
  await page.locator(".song").first().click();
  await playing(page);
  await shot(page, `${name}-playing`);
  await oneLine(page, name);
  await page.locator(".show-queue").click();
  await page.locator('.tab[data-section="search"]').click();
  await page.getByLabel("Search your music").fill("harbor");
  await page.locator(".song").first().waitFor();
  await shot(page, `${name}-search`);
  await page.locator(".row .more").first().click();
  await shot(page, `${name}-menu`);
  await page.getByRole("button", { name: "Close" }).click();
  // Nothing is wider than the screen.
  const wide = await page.evaluate(() => document.querySelector(".page").scrollWidth - document.querySelector(".page").clientWidth);
  assert.ok(wide <= 1, `${wide} px too wide`);
  await w.done();
}

async function television(browser, shot, target, viewport) {
  const w = await watched(browser, { name: target, allowed, viewport });
  const { page } = w;
  // Stand-ins for what each TV gives its apps.
  await page.context().addInitScript((target) => {
    window.__tv = { keys: [], left: 0 };
    if (target === "webos") window.webOSSystem = { platformBack: () => window.__tv.left++ };
    else {
      window.tizen = {
        tvinputdevice: { registerKey: (name) => window.__tv.keys.push(name) },
        application: { getCurrentApplication: () => ({ exit: () => window.__tv.left++ }) },
      };
      window.webapis = { appcommon: { AppCommonScreenSaverState: { SCREEN_SAVER_ON: 1, SCREEN_SAVER_OFF: 0 }, setScreenSaver: (s) => (window.__tv.saver = s) } };
    }
  }, target);
  // Only a Samsung TV has its own library.
  await page.route("**/$WEBAPIS/**", (route) => route.fulfill({ body: "", contentType: "text/javascript" }));
  const back = target === "webos" ? KEYS.webosBack : KEYS.tizenBack;
  const has = (what) => until(async () => what.test(await focused(page)), `${what} focused`);

  await page.goto(`${APP}/${target}/`);
  await has(/Jellyfin or Emby address/);
  await shot(page, `${target}-sign-in`);
  await page.keyboard.type("127.0.0.1:8101");
  await page.keyboard.press("Enter");
  await page.getByText("482917").waitFor();
  await has(/use-password/);
  await shot(page, `${target}-quick-connect`);
  await page.getByRole("heading", { name: "Recently added" }).waitFor({ timeout: 20000 });
  await has(/jump/);
  await shot(page, `${target}-home`);

  // Down to a shelf, along it, into an album and back to where the focus was.
  await page.keyboard.press("ArrowDown");
  await has(/tile-album/);
  await page.keyboard.press("ArrowRight");
  await page.keyboard.press("ArrowRight");
  const chosen = await focused(page);
  await shot(page, `${target}-home-shelf`);
  await holdOk(page);
  await page.locator(".menu").waitFor();
  await shot(page, `${target}-album-menu`);
  await page.keyboard.press("ArrowDown");
  await has(/Shuffle/);
  await remote(page, back);
  assert.equal(await page.locator(".menu").count(), 0);
  assert.equal(await focused(page), chosen);
  await page.keyboard.press("Enter");
  await has(/first.*Play/);
  await shot(page, `${target}-album`);
  await remote(page, back);
  await until(async () => (await focused(page)) === chosen, "the same tile after Back");

  // The menu on the left.
  await press(page, "ArrowLeft", /tab-/);
  await press(page, "ArrowUp", /tab-home/);
  await page.keyboard.press("ArrowDown");
  await page.keyboard.press("Enter");
  await page.locator(".library .tile").first().waitFor();
  await has(/chip on.*Albums/);
  await page.keyboard.press("ArrowDown");
  await has(/tile/);
  for (let i = 0; i < 8; i++) await page.keyboard.press("ArrowDown");
  assert.match(await focused(page), /tile|Show more/);
  assert.ok(await page.evaluate(() => {
    const box = document.activeElement.getBoundingClientRect();
    return box.top >= 0 && box.bottom <= window.innerHeight;
  }), "the focused tile is on screen");
  await shot(page, `${target}-library`);
  await press(page, "ArrowUp", /chip/);
  await page.keyboard.press("ArrowDown");
  await page.keyboard.press("Enter");
  await has(/first.*Play/);
  await page.keyboard.press("Enter");
  await has(/round play/);
  await playing(page);
  await page.locator(".lyrics .line.now").waitFor();
  await shot(page, `${target}-now-playing`);

  // The remote's media keys.
  await remote(page, KEYS.playPause);
  await page.locator('.controls [aria-label="Play"]').waitFor();
  await remote(page, KEYS.play);
  await page.locator('.controls [aria-label="Pause"]').waitFor();
  const first = await page.locator(".np-left .title").textContent();
  await remote(page, KEYS.next);
  await until(async () => (await page.locator(".np-left .title").textContent()) !== first, "the next song");
  if (target === "tizen") {
    assert.ok((await page.evaluate(() => window.__tv.keys)).includes("MediaPlayPause"));
    await until(() => page.evaluate(() => window.__tv.saver === 0), "the screen saver held back");
  }
  // The bar takes Left and Right.
  await press(page, "ArrowUp", /scrub/);
  await page.keyboard.press("ArrowRight");
  await until(async () => (await time(page)) >= "0:10", "ten seconds on");
  assert.match(await focused(page), /scrub/);
  await page.keyboard.press("ArrowDown");
  await press(page, "ArrowRight", /heart/);
  await press(page, "ArrowDown", /chip/);
  await press(page, "ArrowLeft", /show-lyrics/);
  await page.keyboard.press("ArrowRight");
  await page.keyboard.press("Enter");
  await page.locator(".panel .row").first().waitFor();
  await press(page, "ArrowRight", /song/);
  await page.keyboard.press("ArrowDown");
  await page.keyboard.press("ArrowDown");
  await shot(page, `${target}-queue`);
  await holdOk(page);
  await page.getByRole("button", { name: "Remove from queue" }).waitFor();
  await shot(page, `${target}-queue-menu`);
  await remote(page, back);

  // Sleep mode.
  await press(page, "ArrowLeft", /chip/);
  await press(page, "ArrowRight", /more-button/);
  await page.keyboard.press("ArrowLeft");
  await has(/sleep-button/);
  await page.keyboard.press("Enter");
  await page.locator(".sleep-words .now").waitFor();
  await page.keyboard.press("ArrowRight");
  await shot(page, `${target}-sleep`);
  await remote(page, back);
  assert.equal(await page.locator(".sleep").count(), 0);

  // Search with the TV's keyboard, and Settings.
  await press(page, "ArrowLeft", /tab-/);
  await press(page, "ArrowUp", /tab-home/);
  await press(page, "ArrowDown", /tab-search/);
  await page.keyboard.press("Enter");
  await has(/Search your music/);
  await page.keyboard.type("harbor");
  await page.locator(".search .song").first().waitFor();
  await press(page, "ArrowDown", /tile|song/);
  await shot(page, `${target}-search`);
  await press(page, "ArrowLeft", /tab-/);
  await press(page, "ArrowDown", /tab-settings/);
  await page.keyboard.press("Enter");
  await has(/When Encore opens/);
  await press(page, "ArrowDown", /Listening history/);
  await shot(page, `${target}-settings`);
  await page.keyboard.press("Enter");
  await has(/Encore server address/);
  await page.keyboard.press("Control+A");
  await page.keyboard.type("127.0.0.1:8103");
  await page.keyboard.press("Enter");
  await has(/connect-yes/);
  await shot(page, `${target}-companion`);
  const exchanges = asked("/auth/exchange").length;
  await page.keyboard.press("Enter");
  await until(() => asked("/auth/exchange").length === exchanges + 1, "the sign-in sent");
  assert.equal(asked("/auth/exchange").at(-1).body.platform, target);
  await has(/Listening history/);

  // Back goes Home, and from Home leaves the app.
  await remote(page, back);
  await page.getByRole("heading", { name: "Made for you" }).waitFor();
  await shot(page, `${target}-home-mixes`);
  assert.equal(await page.evaluate(() => window.__tv.left), 0);
  await remote(page, back);
  if (target === "tizen") {
    await page.getByText("Press Back again").waitFor();
    assert.equal(await page.evaluate(() => window.__tv.left), 0);
    await remote(page, back);
  }
  assert.equal(await page.evaluate(() => window.__tv.left), 1);
  // Out of sight, a TV app pauses; back again, it goes on.
  await page.evaluate(() => {
    Object.defineProperty(document, "hidden", { configurable: true, get: () => true });
    document.dispatchEvent(new Event("visibilitychange"));
  });
  await press(page, "ArrowLeft", /tab-/);
  await press(page, "ArrowDown", /tab-playing/);
  await page.keyboard.press("Enter");
  await page.locator('.controls [aria-label="Play"]').waitFor();
  await page.evaluate(() => {
    Object.defineProperty(document, "hidden", { configurable: true, get: () => false });
    document.dispatchEvent(new Event("visibilitychange"));
  });
  await page.locator('.controls [aria-label="Pause"]').waitFor();
  await w.done();
}

/** The short messages and the queue, in one look: each mode's message, over the queue and
 *  then over Home. */
async function messages(browser, shot, name, options, target = "web") {
  const w = await watched(browser, { name, allowed, ...options });
  const { page } = w;
  await signedIn(page.context());
  await page.route("**/$WEBAPIS/**", (route) => route.fulfill({ body: "", contentType: "text/javascript" }));
  await page.goto(`${APP}/${target}/`);
  await page.getByRole("heading", { name: "Recently added" }).waitFor({ timeout: 20000 });
  await page.locator('.tab[data-section="library"]').click();
  await page.getByRole("button", { name: /Low Tide/ }).click();
  await page.locator(".actions .first").click();
  await page.locator('.tab[data-section="playing"]').click();
  await playing(page);
  await page.locator(".show-queue").click();
  await page.locator(".panel .row").first().waitFor();
  await oneLine(page, name);
  // The queue's names keep room to be read.
  const room = await page.evaluate(() => Math.min(...Array.from(document.querySelectorAll(".panel .row .title"), (e) => e.clientWidth)));
  assert.ok(room >= 80, `a name in the queue has ${room} px`);
  const said = [
    ["shuffle", "Shuffle"],
    ["smart", "Smart shuffle: shuffled, with suggestions"],
    ["one", "Repeating this song"],
    ["autoplay", "Autoplay: similar songs and ones you like"],
    ["off", "Playing in order"],
  ];
  for (const [mode, words] of said) {
    await page.locator(".controls .mode").click();
    await page.locator(`.mode[data-mode="${mode}"]`).waitFor();
    await page.locator(".toast", { hasText: words }).waitFor();
    await messageClear(page, `${name}, ${mode}`);
    if (mode === "smart" || mode === "autoplay") await shot(page, mode);
  }
  await page.locator('.tab[data-section="home"]').click();
  await page.getByRole("heading", { name: "Recently added" }).waitFor();
  await shot(page, "home");
  await w.done();
}

/** A phone on its side: all of Now Playing is on the screen at once, the cover whole, with
 *  several songs of the queue beside it. */
async function sideways(browser, shot, name, viewport) {
  const w = await watched(browser, { name, allowed, viewport, hasTouch: true, isMobile: true });
  const { page } = w;
  await signedIn(page.context());
  await page.goto(`${APP}/web/`);
  await page.getByRole("heading", { name: "Recently added" }).waitFor({ timeout: 20000 });
  await page.locator('.tab[data-section="library"]').click();
  await page.getByRole("button", { name: /Low Tide/ }).click();
  await page.locator(".actions .first").click();
  await page.locator('.tab[data-section="home"]').click();
  await page.getByRole("heading", { name: "Recently added" }).waitFor();
  await shot(page, "home");
  await page.locator('.tab[data-section="playing"]').click();
  await playing(page);
  await page.locator(".lyrics .line.now").waitFor();

  const fitting = () =>
    page.evaluate(() => {
      const found = [];
      const box = (selector) => document.querySelector(selector).getBoundingClientRect();
      const shown = document.querySelector(".main .page");
      if (shown.scrollHeight > shown.clientHeight + 1) found.push(`the page is ${shown.scrollHeight - shown.clientHeight} px too tall`);
      if (shown.scrollWidth > shown.clientWidth + 1) found.push(`the page is ${shown.scrollWidth - shown.clientWidth} px too wide`);
      const parts = ".np-left .big, .np-left .title, .np-left .sub, .scrub, .times, .controls button, .np-left .volume, .extras .chip, .np-right, .tab";
      for (const el of document.querySelectorAll(parts)) {
        const r = el.getBoundingClientRect();
        if (!r.width) continue;
        if (r.left < -0.5 || r.top < -0.5 || r.right > window.innerWidth + 0.5 || r.bottom > window.innerHeight + 0.5) found.push(`off the screen: ${el.className}`);
      }
      const art = box(".np-left .big");
      if (Math.abs(art.width - art.height) > 1) found.push("the cover isn't square");
      if (art.width < 90) found.push(`the cover is only ${art.width} px`);
      for (const beside of [".np-left .title", ".np-left .sub"]) {
        if (box(beside).left < art.right) found.push(`${beside} is under the cover`);
      }
      if (box(".scrub").top < art.bottom - 0.5) found.push("the bar is over the cover");
      // Nothing of the left side sticks out of it.
      const left = box(".np-left");
      for (const el of document.querySelectorAll(".controls button, .extras .chip")) {
        const r = el.getBoundingClientRect();
        if (r.left < left.left - 0.5 || r.right > left.right + 0.5) found.push(`wider than its side: ${el.className}`);
      }
      return found;
    });
  assert.deepEqual(await fitting(), [], `${name}, the words`);
  await oneLine(page, name);
  await shot(page, "words");

  await page.locator(".show-queue").click();
  await page.locator(".panel .row").first().waitFor();
  assert.deepEqual(await fitting(), [], `${name}, the queue`);
  const queue = await page.evaluate(() => {
    const view = document.querySelector(".panel").getBoundingClientRect();
    const rows = Array.from(document.querySelectorAll(".panel .row"));
    return {
      whole: rows.filter((r) => r.getBoundingClientRect().top >= view.top - 1 && r.getBoundingClientRect().bottom <= view.bottom + 1).length,
      room: Math.min(...rows.map((r) => r.querySelector(".title").clientWidth)),
    };
  });
  assert.ok(queue.whole >= 4, `${queue.whole} whole songs of the queue in sight`);
  assert.ok(queue.room >= 80, `a name in the queue has ${queue.room} px`);
  await shot(page, "queue");

  // Sleep mode: the words, the song's name and the buttons keep apart.
  await page.locator(".sleep-button").click();
  await page.locator(".sleep-words .now").waitFor();
  await arrived(page);
  const apart = await page.evaluate(() => {
    const box = (selector) => document.querySelector(selector).getBoundingClientRect();
    const words = box(".sleep-words");
    const song = box(".sleep .song-name");
    const buttons = Array.from(document.querySelectorAll(".sleep-bar > button"), (b) => b.getBoundingClientRect());
    return [words.top >= 0, words.bottom <= song.top + 0.5, buttons.every((b) => b.top >= song.bottom - 0.5 && b.bottom <= window.innerHeight)];
  });
  assert.deepEqual(apart, [true, true, true], `${name}, Sleep mode: words, name, buttons`);
  await shot(page, "sleep");
  await w.done();
}

/** How Now Playing looks: the wavy bar early and late, long names, volume, the cover's
 *  colours, and a playlist's name and order. */
async function look(browser, shot, name, options) {
  const w = await watched(browser, { name, allowed, ...options });
  const { page } = w;
  await signedIn(page.context());
  const tv = name.startsWith("tv");
  const still = options.reducedMotion === "reduce";
  await page.goto(`${APP}/${tv ? "webos" : "web"}/`);
  await page.getByRole("heading", { name: "Recently added" }).waitFor({ timeout: 20000 });
  await page.locator('.tab[data-section="library"]').click();
  await page.getByRole("button", { name: /Harbor Songs/ }).click();
  await page.locator(".collection .song", { hasText: LONG_NAME }).click();
  await playing(page);
  await page.locator(".np-left .title", { hasText: LONG_NAME }).waitFor();

  const seek = async (part) => {
    const box = await page.locator(".scrub").boundingBox();
    await page.locator(".scrub").click({ position: { x: Math.max(1, box.width * part), y: box.height / 2 } });
    await page.waitForTimeout(350);
  };
  const amplitude = () => page.locator(".wave-played").getAttribute("data-amplitude").then(Number);
  const shift = () => page.locator(".np-left .title > span").evaluate((el) => el.style.transform);
  const top = async () => (await page.locator(".controls").boundingBox()).y;
  const height = await page.locator(".np-left .title").evaluate((el) => el.clientHeight);
  const controls = await top();

  await seek(0);
  await shot(page, "start");
  await seek(0.06);
  if (!still) await until(async () => (await amplitude()) > 2.9, "the wave up from the first moments");
  await shot(page, "early");
  await seek(0.15);
  await shot(page, "rising");
  await seek(0.45);
  if (still) assert.equal(await amplitude(), 0, "flat with reduced motion");
  else await until(async () => (await amplitude()) > 2.9, "the wave up");
  await shot(page, "middle");

  if (still) {
    await page.locator(".np-left .title.still").waitFor();
    await page.waitForTimeout(3000);
    assert.equal(await shift(), "translate(0px, 0px)");
    assert.equal(await page.locator(".np-left .title").evaluate((el) => getComputedStyle(el).textOverflow), "ellipsis");
  } else {
    await until(async () => /translate\(-\d/.test(await shift()), "the long name gliding", 8000);
    await page.waitForTimeout(2500);
    await shot(page, "gliding");
  }
  await seek(0.86);
  await shot(page, "late");
  await seek(0.93);
  if (!still) assert.ok((await amplitude()) > 2.9, "the wave still up near the end");
  await shot(page, "end");
  await page.locator(".controls .play").click();
  await page.waitForTimeout(700);
  assert.equal(await amplitude(), 0, "flat when paused");
  await shot(page, "paused");

  // A short name: nothing below it moves.
  await page.locator(".controls .next").click();
  await until(async () => (await page.locator(".np-left .title").textContent()) !== LONG_NAME, "the next song");
  await seek(0.5);
  assert.equal(await page.locator(".np-left .title").evaluate((el) => el.clientHeight), height);
  assert.ok(Math.abs((await top()) - controls) < 1, "the buttons stay where they were");
  await page.locator(".backdrop.on").waitFor({ state: "attached" });
  await shot(page, "short-name");

  const volume = page.locator(".np-left .volume");
  if (tv) {
    assert.equal(await page.locator(".volume").count(), 0, "a TV has its own volume");
  } else if (name === "computer-look") {
    await volume.getByLabel("Volume").fill("40");
    await until(async () => (await kept(page)).includes('\\"level\\":0.4'), "the volume kept");
    await volume.getByRole("button", { name: "Mute" }).click();
    await volume.getByRole("button", { name: "Unmute" }).waitFor();
    assert.equal(await volume.getByLabel("Volume").inputValue(), "0");
    await volume.getByRole("button", { name: "Unmute" }).click();
    assert.equal(await volume.getByLabel("Volume").inputValue(), "40");
    await shot(page, "volume");

    await page.locator('.tab[data-section="library"]').click();
    await page.locator(".library .tile").first().waitFor();
    await shot(page, "mini-volume");
    await page.getByRole("tab", { name: "Playlists" }).click();
    await page.getByRole("button", { name: /Long Drive/ }).click();
    await page.locator(".collection .song").first().waitFor();
    await page.getByRole("button", { name: "Rename" }).click();
    await shot(page, "rename");
    await page.getByLabel("Playlist name").fill("Longer Drive");
    await page.keyboard.press("Enter");
    await page.getByRole("heading", { name: "Longer Drive" }).waitFor();
    assert.equal(asked("/Playlists/pl1", "POST").find((r) => r.path === "/Playlists/pl1").body.Name, "Longer Drive");
    const titles = () => page.locator(".collection .row .song .title").allTextContents();
    const before = await titles();
    await page.getByRole("button", { name: "Change order" }).click();
    await page.locator(".collection .row .down").first().click();
    await until(async () => (await titles())[1] === before[0], "the song moved down");
    assert.equal(asked("/Playlists/pl1/Items/entry0/Move/1", "POST").length, 1);
    await shot(page, "reorder");
    await page.getByRole("button", { name: "Done" }).click();
    assert.equal(await page.locator(".collection .row .down").count(), 0);
    // The library behind has the new name too.
    await page.goBack();
    await page.getByRole("button", { name: /Longer Drive/ }).waitFor();
  }
  if (!still) {
    await page.locator('.tab[data-section="playing"]').click();
    await page.locator(".sleep-button").click();
    await page.locator(".sleep").waitFor();
    await shot(page, "sleep-long-or-short");
  }
  await w.done();
}

/** A playlist on a TV: renamed with its keyboard, reordered from a song's menu. */
async function tvPlaylist(browser, shot) {
  const w = await watched(browser, { name: "tv-playlist", allowed, viewport: { width: 1920, height: 1080 } });
  const { page } = w;
  await signedIn(page.context());
  await page.goto(`${APP}/webos/`);
  await page.getByRole("heading", { name: "Recently added" }).waitFor({ timeout: 20000 });
  await page.locator('.tab[data-section="library"]').click();
  await page.getByRole("tab", { name: "Playlists" }).click();
  // computer-look has already given it another name on this stand-in.
  await page.getByRole("button", { name: /Long(er)? Drive/ }).click();
  await page.locator(".collection .song").first().waitFor();
  await page.locator(".rename").focus();
  await page.keyboard.press("Enter");
  await page.getByLabel("Playlist name").waitFor();
  await shot(page, "rename");
  await page.keyboard.press("Control+A");
  await page.keyboard.type("Evening Drive");
  await page.keyboard.press("Enter");
  await page.getByRole("heading", { name: "Evening Drive" }).waitFor();
  const titles = () => page.locator(".collection .row .song .title").allTextContents();
  const before = await titles();
  await page.locator(".collection .song").first().focus();
  await holdOk(page);
  await page.getByRole("button", { name: "Move down" }).waitFor();
  await shot(page, "song-menu");
  await page.getByRole("button", { name: "Move down" }).click();
  await until(async () => (await titles())[1] === before[0], "the song moved down");
  await shot(page, "moved");
  await w.done();
}

const failed = [];
const chrome = await chromium.launch({ args: ["--autoplay-policy=no-user-gesture-required"] });
const fox = await firefox.launch({ firefoxUserPrefs: { "media.autoplay.default": 0 } });
const scenarios = [
  ["computer", (s) => computer(chrome, s)],
  ["emby", (s) => emby(chrome, s)],
  ["phone", (s) => narrow(chrome, s, "phone", { width: 390, height: 844 })],
  ["tablet", (s) => narrow(chrome, s, "tablet", { width: 768, height: 1024 })],
  ["firefox", (s) => narrow(fox, s, "firefox", { width: 1000, height: 700 })],
  // Phones on their sides, from the smallest to a large one.
  ...[[568, 320], [667, 375], [740, 360], [844, 390], [932, 430]].map(([width, height]) => [
    `sideways-${width}`,
    (s) => sideways(chrome, s, `sideways-${width}`, { width, height }),
  ]),
  ["webos", (s) => television(chrome, s, "webos", { width: 1920, height: 1080 })],
  ["tizen", (s) => television(chrome, s, "tizen", { width: 1280, height: 720 })],
  ["computer-look", (s) => look(chrome, s, "computer-look", { viewport: { width: 1280, height: 800 }, colorScheme: "light" })],
  ["dark-look", (s) => look(chrome, s, "dark-look", { viewport: { width: 1100, height: 720 }, colorScheme: "dark" })],
  ["phone-look", (s) => look(chrome, s, "phone-look", { viewport: { width: 390, height: 844 } })],
  ["still-look", (s) => look(chrome, s, "still-look", { viewport: { width: 1280, height: 800 }, reducedMotion: "reduce" })],
  ["tv-look", (s) => look(chrome, s, "tv-look", { viewport: { width: 1920, height: 1080 } })],
  ["tv-playlist", (s) => tvPlaylist(chrome, s)],
  ...[
    ["computer", { viewport: { width: 1280, height: 800 } }],
    ["tablet", { viewport: { width: 768, height: 1024 } }],
    ["phone", { viewport: { width: 390, height: 844 }, hasTouch: true, isMobile: true }],
    ["small-phone", { viewport: { width: 320, height: 568 }, hasTouch: true }],
    ["narrow-phone", { viewport: { width: 360, height: 740 }, hasTouch: true, isMobile: true }],
    ["landscape-phone", { viewport: { width: 844, height: 390 } }],
    ["webos", { viewport: { width: 1920, height: 1080 } }, "webos"],
    ["tizen", { viewport: { width: 1280, height: 720 } }, "tizen"],
  ].map(([look, options, target]) => [`messages-${look}`, (s) => messages(chrome, s, `messages-${look}`, options, target)]),
  ["messages-firefox", (s) => messages(fox, s, "messages-firefox", { viewport: { width: 1000, height: 700 } })],
  ...recapScenarios({ chrome, fox, allowed, asked, signedIn, app: APP, companion: COMPANION }),
];
for (const [name, run] of scenarios) {
  log.length = 0;
  const shot = shots(join(out, name));
  console.log(`--- ${name}`);
  try {
    await run(shot);
    const problems = log.filter((r) => r.problem);
    assert.deepEqual(problems, [], "the stand-in was asked something odd");
    console.log(`ok ${name}`);
  } catch (error) {
    failed.push(name);
    console.log(`FAILED ${name}: ${String(error.stack ?? error).split("\n").slice(0, 14).join("\n")}`);
    for (const context of [...chrome.contexts(), ...fox.contexts()]) {
      for (const page of context.pages()) {
        await shot(page, "failure").catch(() => {});
        console.log(`focused: ${(await focused(page).catch(() => "")).slice(0, 200)}`);
      }
      await context.close();
    }
  }
}
await chrome.close();
await fox.close();
servers.forEach((s) => (s.closeAllConnections(), s.close()));
if (failed.length > 0) {
  console.log(`failed: ${failed.join(", ")}`);
  process.exit(1);
}
