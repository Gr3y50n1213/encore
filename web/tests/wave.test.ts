import assert from "node:assert/strict";
import { test } from "node:test";
import { waveShape } from "../src/ui/wave";

const at = (progress: number, risen = 1) => waveShape(400, progress, 1, risen, 0);
const numbers = (path: string) => (path.match(/-?\d+(\.\d+)?/g) || []).map(Number);

test("nothing is drawn before the first crest has room: no stub", () => {
  for (const p of [0, 0.01, 0.025, 0.044]) assert.equal(at(p).played, "");
  assert.ok(at(0).track.startsWith("M10 16L398"));
  assert.notEqual(at(0.05).played, "");
});

test("playing, the wave has its full height from the start to the end", () => {
  for (const p of [0.05, 0.07, 0.15, 0.4, 0.9, 0.97, 1]) assert.equal(at(p).amplitude, 3);
  const heights = numbers(at(0.15).played).filter((_, i) => i % 2 === 1);
  assert.ok(Math.max(...heights) > 18 && Math.min(...heights) < 14);
});

test("at the end the track and dot make way", () => {
  const end = at(1);
  assert.equal(end.head, 398);
  assert.equal(end.track, "");
  assert.equal(end.dot, false);
});

test("a gap stays on both sides of the handle", () => {
  for (let p = 0.05; p <= 0.95; p += 0.01) {
    const shape = at(p);
    const played = numbers(shape.played);
    // Round caps reach 2 past a line's end, the handle 2 past its centre.
    assert.ok(Math.abs(shape.head - (played[played.length - 2] as number) - 8) < 0.02);
    if (shape.track) assert.ok(Math.abs((numbers(shape.track)[0] as number) - shape.head - 8) < 0.02);
  }
});

test("paused it is flat; odd values stay inside the bar", () => {
  assert.equal(at(0.5, 0).amplitude, 0);
  assert.equal(at(NaN).head, 2);
  assert.equal(at(7).head, 398);
});
