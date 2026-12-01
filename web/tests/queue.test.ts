import assert from "node:assert/strict";
import { test } from "node:test";
import { Queue } from "../src/player/queue";
import { song } from "./helpers";

const source = { from: "album" as const, context: "al1" };
const ids = (q: Queue) => q.songs.map((s) => s.id).join(" ");
const songs = (n: number) => Array.from({ length: n }, (_, i) => song("s" + i));

/** The same "random" numbers every run. */
function dice(): () => number {
  let x = 7;
  return () => (x = (x * 48271) % 2147483647) / 2147483647;
}

test("next, back, jump, remove and move keep to the coming songs", () => {
  const q = new Queue(dice());
  q.play(songs(4), 1, source);
  assert.equal(q.current()?.id, "s1");
  assert.equal(q.remove(q.songs[0]!.key), false);
  assert.equal(q.remove(q.songs[1]!.key), false);
  assert.equal(q.move(q.songs[2]!.key, -1), false);
  assert.equal(q.move(q.songs[2]!.key, 1), true);
  assert.equal(ids(q), "s0 s1 s3 s2");
  assert.equal(q.remove(q.songs[3]!.key), true);
  assert.equal(q.next(), true);
  assert.equal(q.next(), false);
  assert.equal(q.back(), true);
  assert.equal(q.jump(q.songs[0]!.key), true);
  assert.equal(q.back(), false);
});

test("the same song may wait twice, each under its own name", () => {
  const q = new Queue(dice());
  q.play([song("a"), song("a")], 0, source);
  assert.notEqual(q.songs[0]!.key, q.songs[1]!.key);
});

test("shuffle mixes what is to come and gives the order back", () => {
  const q = new Queue(dice());
  q.play(songs(12), 2, source);
  q.setMode("shuffle");
  assert.equal(q.songs.slice(0, 3).map((s) => s.id).join(" "), "s0 s1 s2");
  assert.notEqual(ids(q), songs(12).map((s) => s.id).join(" "));
  q.setMode("off");
  assert.equal(ids(q), songs(12).map((s) => s.id).join(" "));
});

test("Shuffle on a page starts anywhere, and turning it off restores the page's order", () => {
  const q = new Queue(dice());
  q.playShuffled(songs(8), source);
  assert.equal(q.mode, "shuffle");
  assert.equal(q.at, 0);
  assert.equal(q.songs.length, 8);
  q.setMode("one");
  const rest = q.songs.slice(1).map((s) => Number(s.id.slice(1)));
  assert.deepEqual(rest, rest.slice().sort((a, b) => a - b));
});

test("play next stays next to the current song, also after unshuffling", () => {
  const q = new Queue(dice());
  q.play(songs(4), 1, source);
  q.add([song("n1"), song("n2")], source, "next");
  q.add([song("e")], source, "end");
  assert.equal(ids(q), "s0 s1 n1 n2 s2 s3 e");
  q.setMode("shuffle");
  q.setMode("off");
  assert.equal(ids(q), "s0 s1 n1 n2 s2 s3 e");
});

test("the modes go round", () => {
  const q = new Queue(dice());
  const seen = [q.mode];
  for (let i = 0; i < 5; i++) {
    q.setMode(q.nextMode());
    seen.push(q.mode);
  }
  assert.deepEqual(seen, ["off", "shuffle", "smart", "one", "autoplay", "off"]);
});

test("Smart shuffle suggests a song after every four, and takes them away again", () => {
  const q = new Queue(dice());
  q.play(songs(11), 0, source);
  q.setMode("shuffle");
  const shuffled = ids(q);
  q.setMode("smart");
  assert.equal(ids(q), shuffled, "the shuffled order stays");
  assert.equal(q.wantsSuggestion(), true);
  const pool = { like: [song("x1"), song("x2")], byArtist: [song("s3"), song("x3")], liked: [song("l1")] };
  assert.equal(q.suggest(pool), 2);
  assert.deepEqual(
    q.songs.map((s) => (s.pick ? "+" : "-")).join(""),
    "-----+----+--",
  );
  assert.equal(q.songs[5]!.from, "smartShuffle");
  assert.equal(q.wantsSuggestion(), false);
  assert.equal(q.suggest(pool), 0);
  q.setMode("off");
  assert.equal(ids(q), songs(11).map((s) => s.id).join(" "));
});

test("with fewer than four to come there is nothing to suggest into", () => {
  const q = new Queue(dice());
  q.play(songs(4), 0, source);
  q.setMode("smart");
  assert.equal(q.wantsSuggestion(), false);
  assert.equal(q.suggest({ like: [song("x1")], byArtist: [], liked: [] }), 0);
});

test("Autoplay puts a pick after every two of your own, then picks alone", () => {
  const q = new Queue(dice());
  q.play(songs(5), 0, source);
  q.setMode("autoplay");
  const like = Array.from({ length: 20 }, (_, i) => song("p" + i));
  const picked = q.mix({ like: like.concat(song("s1")), byArtist: [], liked: [song("l0", { genres: ["Folk"] }), song("p0")] });
  assert.equal(picked, 12);
  const order = q.songs.slice(1).map((s) => (s.pick ? "P" : "o")).join("");
  assert.ok(order.startsWith("ooPooP"), order);
  assert.equal(new Set(q.songs.map((s) => s.id)).size, q.songs.length, "no song twice");
  assert.equal(q.songs.find((s) => s.pick)?.from, "autoplay");
  // A top-up goes behind what Autoplay added before.
  const before = ids(q);
  q.mix({ like: [song("t1")], byArtist: [], liked: [] });
  assert.equal(ids(q), before + " t1");
  q.setMode("off");
  assert.equal(ids(q), "s0 s1 s2 s3 s4");
});

test("a pick is by another artist than the song before, where there is one", () => {
  const q = new Queue(dice());
  q.play([song("s", { artist: "A" })], 0, source);
  q.mix({ like: [song("1", { artist: "A" }), song("2", { artist: "B" })], byArtist: [], liked: [] });
  assert.equal(q.songs[1]?.id, "2");
});
