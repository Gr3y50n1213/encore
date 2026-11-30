import assert from "node:assert/strict";
import { test } from "node:test";
import { Companion } from "../src/companion/companion";
import { memoryStore, Store } from "../src/core/storage";
import { MOST_WAITING, PlayLog } from "../src/history/playlog";
import { Entry } from "../src/player/queue";
import { fakeHttp, song } from "./helpers";

function clock() {
  const c = { time: 1_700_000_000_123, now: () => c.time, steady: () => c.time, utcOffsetMinutes: () => 60 };
  return c;
}

const entry = (id: string, more: Partial<Entry> = {}): Entry => ({ ...song(id), key: "k" + id, order: 1, pick: false, from: "album", context: "al1", ...more });

// The test's own `window` for randomText.
(globalThis as { window?: unknown }).window = { crypto: globalThis.crypto };

test("a play counts only the time it sounded", () => {
  const c = clock();
  const log = new PlayLog(memoryStore(), "tab", c, () => true);
  log.sounding(entry("a"));
  c.time += 5000;
  log.silent();
  c.time += 60000;
  log.sounding(entry("a"));
  c.time += 2000;
  assert.equal(log.end("finished"), true);
  const [play] = log.waiting();
  assert.equal(play?.listenedMs, 7000);
  assert.equal(play?.startedS, 1_700_000_000);
  assert.equal(play?.startedMilli, 123);
  assert.equal(play?.utcOffsetMinutes, 60);
  assert.equal(play?.startedFrom, "album");
  assert.equal(play?.chosenBy, "user");
  assert.equal(play?.artist, "Artist a");
  assert.match(play!.id, /^[A-Za-z0-9-]{1,48}$/);
});

test("barely heard skips are dropped, picks are the app's, and only 20 wait", () => {
  const c = clock();
  const log = new PlayLog(memoryStore(), "tab", c, () => true);
  log.sounding(entry("a"));
  c.time += 100;
  assert.equal(log.end("skipped"), false);
  for (let i = 0; i < MOST_WAITING + 3; i++) {
    log.sounding(entry("b" + i, { pick: true }));
    c.time += 1000;
    log.end("skipped");
  }
  assert.equal(log.waiting().length, MOST_WAITING);
  assert.equal(log.waiting()[0]?.itemId, "b3");
  assert.equal(log.waiting()[0]?.startedFrom, "autoplay");
  assert.equal(log.waiting()[0]?.chosenBy, "app");
});

test("nothing is written down without a companion", () => {
  const store = memoryStore();
  const log = new PlayLog(store, "tab", clock(), () => false);
  log.sounding(entry("a"));
  assert.equal(log.end("finished"), false);
  assert.deepEqual(store.keys(), []);
});

test("a play cut off is kept, once its tab has gone quiet", () => {
  const c = clock();
  const store = memoryStore();
  const first = new PlayLog(store, "one", c, () => true);
  first.sounding(entry("a"));
  c.time += 20000;
  first.save();
  const second = new PlayLog(store, "two", c, () => true);
  second.recover();
  assert.equal(second.waiting().length, 0, "the other tab may be playing");
  c.time += 61000;
  second.recover();
  assert.equal(second.waiting()[0]?.endReason, "endedBySystem");
  assert.equal(second.waiting()[0]?.listenedMs, 20000);
});

function linked(store: Store) {
  store.set("companion", JSON.stringify({ url: "http://c:8097", refresh: "r1", device: "dev-1" }));
}

test("the companion refreshes, sends what waits and forgets what was taken", async () => {
  const c = clock();
  const store = memoryStore();
  linked(store);
  const log = new PlayLog(store, "tab", c, () => true);
  log.sounding(entry("a"));
  c.time += 1000;
  log.end("finished");
  let key = 1;
  const fake = fakeHttp((call) => {
    if (call.url.endsWith("/auth/refresh")) return [200, { access_token: "a" + ++key, refresh_token: "r" + key }];
    const body = call.body as { plays: Array<{ id: string }> };
    return [200, { accepted: body.plays.map((p) => p.id), stored: 1, state: "ok" }];
  });
  const companion = new Companion(fake.http, store, log);
  await companion.sendPlays();
  assert.equal(log.waiting().length, 0);
  assert.equal(companion.state, "ok");
  assert.equal(companion.link()?.refresh, "r2");
  assert.equal(fake.calls[1]?.headers?.Authorization, "Bearer a2");
});

test("waiting plays stay when the server says it waits for the phone", async () => {
  const c = clock();
  const store = memoryStore();
  linked(store);
  const log = new PlayLog(store, "tab", c, () => true);
  log.sounding(entry("a"));
  c.time += 1000;
  log.end("finished");
  const fake = fakeHttp((call) =>
    call.url.endsWith("/auth/refresh") ? [200, { access_token: "a", refresh_token: "r" }] : [200, { accepted: [], state: "waiting" }],
  );
  const companion = new Companion(fake.http, store, log);
  await companion.sendPlays();
  assert.equal(log.waiting().length, 1);
  assert.match(companion.words(), /Waiting for your phone/);
});

test("an expired access key is refreshed once, one request at a time", async () => {
  const store = memoryStore();
  linked(store);
  const log = new PlayLog(store, "tab", clock(), () => true);
  const used: string[] = [];
  let key = 0;
  const fake = fakeHttp((call) => {
    if (call.url.endsWith("/auth/refresh")) {
      used.push((call.body as { refresh_token: string }).refresh_token);
      key += 1;
      return [200, { access_token: "a" + key, refresh_token: "next" + key }];
    }
    return call.headers?.Authorization === "Bearer a1" && used.length === 1 && fake.calls.length > 2
      ? [401]
      : [200, { state: "ok", mixes: [{ id: "m", title: "Daily", subtitle: "", items: ["i1", "../no"] }] }];
  });
  const companion = new Companion(fake.http, store, log);
  const [one, two] = await Promise.all([companion.mixes(0), companion.mixes(0)]);
  assert.deepEqual(one[0]?.items, ["i1"]);
  assert.deepEqual(two[0]?.items, ["i1"]);
  assert.deepEqual(used, ["r1", "next1"], "no refresh key is used twice");
});

test("signed out by the server: everything about it is forgotten", async () => {
  const store = memoryStore();
  linked(store);
  const log = new PlayLog(store, "tab", clock(), () => !!store.get("companion"));
  const companion = new Companion(fakeHttp(() => [401]).http, store, log);
  await companion.mixes(0);
  assert.equal(companion.link(), undefined);
  assert.equal(companion.state, "signedOut");
});

test("connecting sends the sign-in once; leaving removes the player", async () => {
  const store = memoryStore();
  const log = new PlayLog(store, "tab", clock(), () => !!store.get("companion"));
  const fake = fakeHttp((call) => {
    if (call.url.endsWith("/health")) return [200, { status: "ok", server_version: "1.0.0", core_version: "1" }];
    if (call.method === "DELETE") return [204];
    return [200, { device_id: "dev-9", access_token: "a", refresh_token: "r" }];
  });
  const companion = new Companion(fake.http, store, log);
  assert.equal(await companion.check("http://c:8097"), "1.0.0");
  const session = { kind: "jellyfin" as const, address: "http://m", id: "srv", name: "H", token: "media", userId: "u1", userName: "S" };
  await companion.connect("http://c:8097", session, { id: "d", name: "LG TV", version: "1" }, "webos");
  assert.deepEqual(fake.calls[1]?.body, { server_id: "srv", media_token: "media", device_id: "d", device_name: "LG TV", platform: "webos" });
  assert.ok(!store.get("companion").includes("media"));
  await companion.leave();
  assert.equal(fake.calls.at(-1)?.url, "http://c:8097/devices/dev-9?leave=true");
  assert.equal(companion.link(), undefined);
});
