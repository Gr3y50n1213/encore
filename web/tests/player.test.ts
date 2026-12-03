import assert from "node:assert/strict";
import { test } from "node:test";
import { memoryStore, Store } from "../src/core/storage";
import { PlayLog } from "../src/history/playlog";
import { MediaServer, Session } from "../src/media/server";
import { Player } from "../src/player/player";
import { fakeHttp, FakeSound, settle, song } from "./helpers";

(globalThis as { window?: unknown }).window = { crypto: globalThis.crypto };

const session: Session = { kind: "jellyfin", address: "http://m", id: "srv", name: "H", token: "t", userId: "u1", userName: "S" };
const source = { from: "album" as const, context: "al1" };

function set(store: Store = memoryStore()) {
  const fake = fakeHttp((call) => {
    const url = new URL(call.url);
    if (url.pathname.endsWith("/Lyrics")) return [404];
    const wanted = url.searchParams.get("Ids");
    if (wanted) return [200, { Items: wanted.split(",").map((Id) => ({ Id, Type: "Audio", RunTimeTicks: 2000000000 })) }];
    if (url.pathname.endsWith("/InstantMix")) return [200, { Items: [{ Id: "pick1", Type: "Audio" }] }];
    return [200, { Items: [] }];
  });
  const sound = new FakeSound();
  const said: string[] = [];
  const time = { now: 1_000_000 };
  const log = new PlayLog(store, "tab", { now: () => time.now, steady: () => time.now, utcOffsetMinutes: () => 0 }, () => true);
  const server = new MediaServer(fake.http, session, { id: "d", name: "n", version: "1" });
  const player = new Player({
    sound,
    server,
    log,
    store,
    containers: ["mp3"],
    smaller: () => false,
    say: (m) => said.push(m),
    played: () => undefined,
    now: () => time.now,
  });
  const reports = () =>
    fake.calls.filter((c) => c.url.includes("/Sessions/")).map((c) => c.url.split("/Sessions/")[1] + " " + (c.body as { ItemId: string }).ItemId);
  return { player, sound, said, time, log, fake, reports, store };
}

const songs = [song("a"), song("b"), song("c")];

test("the volume is kept, and moving it ends a mute", () => {
  const store = memoryStore();
  const first = set(store);
  first.player.setVolume(0.4);
  first.player.toggleMute();
  const again = set(store);
  assert.equal(again.sound.volume, 0.4);
  assert.equal(again.sound.muted, true);
  again.player.setVolume(2);
  assert.equal(again.sound.volume, 1);
  assert.equal(again.sound.muted, false);
});

test("a song is reported, recorded and followed by the next", async () => {
  const t = set();
  t.player.playList(songs, 0, source);
  assert.ok(t.sound.src.includes("/Audio/a/universal"));
  t.sound.start(200);
  t.time.now += 200000;
  t.sound.end();
  assert.ok(t.sound.src.includes("/Audio/b/universal"));
  t.sound.start(200);
  assert.deepEqual(t.reports(), ["Playing a", "Playing/Stopped a", "Playing b"]);
  assert.equal(t.log.waiting()[0]?.endReason, "finished");
  assert.equal(t.log.waiting()[0]?.listenedMs, 200000);
  await settle();
  assert.deepEqual(t.player.lines, []);
});

test("repeat one, previous, and the end of the queue", () => {
  const t = set();
  t.player.playList(songs, 2, source);
  t.sound.start(200);
  t.sound.end();
  assert.equal(t.player.wanted, false);
  assert.equal(t.player.current()?.id, "c");
  t.player.resume();
  assert.equal(t.player.wanted, true);
  t.sound.start(200);
  t.player.setMode("one");
  t.sound.end();
  assert.equal(t.player.current()?.id, "c");
  assert.equal(t.player.wanted, true);
  t.sound.start(200);
  t.sound.currentTime = 10;
  t.player.previous();
  assert.equal(t.sound.currentTime, 0);
  t.player.previous();
  assert.equal(t.player.current()?.id, "b");
});

test("seeking: the whole file moves; a converted stream is asked for again", () => {
  const t = set();
  t.player.playList(songs, 0, source);
  t.sound.start(200);
  t.player.seek(50000);
  assert.equal(t.sound.currentTime, 50);
  t.sound.duration = Infinity;
  t.player.seek(90000);
  assert.ok(t.sound.src.includes("startTimeTicks=900000000"), t.sound.src);
  t.sound.currentTime = 2;
  assert.equal(t.player.position(), 92000);
});

test("songs that won't play are skipped, then it stops", () => {
  const t = set();
  t.player.playList(songs.concat(song("d")), 0, source);
  t.sound.fire("error");
  t.sound.fire("error");
  assert.equal(t.player.current()?.id, "c");
  t.sound.fire("error");
  assert.equal(t.player.wanted, false);
  assert.match(t.said.at(-1)!, /wouldn't play/);
});

test("a pause from outside is noticed, and the sleep timer pauses", () => {
  const t = set();
  t.player.playList(songs, 0, source);
  t.sound.start(200);
  t.sound.pause();
  assert.equal(t.player.wanted, false);
  t.player.toggle();
  t.player.setSleep({ kind: "at", at: t.time.now + 1000 });
  t.player.tick();
  assert.equal(t.player.wanted, true);
  t.time.now += 1000;
  t.player.tick();
  assert.equal(t.player.wanted, false);
  t.player.setSleep({ kind: "end" });
  t.player.resume();
  t.sound.end();
  assert.equal(t.player.current()?.id, "a");
  assert.equal(t.player.wanted, false);
});

test("the last queue comes back paused, where it was", async () => {
  const store = memoryStore();
  const first = set(store);
  first.player.playList(songs, 1, source);
  first.sound.start(200);
  first.sound.currentTime = 42;
  first.player.closing();
  const second = set(store);
  assert.equal(await second.player.restore(), true);
  assert.equal(second.player.current()?.id, "b");
  assert.equal(second.player.wanted, false);
  assert.equal(second.player.position(), 42000);
  assert.equal(second.sound.src, "", "nothing is fetched until Play");
  second.player.resume();
  second.sound.start(200);
  assert.equal(second.sound.currentTime, 42);
  assert.equal(second.player.current()?.from, "album");
});

test("Autoplay carries on past the last song", async () => {
  const t = set();
  t.player.playList([song("a")], 0, source);
  t.sound.start(200);
  t.player.setMode("autoplay");
  await settle();
  t.sound.end();
  assert.equal(t.player.current()?.id, "pick1");
});

test("signing out stops everything and keeps no queue", () => {
  const t = set();
  t.player.playList(songs, 0, source);
  t.sound.start(200);
  t.player.stop();
  assert.equal(t.sound.src, "");
  assert.equal(t.store.get("queue"), "");
});

test("the recap borrows the sound and gives it back where it was", () => {
  const t = set();
  t.player.playList(songs, 0, source);
  t.sound.start(200);
  t.sound.currentTime = 42;
  // A browser keeps the song loaded.
  t.player.hold(false);
  assert.equal(t.player.wanted, false);
  assert.ok(t.sound.src !== "");
  t.player.hold(false);
  t.player.unhold();
  assert.equal(t.player.wanted, true);
  // A TV lets go of it, and loads it again at the same place.
  t.player.hold(true);
  assert.equal(t.sound.src, "");
  assert.equal(t.player.position(), 42000);
  t.player.unhold();
  assert.ok(t.sound.src.includes("/Audio/a/universal"));
  t.sound.start(200);
  assert.equal(t.sound.currentTime, 42);
  // Nothing was skipped.
  assert.equal(t.log.waiting().length, 0);
  assert.ok(!t.reports().some((r) => r.startsWith("Playing/Stopped")));
});

test("music that was paused, or is paused meanwhile, does not come back by itself", () => {
  const t = set();
  t.player.playList(songs, 0, source);
  t.sound.start(200);
  t.player.pause();
  t.player.hold(true);
  assert.equal(t.sound.src, "");
  t.player.unhold();
  assert.equal(t.player.wanted, false);
  t.player.resume();
  t.sound.start(200);
  t.player.hold(false);
  // The sleep timer, or a headset's button.
  t.player.pause();
  t.player.unhold();
  assert.equal(t.player.wanted, false);
});

test("the sleep timer fades out, and what it stopped isn't called a skip", () => {
  const t = set();
  t.player.playList(songs, 0, source);
  t.sound.start(200);
  t.sound.volume = 0.8;
  t.time.now += 5000;
  t.player.setSleep({ kind: "at", at: t.time.now + 20000 });
  t.player.tick();
  assert.equal(t.sound.volume, 0.8, "not yet");
  t.time.now += 15000;
  t.player.tick();
  assert.ok(Math.abs(t.sound.volume - 0.4) < 1e-9, "half way down the last ten seconds");
  t.time.now += 5000;
  t.player.tick();
  assert.equal(t.player.wanted, false);
  assert.equal(t.sound.volume, 0.8, "the volume comes back once paused");
  t.player.playList(songs, 1, source);
  assert.deepEqual(
    t.log.waiting().map((p) => p.endReason),
    ["endedBySystem"],
  );
});

test("an error while paused starts nothing; Play tries the same song again", () => {
  const t = set();
  t.player.playList(songs, 0, source);
  t.sound.start(200);
  t.sound.currentTime = 30;
  t.player.pause();
  const plays = t.sound.plays;
  t.sound.fire("error");
  assert.equal(t.player.current()?.id, "a");
  assert.equal(t.player.wanted, false);
  assert.equal(t.sound.plays, plays, "nothing sounds by itself");
  assert.deepEqual(t.said, []);
  t.player.toggle();
  assert.equal(t.player.wanted, true);
  assert.equal(t.player.current()?.id, "a");
  assert.equal(t.sound.plays, plays + 1);
});
