import assert from "node:assert/strict";
import { test } from "node:test";
import { Companion } from "../src/companion/companion";
import { memoryStore } from "../src/core/storage";
import { PlayLog } from "../src/history/playlog";
import * as words from "../src/recap/model";
import { askFor, finishedFrom, pagesOf, Recap, recapFrom, segments } from "../src/recap/model";
import { collage, mosaic, wave } from "../src/recap/shapes";
import { contrast, DEFAULTS, fromHex, labOf, MIN_CONTRAST, rgb, Role, screenTones, Seed, seed, seedOf, toneColour, tonesOf, WHITE, yearColours } from "../src/recap/tones";
import { layoutFor } from "../src/ui/recap/story";
import { fakeHttp } from "./helpers";

const answer = {
  state: "ok",
  recap: {
    year: 2026,
    kind: "full",
    soFar: true,
    countedThroughUtcMs: Date.UTC(2026, 10, 30, 12),
    colours: ["#eb77b3", "red", "#2f5b9c"],
    artist: { name: "June Avenue", plays: 248, listenedMs: 46800000, item: "s1", song: "s1", seconds: 7 },
    songs: {
      seconds: 9,
      snippetStartMs: 6000,
      top: [
        { item: "s1", title: "Paper Lanterns", artist: "June Avenue", plays: 82 },
        { item: "s2", title: "Tidewater", artist: "Harbor Lights", plays: 60 },
      ],
    },
    album: { name: "Low Tide", artist: "June Avenue", plays: 140, listenedMs: 25200000, playThroughs: 14, item: "s3", song: "s3", seconds: 7 },
    time: { minutes: 22326, peakHour: 22, peakPart: "lateNight", seconds: 7 },
    playlist: { title: "Your Top Songs 2026", items: ["s1", "s2", "s3", "../no"] },
  },
};

const recap = (): Recap => recapFrom(answer) as Recap;
const kinds = (r: Recap) => pagesOf(r).map((p) => p.kind);

test("the screens come in their order, each only with its data", () => {
  const full = recap();
  assert.deepEqual(kinds(full), ["welcome", "artist", "songs", "album", "minutes", "share", "playlist"]);
  assert.deepEqual(full.colours, ["#eb77b3", "#2f5b9c"]);
  assert.deepEqual(full.playlist!.items, ["s1", "s2", "s3"]);
  const short = recapFrom({ recap: { year: 2026, songs: answer.recap.songs } }) as Recap;
  assert.deepEqual(kinds(short), ["welcome", "songs", "share"]);
  const listOnly = recapFrom({ recap: { year: 2026, playlist: answer.recap.playlist } }) as Recap;
  assert.deepEqual(kinds(listOnly), ["welcome", "playlist"]);
  // Nothing a screen shows, no recap at all, or an answer that isn't one.
  assert.equal(recapFrom({ state: "ok", recap: { year: 2026 } }), undefined);
  assert.equal(recapFrom({ state: "private" }), undefined);
  assert.equal(recapFrom({ recap: { year: 1, songs: answer.recap.songs } }), undefined);
  assert.equal(recapFrom("<html>"), undefined);
  // A song whose item could go into an address as something else is left out.
  assert.equal(recapFrom({ recap: { year: 2026, artist: { name: "A", item: "a/b" } } }), undefined);
});

test("the bar shows the timed screens and Share, where the story is finished", () => {
  const pages = pagesOf(recap());
  assert.deepEqual(segments(pages), [1, 2, 3, 4, 5]);
  assert.equal(finishedFrom(pages), 5);
  assert.deepEqual(pages.map((p) => p.seconds), [0, 7, 9, 7, 7, 0, 0]);
  assert.equal(words.cardSeconds(0), 6);
  assert.equal(words.cardSeconds(60), 9);
});

test("a tap on the left 35 % goes back, and the first 300 ms count for nothing", () => {
  assert.equal(words.tapZone(0, 1000), "back");
  assert.equal(words.tapZone(349, 1000), "back");
  assert.equal(words.tapZone(350, 1000), "forward");
  assert.equal(words.tapZone(10, 0), "forward");
  assert.equal(words.tapCounts(299), false);
  assert.equal(words.tapCounts(300), true);
});

test("it goes on where it was left for 30 days", () => {
  const day = 86400000;
  const now = 100 * day;
  assert.equal(words.resumeIndex(4, now - day, now, false, 7), 4);
  assert.equal(words.resumeIndex(4, now - 31 * day, now, false, 7), 0);
  assert.equal(words.resumeIndex(4, now - day, now, true, 7), 0);
  assert.equal(words.resumeIndex(9, now, now, false, 3), 2);
  assert.equal(words.resumeIndex(3, now + day, now, false, 7), 0);
  assert.equal(words.resumeIndex(3, now, now, false, 0), 0);
});

test("a screen's song, where it starts and how loud", () => {
  const r = recap();
  assert.deepEqual(askFor(r, "artist"), { item: "s1", startMs: -1 });
  assert.deepEqual(askFor(r, "songs"), { item: "s1", startMs: 6000 });
  assert.deepEqual(askFor(r, "album"), { item: "s3", startMs: -1 });
  for (const quiet of ["welcome", "minutes", "share", "playlist"] as const) assert.equal(askFor(r, quiet), null);
  // An artist or album with none of its songs among the year's ranked ones is quiet.
  const found = recapFrom({ recap: { year: 2026, artist: { name: "A", item: "s9" }, album: { name: "B", item: "s9", song: "a/b" } } })!;
  assert.deepEqual([found.artist!.song, found.album!.song], ["", ""]);
  assert.equal(askFor(found, "artist"), null);
  assert.equal(askFor(found, "album"), null);
  assert.equal(words.tight("June Avenue · Βήτα"), true);
  assert.equal(words.tight("星の港"), false);
  assert.equal(words.snippetStart(6000, 30000), 6000);
  assert.equal(words.snippetStart(-1, 200000), 60000);
  assert.equal(words.snippetStart(40000, 30000), 9000);
  assert.equal(words.snippetLevel(0), 0);
  assert.equal(words.snippetLevel(200), 0.5);
  assert.equal(words.snippetLevel(5000), 1);
  assert.equal(words.snippetLevel(11800), 0.5);
  assert.equal(words.snippetLevel(12000), 0);
});

test("the words are the apps' words", () => {
  const r = recap();
  assert.equal(words.mark(r), "’26");
  assert.equal(words.welcomeNote(r), "So far, to Nov 30");
  assert.equal(words.welcomeNote({ ...r, soFar: false, since: "2026-06-14" }), "Since Jun 14");
  assert.equal(words.welcomeNote({ ...r, soFar: false }), "");
  assert.deepEqual(words.artistChips(r.artist!), ["13 hours", "248 plays"]);
  assert.equal(words.listened(60000), "1 minute");
  assert.equal(words.playsWords(1), "1 play");
  assert.deepEqual(words.albumBadge(r.album!), ["14×", ""]);
  assert.deepEqual(words.albumBadge({ ...r.album!, playThroughs: 0 }), ["140", "plays"]);
  assert.equal(words.albumSecond(r.album!), "front to back, 14 times");
  assert.equal(words.albumSecond({ ...r.album!, playThroughs: 0 }), "7 hours");
  assert.equal(words.albumBadgeSays({ ...r.album!, playThroughs: 1 }), "Played start to finish once");
  assert.equal(words.minutesLine(r.time!), "15 whole days, mostly around 10 pm");
  assert.equal(words.minutesLine({ minutes: 130, peakHour: -1, peakPart: "morning", seconds: 7 }), "2 hours, mostly in the morning");
  assert.equal(words.minutesLine({ minutes: 20, peakHour: 0, peakPart: "", seconds: 7 }), "Mostly around 12 am");
  assert.equal(words.minutesLine({ minutes: 20, peakHour: -1, peakPart: "", seconds: 7 }), "");
  assert.equal(words.playlistLine([3600000, 600000]), "2 songs · 1 h 10 min");
  assert.equal(words.playlistLine([60000, 0]), "2 songs");
  assert.equal(words.playlistLine([60000]), "1 song · 1 min");
  assert.equal(words.playlistButton(r), "Your ’26 playlist");
  assert.equal(words.playlistTitle(r), "Your Top Songs 2026");
  assert.equal(words.pictureLabel(r, "minutes"), "My time with music · ’26");
  assert.equal(words.dayName("not a day"), "not a day");
});

// --- Colours: the same checks as Android's RecapRulesTest. ---

function fromHsl(h: number, s: number, l: number): number {
  const c = (1 - Math.abs(2 * l - 1)) * s;
  const hp = h / 60;
  const x = c * (1 - Math.abs((hp % 2) - 1));
  const [r, g, b] = hp < 1 ? [c, x, 0] : hp < 2 ? [x, c, 0] : hp < 3 ? [0, c, x] : hp < 4 ? [0, x, c] : hp < 5 ? [x, 0, c] : [c, 0, x];
  const m = l - c / 2;
  const part = (v: number) => Math.floor((v + m) * 255 + 0.5);
  return rgb(part(r!), part(g!), part(b!));
}

function seeds(): Seed[] {
  const all: Seed[] = [];
  for (let h = 0; h < 360; h += 12) all.push(seed(fromHsl(h, 1, 0.5)), seed(fromHsl(h, 0.6, 0.15)), seed(fromHsl(h, 0.5, 0.85)));
  [0x000000, WHITE, 0x808080, 0x030204, 0xfefdf8].concat(DEFAULTS).forEach((c) => all.push(seed(c)));
  all.push(seed(fromHsl(0, 1, 0.5), fromHsl(120, 1, 0.5)));
  return all;
}

test("contrast is measured the WCAG way, and a tone keeps its lightness at any hue", () => {
  assert.ok(Math.abs(contrast(WHITE, 0) - 21) < 0.01);
  assert.ok(Math.abs(contrast(0x777777, 0x777777) - 1) < 0.0001);
  for (const tone of [10, 25, 50, 82, 91]) {
    for (let hue = 0; hue < 360; hue += 15) assert.ok(Math.abs(labOf(toneColour(tone, 80, hue)).tone - tone) <= 1, `tone ${tone} hue ${hue}`);
  }
  assert.equal(toneColour(100, 0, 0), WHITE);
});

test("every screen's colours read whatever the art", () => {
  for (const s of seeds()) {
    const t = tonesOf(s);
    const where = "seed " + s.main.toString(16);
    for (const ground of [t.ground, t.container, t.containerHigh]) {
      assert.ok(contrast(t.text, ground) >= MIN_CONTRAST, "text, " + where);
      assert.ok(contrast(WHITE, ground) >= MIN_CONTRAST, "title, " + where);
      assert.ok(contrast(t.accent, ground) >= MIN_CONTRAST, "accent, " + where);
      // A share picture's first line is in the badge's colour.
      assert.ok(contrast(t.badge, ground) >= MIN_CONTRAST, "label, " + where);
    }
    assert.ok(contrast(t.onAccent, t.accent) >= MIN_CONTRAST, "on accent, " + where);
    assert.ok(contrast(t.onAccent, WHITE) >= MIN_CONTRAST, "number badge, " + where);
    assert.ok(contrast(t.onSoft, t.soft) >= MIN_CONTRAST, "on soft, " + where);
    assert.ok(contrast(t.onBadge, t.badge) >= MIN_CONTRAST, "on badge, " + where);
    // The progress bar stands off what is still to come.
    assert.ok(contrast(t.accent, t.track) >= 3, "progress, " + where);
  }
});

test("the colours are the same numbers as Android's", () => {
  // RecapTones.of(RecapSeed(0xFF7C5CD6)): the ground at tone 10, the accent at tone 82.
  const t = tonesOf(seed(0x7c5cd6));
  assert.ok(Math.abs(labOf(t.ground).tone - 10) < 1);
  assert.ok(Math.abs(labOf(t.accent).tone - 82) < 1);
  assert.ok(Math.abs(labOf(t.accent).hue - labOf(0x7c5cd6).hue) < 3);
});

test("grey art gives grey screens, and a picture leads with its colour", () => {
  const grey = tonesOf(seed(0x808080));
  for (const c of [grey.ground, grey.container, grey.accent, grey.text, grey.badge]) assert.ok(labOf(c).chroma < 3);
  const dull = 0x202020;
  const red = 0xd83020;
  const blue = 0x2050d0;
  const pixels: number[] = [];
  for (let i = 0; i < 100; i++) pixels.push(i < 60 ? dull : i < 85 ? red : blue);
  const found = seedOf(pixels)!;
  assert.ok(Math.abs(labOf(found.main).hue - labOf(red).hue) < 8);
  assert.ok(Math.abs(labOf(found.second).hue - labOf(blue).hue) < 8);
  const plain = seedOf(pixels.map((_, i) => (i % 2 ? dull : WHITE)))!;
  assert.ok(labOf(plain.main).chroma < 3);
  assert.equal(plain.second, -1);
  assert.equal(seedOf([]), undefined);
});

test("screens without a picture take the year's colours, a hue apart", () => {
  const year = yearColours(["#eb77b3", "#1d1a1e", "#2f5b9c"]);
  assert.equal(year[0], fromHex("#eb77b3"));
  assert.equal(year[1], fromHex("#2f5b9c"));
  assert.deepEqual(yearColours([]), DEFAULTS);
  const hue = (role: Role) => labOf(screenTones([], role).accent).hue;
  const apart = (a: number, b: number) => Math.min(Math.abs(a - b), 360 - Math.abs(a - b));
  for (const role of ["artist", "songs", "album"] as const) assert.ok(apart(hue(role), hue("welcome")) > 30, role);
  assert.deepEqual(screenTones([], "artist", seed(0x2050d0)), tonesOf(seed(0x2050d0)));
});

test("the shapes stay inside their room", () => {
  for (const [w, h] of [[390, 500], [800, 200], [150, 700]] as const) {
    const four = collage(w, h).pieces;
    const tiles = mosaic(w, h, 12, 4, 1);
    for (const p of four.concat(tiles)) assert.ok(p.x >= -0.01 && p.y >= -0.01 && p.x + p.w <= w + 0.01 && p.y + p.h <= h + 0.01, `${w}x${h}`);
  }
  assert.equal(mosaic(300, 200, 10, 1, 1).length, 1);
  assert.equal(mosaic(300, 200, 10, 2, 1).length, 2);
  assert.equal(mosaic(300, 200, 10, 3, 1).length, 3);
  assert.equal(mosaic(300, 200, 10, 0, 1).length, 4);
  assert.equal(wave(100, 0, 7, 3, 18, 4, 0).played, "");
  assert.ok(wave(100, 0.5, 7, 3, 18, 4, 0).rest.startsWith("M54 7"));
  assert.equal(wave(100, 1, 7, 3, 18, 4, 0).rest, "");
});

test("one column on a phone, two panes on wide windows and TVs", () => {
  assert.deepEqual(layoutFor(390, 844, false), { wide: false, unit: 1 });
  assert.equal(layoutFor(768, 1024, false).wide, false);
  assert.equal(layoutFor(768, 1024, false).unit, 1.35);
  assert.equal(layoutFor(1280, 800, false).wide, true);
  assert.equal(layoutFor(844, 390, false).unit, 0.75);
  assert.deepEqual(layoutFor(1920, 1080, true), { wide: true, unit: 2 });
});

test("the card asks for the newest year, and nothing shows when it can't", async () => {
  const asked: string[] = [];
  let years: unknown = { state: "ok", years: [2026, 2025] };
  let status = 200;
  const fake = fakeHttp((call) => {
    asked.push(call.url.replace("http://c", ""));
    if (call.url.indexOf("/auth/") >= 0) return [200, { access_token: "a", refresh_token: "r" }];
    if (call.url.indexOf("/tv/recap/") >= 0) return [200, answer];
    return [status, years];
  });
  const store = memoryStore();
  const clock = { now: () => 0, steady: () => 0, utcOffsetMinutes: () => 0 };
  const companion = new Companion(fake.http, store, new PlayLog(store, "x", clock, () => false));
  assert.equal(await companion.recap(), undefined);
  assert.deepEqual(asked, [], "not connected: nothing is asked");
  store.set("companion", JSON.stringify({ url: "http://c", refresh: "r", device: "d" }));
  assert.equal((await companion.recap())!.year, 2026);
  assert.deepEqual(asked.slice(-2), ["/tv/recap", "/tv/recap/2026"]);
  years = { state: "recapOff", years: [] };
  assert.equal(await companion.recap(), undefined);
  assert.equal(asked[asked.length - 1], "/tv/recap");
  // An older server has no such route: Settings still says what it said.
  status = 404;
  assert.equal(await companion.recap(), undefined);
  assert.equal(companion.state, "");
});
