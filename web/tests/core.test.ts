import assert from "node:assert/strict";
import { test } from "node:test";
import { containers, deviceName, keyOf } from "../src/core/platform";
import { companionGuess, normalizeAddress } from "../src/core/url";
import { clockText, query } from "../src/core/util";
import { greeting } from "../src/ui/pages/home";
import { nextSleep, sleepWords } from "../src/ui/pages/sleep";
import { nearest } from "../src/ui/focus";

test("a typed address is put in one shape, and odd ones are refused", () => {
  assert.equal(normalizeAddress(" Music.Local:8096/ "), "http://music.local:8096");
  assert.equal(normalizeAddress("https://example.com/jellyfin/"), "https://example.com/jellyfin");
  assert.equal(normalizeAddress("HTTP://[fd00::1]:8096"), "http://[fd00::1]:8096");
  for (const bad of ["", "ftp://x", "javascript:alert(1)", "http://a b", "http://user@host", "http://host/?q=1", "http://host#x", "host:70000"]) {
    assert.equal(normalizeAddress(bad), "", bad);
  }
});

test("the companion is suggested on the music server's computer", () => {
  assert.equal(companionGuess("http://music.local:8096/jellyfin"), "http://music.local:8097");
  assert.equal(companionGuess("nonsense"), "");
});

test("small helpers", () => {
  assert.equal(clockText(0), "0:00");
  assert.equal(clockText(245000), "4:05");
  assert.equal(clockText(3723000), "1:02:03");
  assert.equal(query({ a: "x y&z", b: 2, c: undefined, d: false }), "a=x%20y%26z&b=2&d=false");
  assert.equal(greeting(6), "Good morning");
  assert.equal(greeting(13), "Good afternoon");
  assert.equal(greeting(2), "Good evening");
});

test("the remotes' Back keys and media keys", () => {
  assert.equal(keyOf(461, true), "back");
  assert.equal(keyOf(10009, true), "back");
  assert.equal(keyOf(8, true), "back");
  assert.equal(keyOf(8, false), undefined);
  assert.equal(keyOf(27, false), "back");
  assert.equal(keyOf(10252, true), "toggle");
  assert.equal(keyOf(415, true), "play");
  assert.equal(keyOf(10233, true), "next");
  assert.equal(keyOf(65, true), undefined);
});

test("what plays as it is, and the device's name", () => {
  assert.ok(containers("webos", () => false).includes("flac"));
  assert.deepEqual(containers("web", () => false), ["mp3"]);
  assert.deepEqual(containers("web", (t) => t === "audio/mpeg" || t === "audio/flac"), ["mp3", "flac"]);
  assert.equal(deviceName("tizen", ""), "Samsung TV");
  assert.equal(deviceName("web", "Mozilla/5.0 Chrome/120.0 Safari/537.36"), "Web player (Chrome)");
});

test("the sleep timer goes round", () => {
  let now = nextSleep({ kind: "off" }, 0);
  assert.deepEqual(now, { kind: "at", at: 900000 });
  assert.equal(sleepWords(now, 0), "Sleep timer: 15:00");
  for (const minutes of [30, 45, 60]) {
    now = nextSleep(now, 0);
    assert.deepEqual(now, { kind: "at", at: minutes * 60000 });
  }
  now = nextSleep(now, 0);
  assert.deepEqual(now, { kind: "end" });
  assert.deepEqual(nextSleep(now, 0), { kind: "off" });
});

test("the arrows find the nearest thing that way", () => {
  const box = (left: number, top: number, w = 100, h = 100) => ({ left, top, right: left + w, bottom: top + h });
  const from = box(200, 200);
  const others = [box(320, 200), box(440, 200), box(200, 320), box(320, 320), box(20, 210, 100, 40), box(200, 80)];
  assert.equal(nearest(from, others, "right"), 0);
  assert.equal(nearest(from, others, "down"), 2);
  assert.equal(nearest(from, others, "left"), 4);
  assert.equal(nearest(from, others, "up"), 5);
  assert.equal(nearest(box(440, 200), [box(0, 0)], "right"), -1);
});
