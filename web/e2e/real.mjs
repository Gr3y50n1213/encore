// The player against real servers that CI starts for this and throws away: Jellyfin,
// Emby and the companion server, on made-up tone files (.github/workflows/web.yml).
//
//   node e2e/real.mjs <companion-binary>
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { randomBytes } from "node:crypto";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright";
import { arrived, shots, until, watched } from "./lib.mjs";
import { files } from "./standin.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const out = join(here, "..", "dist", "real-shots");
const JELLYFIN = "http://127.0.0.1:8096";
const EMBY = "http://127.0.0.1:8196";
const COMPANION = "http://127.0.0.1:8097";
const APART = "http://127.0.0.1:8100";
const SONGS = 7;
const allowed = [JELLYFIN, EMBY, COMPANION, APART];
// Made here, used here, gone with the runner.
const adminPassword = randomBytes(16).toString("hex");
const userPassword = randomBytes(16).toString("hex");

/** A media server's API, as its own first-run page and apps use it. */
function api(base, emby) {
  const who = 'MediaBrowser Client="ci", Device="ci", DeviceId="ci-setup", Version="1.0"';
  const call = async (method, path, body, token) => {
    const headers = { [emby ? "X-Emby-Authorization" : "Authorization"]: token ? `${who}, Token="${token}"` : who };
    if (emby && token) headers["X-Emby-Token"] = token;
    if (body !== undefined) headers["Content-Type"] = "application/json";
    const reply = await fetch(base + (emby ? "/emby" : "") + path, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) });
    const text = await reply.text();
    if (!reply.ok) throw new Error(`${method} ${path.split("?")[0]}: ${reply.status} ${text.slice(0, 200)}`);
    return text === "" ? undefined : JSON.parse(text);
  };
  return call;
}

/** Waits until the server lists all the songs. The first scan now and then stops short
 *  while the server is still settling in, and nothing starts another (the files aren't
 *  watched), so one is asked for every minute. A library that never fills still fails,
 *  saying how far it got. */
async function scanned(base, call, items, admin) {
  let found = 0;
  let asked = Date.now();
  await until(
    async () => {
      found = (await items("IncludeItemTypes=Audio")).Items.length;
      if (found === SONGS) return true;
      if (Date.now() - asked >= 60000) {
        asked = Date.now();
        console.log(`${base}: ${found} of ${SONGS} songs, asking for another scan`);
        await call("POST", "/Library/Refresh", undefined, admin);
      }
      await new Promise((r) => setTimeout(r, 1000));
      return false;
    },
    `${base}'s ${SONGS} songs`,
    420000,
  ).catch((error) => {
    console.log(`${base} listed ${found} of ${SONGS} songs`);
    throw error;
  });
}

async function setUp(base, emby) {
  const call = api(base, emby);
  await until(async () => (await fetch(`${base}/System/Info/Public`).catch(() => null))?.ok, `${base} answering`, 180000);
  // A server still starting answers before it can be set up.
  const patiently = async (...args) => {
    for (let i = 0; ; i++) {
      try {
        return await call(...args);
      } catch (error) {
        if (i > 60 || !/: 503 /.test(String(error))) throw error;
        await new Promise((r) => setTimeout(r, 2000));
      }
    }
  };
  await patiently("POST", "/Startup/Configuration", { UICulture: "en-US", MetadataCountryCode: "US", PreferredMetadataLanguage: "en" });
  if (!emby) await patiently("GET", "/Startup/User");
  await patiently("POST", "/Startup/User", { Name: "admin", Password: adminPassword });
  await patiently("POST", "/Startup/RemoteAccess", { EnableRemoteAccess: false, EnableAutomaticPortMapping: false });
  await patiently("POST", "/Startup/Complete");
  const admin = await patiently("POST", "/Users/AuthenticateByName", { Username: "admin", Pw: adminPassword });
  const token = admin.AccessToken;
  const made = await call("POST", "/Users/New", emby ? { Name: "listener" } : { Name: "listener", Password: userPassword }, token);
  if (emby) await call("POST", `/Users/${made.Id}/Password`, { Id: made.Id, CurrentPw: "", NewPw: userPassword }, token);
  await call("POST", "/Library/VirtualFolders?name=Music&collectionType=music&refreshLibrary=true&paths=%2Fmusic", { LibraryOptions: { EnableRealtimeMonitor: false } }, token);
  const user = await call("POST", "/Users/AuthenticateByName", { Username: "listener", Pw: userPassword });
  const items = (query) => call("GET", `/Items?userId=${made.Id}&Recursive=true&${query}`, undefined, user.AccessToken);
  await scanned(base, call, items, token);
  if (!emby) {
    // Jellyfin lists them by file name at first: have it read each file's tags (and the
    // words beside one) again.
    for (const song of (await items("IncludeItemTypes=Audio")).Items) {
      await call("POST", `/Items/${song.Id}/Refresh?metadataRefreshMode=FullRefresh&imageRefreshMode=Default&replaceAllMetadata=true`, undefined, token);
    }
  }
  let seen = [];
  await until(
    async () => {
      seen = (await items("IncludeItemTypes=Audio")).Items;
      return (
        seen.every((s) => !/^\d/.test(s.Name) && s.Artists?.length > 0 && s.RunTimeTicks > 0) &&
        (emby || seen.some((s) => s.Name === "Opening" && s.HasLyrics))
      );
    },
    `${base}'s songs read`,
    300000,
  ).catch((error) => {
    console.log(seen.map((s) => `${s.Name} | ${s.Artists} | lyrics ${s.HasLyrics}`).join("\n"));
    throw error;
  });
  await call("POST", emby ? `/Playlists?Name=Evenings&MediaType=Audio&UserId=${made.Id}` : "/Playlists", emby ? undefined : { Name: "Evenings", UserId: made.Id, MediaType: "Audio", Ids: [] }, user.AccessToken);
  console.log(`${base} is set up`);
  return { call, items, userId: made.Id, token: user.AccessToken, adminToken: token };
}

function startCompanion(binary) {
  const server = spawn(binary, [], {
    stdio: "inherit",
    env: {
      ...process.env,
      ENCORE_MEDIA_URLS: `${JELLYFIN},${EMBY}`,
      ENCORE_SERVER_BIND: "127.0.0.1:8097",
      ENCORE_DATA_DIR: mkdtempSync(join(tmpdir(), "encore-")),
      ENCORE_WEB_DIR: join(here, "..", "dist", "web"),
      ENCORE_PLAYER_ORIGINS: APART,
      ENCORE_DISCOVERY: "off",
      ENCORE_ONLINE_LYRICS: "off",
    },
  });
  return server;
}

/** A phone of the same user: it says the choices and reads the history. */
async function phone(media, serverId) {
  const call = async (method, path, body, token) => {
    const reply = await fetch(COMPANION + path, {
      method,
      headers: { "Content-Type": "application/json", ...(token ? { Authorization: `Bearer ${token}` } : {}) },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    assert.ok(reply.ok, `companion ${path}: ${reply.status}`);
    const text = await reply.text();
    return text === "" ? undefined : JSON.parse(text);
  };
  const signed = await call("POST", "/auth/exchange", { server_id: serverId, media_token: media.token, device_id: "ci-phone", device_name: "Phone", platform: "android" });
  const at = Date.now() - 3600000;
  await call(
    "POST",
    "/sync/push",
    { events: [{ id: `choices-${serverId}`, kind: "listeningChoices", hlc: `${at}-00000`, version: 0, created_utc_ms: at, payload: { learning: true, private: false, sync: true, hideExplicit: false } }] },
    signed.access_token,
  );
  return {
    plays: async () => (await call("GET", "/sync/pull?cursor=0", undefined, signed.access_token)).events.filter((e) => e.kind === "play"),
    recap: () => lastYearsRecap(call, signed.access_token, media, serverId),
  };
}

/** What a phone does for a year recap: it sends its song list with the media server's
 *  items, plays from last year and the recap's context, and asks for the year, which the
 *  server builds and keeps. */
async function lastYearsRecap(call, token, media, serverId) {
  const songs = (await media.items("IncludeItemTypes=Audio&SortBy=SortName")).Items;
  const year = new Date().getUTCFullYear() - 1;
  const listed = songs.map((s) => ({
    key: `ci-${s.Id}`, title: s.Name, artists: [s.Artists[0]], album: s.Album, album_artist: s.AlbumArtist, genres: [], year: year,
    duration_ms: 20000, added_utc_ms: 1, server_play_count: 0, server_last_played_utc_ms: null, server_favorite: false, explicit: false,
    items: { [serverId]: s.Id },
  }));
  await call("PUT", "/catalog", { hash: "ci-recap", songs: listed }, token);
  const june = Date.UTC(year, 5, 1);
  const events = Array.from({ length: 24 }, (_, i) => {
    const song = listed[i % 3 === 0 ? 0 : i % listed.length];
    const at = june + i * 3600000;
    return {
      id: `ci-recap-${i}`, kind: "play", hlc: `${at}-00000`, version: 1, created_utc_ms: at,
      payload: {
        songKey: song.key, title: song.title, artist: song.artists[0], album: song.album, startedUtcMs: at, utcOffsetMinutes: 0,
        listenedMs: 20000, durationMs: 20000, endReason: "finished", signal: "finished", chosenBy: "user", startedFrom: "album",
      },
    };
  });
  await call("POST", "/sync/push", { events }, token);
  await call("PUT", "/recap/context", { profileId: "ci", packs: [], southern: false, utcOffsetMinutes: 0 }, token);
  await call("GET", `/recap/${year}`, undefined, token);
  return year;
}

/** The player, apart from the companion, shows that recap from the real servers: its card,
 *  and the screens a short year has, the songs the media server's own. */
async function recap(page, shot, media) {
  const serverId = await page.evaluate(() => JSON.parse(localStorage.getItem("encore.session")).id);
  const year = await (await phone(media, serverId)).recap();
  await page.locator('.tab[data-section="home"]').click();
  const card = page.locator(`.recap-card[data-year="${year}"]`);
  await card.waitFor({ timeout: 30000 });
  await shot(page, "recap-card");
  await card.click();
  await page.getByRole("button", { name: "Play my year" }).click();
  await page.locator('.recap[data-page="artist"] .rc-snip').waitFor({ timeout: 30000 });
  await until(async () => (await page.locator(".recap").getAttribute("data-sound")) === "playing", "a real song's snippet", 30000);
  await arrived(page);
  await shot(page, "recap-artist");
  await page.keyboard.press("ArrowRight");
  await page.locator('.recap[data-page="songs"] .rc-row').first().waitFor();
  await page.waitForTimeout(1200);
  await shot(page, "recap-songs");
  await page.keyboard.press("ArrowRight");
  await page.locator('.recap[data-page="minutes"]').waitFor();
  await page.keyboard.press("ArrowRight");
  await page.locator('.recap[data-page="share"] canvas').first().waitFor({ state: "attached" });
  await page.waitForTimeout(1200);
  await shot(page, "recap-share");
  await page.keyboard.press("Escape");
  await until(async () => (await page.locator(".recap").count()) === 0, "the recap closed");
}

const time = (page) => page.locator(".times .at").textContent();
const seconds = async (page) => {
  const [m, s] = (await time(page)).split(":").map(Number);
  return m * 60 + s;
};

async function signIn(page, media, base, emby) {
  await page.getByPlaceholder("Jellyfin or Emby address").fill(base);
  await page.keyboard.press("Enter");
  if (!emby) await page.getByRole("button", { name: "Use a password instead" }).click();
  await page.getByPlaceholder("User name").fill("listener");
  await page.getByPlaceholder("Password").fill(userPassword);
  await page.keyboard.press("Enter");
  await page.getByRole("heading", { name: "Recently added" }).waitFor({ timeout: 30000 });
}

async function connect(page) {
  await page.locator('.tab[data-section="settings"]').click();
  await page.locator('[data-setting="companion"]').click();
  await page.getByLabel("Encore server address").fill(COMPANION);
  await page.getByRole("button", { name: "Find the server" }).click();
  await page.getByRole("button", { name: "Connect", exact: true }).click();
  await page.locator('[data-setting="companion"] .value', { hasText: "On" }).waitFor({ timeout: 20000 });
}

async function player(browser, shot, media, base, kind) {
  const emby = kind === "emby";
  const w = await watched(browser, { name: kind, allowed, viewport: { width: 1280, height: 800 } });
  const { page } = w;
  await page.goto(`${COMPANION}/web/`);
  if (emby) {
    await signIn(page, media, base, true);
  } else {
    // Quick Connect, approved the way the phone app does it.
    await page.getByPlaceholder("Jellyfin or Emby address").fill(base);
    await page.keyboard.press("Enter");
    const code = (await page.locator(".code").textContent({ timeout: 30000 })).trim();
    await media.call("POST", `/QuickConnect/Authorize?code=${code}&userId=${media.userId}`, undefined, media.token);
    await page.getByRole("heading", { name: "Recently added" }).waitFor({ timeout: 30000 });
  }
  await shot(page, `${kind}-home`);
  const serverId = await page.evaluate(() => JSON.parse(localStorage.getItem("encore.session")).id);
  await connect(page);
  assert.equal(await page.getByText("Connected to").count(), 1);
  const companionPhone = await phone(media, serverId);

  await page.locator('.tab[data-section="library"]').click();
  await page.getByRole("button", { name: /First Light/ }).click();
  await page.locator(".song").first().waitFor();
  await page.locator(".song", { hasText: "Opening" }).click();
  await until(async () => (await seconds(page)) >= 2, "the song playing", 30000);
  await page.getByText("A line to sing").waitFor();
  await shot(page, `${kind}-playing`);
  if (!emby) {
    await until(async () => {
      const sessions = await media.call("GET", "/Sessions", undefined, media.adminToken);
      return sessions.some((s) => s.NowPlayingItem?.Name === "Opening");
    }, "the server showing what plays");
  }
  await page.locator(".controls .heart").click();
  await until(async () => {
    const found = await media.items("IncludeItemTypes=Audio&Filters=IsFavorite");
    return found.Items.some((s) => s.Name === "Opening");
  }, "the favourite on the server");

  // To near the end: the play goes through the companion into the history.
  const bar = await page.locator(".scrub").boundingBox();
  await page.locator(".scrub").click({ position: { x: bar.width * 0.85, y: bar.height / 2 } });
  await until(async () => (await companionPhone.plays()).some((e) => e.payload.title === "Opening"), "the play in the phone's history", 40000);

  await page.locator(".np-left button", { hasText: "More" }).click();
  await page.getByRole("button", { name: "Add to playlist" }).click();
  await page.getByRole("button", { name: "Evenings" }).click();
  await page.getByText("Added to Evenings").waitFor();
  const lists = await media.items("IncludeItemTypes=Playlist");
  const evenings = lists.Items.find((p) => p.Name === "Evenings");
  const entries = async () => (await media.call("GET", `/Playlists/${evenings.Id}/Items?userId=${media.userId}`, undefined, media.token)).Items;
  // A server busy with the library it has just read can be slow to write a playlist.
  await until(async () => (await entries()).length === 1, "the song in the playlist", 60000);

  // A second song, then the playlist's new name, and its order where it can be changed.
  const hum = (await media.items("IncludeItemTypes=Audio")).Items.find((s) => s.Name === "Hum");
  await media.call("POST", `/Playlists/${evenings.Id}/Items?${emby ? "Ids" : "ids"}=${hum.Id}&${emby ? "UserId" : "userId"}=${media.userId}`, undefined, media.token);
  await until(async () => (await entries()).length === 2, "two songs in the playlist", 60000);
  await page.locator('.tab[data-section="library"]').click();
  await page.getByRole("tab", { name: "Playlists" }).click();
  await page.getByRole("button", { name: /Evenings/ }).click();
  await page.locator(".collection .song").nth(1).waitFor();
  await page.getByRole("button", { name: "Rename" }).click();
  await page.getByLabel("Playlist name").fill("Late evenings");
  await page.keyboard.press("Enter");
  await page.getByRole("heading", { name: "Late evenings" }).waitFor({ timeout: 20000 });
  await until(async () => (await media.items("IncludeItemTypes=Playlist")).Items.some((p) => p.Name === "Late evenings"), "the new name on the server");
  if (emby) {
    assert.equal(await page.getByRole("button", { name: "Change order" }).count(), 0);
  } else {
    const before = (await entries()).map((s) => s.Name);
    await page.getByRole("button", { name: "Change order" }).click();
    await page.getByRole("button", { name: `Move ${before[0]} down` }).click();
    await until(async () => (await entries()).map((s) => s.Name).join() === [before[1], before[0]].join(), "the new order on the server", 20000);
    await shot(page, `${kind}-reordered`);
  }
  await page.locator('.tab[data-section="playing"]').click();

  // A file the browser can't play: the server converts it, and seeking asks again.
  await page.locator('.tab[data-section="search"]').click();
  await page.getByLabel("Search your music").fill("Static");
  await page.locator(".search .song", { hasText: "Static" }).click();
  await until(async () => (await seconds(page)) >= 1, "the converted song playing", 40000);
  const again = await page.locator(".scrub").boundingBox();
  await page.locator(".scrub").click({ position: { x: again.width * 0.5, y: again.height / 2 } });
  await until(async () => (await seconds(page)) >= 11, "the converted song from the middle", 40000);
  await shot(page, `${kind}-converted`);

  await page.reload();
  await page.locator(".mini .title", { hasText: "Static" }).waitFor({ timeout: 30000 });
  await page.locator('.tab[data-section="settings"]').click();
  await page.locator('[data-setting="signout"]').click();
  await page.locator('[data-setting="signout"]').click();
  await page.getByPlaceholder("Jellyfin or Emby address").waitFor();
  await w.done();
}

/** A player hosted apart from the companion needs the companion's permission (CORS). */
async function apart(browser, shot, media, base, kind) {
  const w = await watched(browser, { name: `${kind} apart`, allowed, viewport: { width: 1920, height: 1080 } });
  const { page } = w;
  await page.goto(`${APART}/web/`);
  await signIn(page, media, base, kind === "emby");
  await connect(page);
  // The song list names Jellyfin's items only, as the apps' does.
  if (kind === "jellyfin") await recap(page, shot, media);
  await w.done();
  const tv = await watched(browser, { name: `${kind} tv`, allowed, viewport: { width: 1920, height: 1080 } });
  await tv.page.goto(`${APART}/webos/`);
  await signIn(tv.page, media, base, kind === "emby");
  await tv.page.locator(".jump, .tile").first().focus();
  await shot(tv.page, `${kind}-tv-home`);
  await tv.page.locator(".tile").first().click();
  await tv.page.locator(".actions .first").click();
  await until(async () => (await seconds(tv.page)) >= 2, "the TV build playing", 30000);
  await shot(tv.page, `${kind}-tv-playing`);
  await tv.done();
}

const [jellyfin, emby] = [await setUp(JELLYFIN, false), await setUp(EMBY, true)];
const server = startCompanion(process.argv[2]);
const web = await files(8100);
await until(async () => (await fetch(`${COMPANION}/health`).catch(() => null))?.ok, "the companion answering");
const browser = await chromium.launch({ args: ["--autoplay-policy=no-user-gesture-required"] });
const failed = [];
for (const [kind, media, base] of [["jellyfin", jellyfin, JELLYFIN], ["emby", emby, EMBY]]) {
  for (const [name, run] of [[kind, player], [`${kind}-apart`, apart]]) {
    const shot = shots(join(out, name));
    console.log(`--- ${name}`);
    try {
      await run(browser, shot, media, base, kind);
      console.log(`ok ${name}`);
    } catch (error) {
      failed.push(name);
      // The server's own tokens stay out of the log.
      console.log(`FAILED ${name}: ${String(error.stack ?? error).replace(/(api_?key=)[^&\s"]+/gi, "$1…").split("\n").slice(0, 14).join("\n")}`);
      for (const context of browser.contexts()) {
        for (const page of context.pages()) await shot(page, "failure").catch(() => {});
        await context.close();
      }
    }
  }
}
await browser.close();
server.kill();
web.closeAllConnections();
web.close();
if (failed.length > 0) {
  console.log(`failed: ${failed.join(", ")}`);
  process.exit(1);
}
process.exit(0);
