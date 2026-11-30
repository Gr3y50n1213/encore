import assert from "node:assert/strict";
import { test } from "node:test";
import { waveShape } from "../src/ui/wave";

const at = (progress: number, risen = 1) => waveShape(400, progress, 1, risen, 0);
const numbers = (path: string) => (path.match(/-?\d+(\.\d+)?/g) || []).map(Number);

test("nothing is drawn before the played part has room: no stub", () => {
  for (const p of [0, 0.01, 0.025]) assert.equal(at(p).played, "");
  assert.ok(at(0).track.startsWith("M10 16L398"));
});

test("the wave lies flat at first and rises as the played part grows", () => {
  const early = at(0.07);
  assert.equal(early.amplitude, 0);
  assert.equal(early.played, "M2 16L20 16");
  const rising = at(0.15);
  assert.ok(rising.amplitude > 0 && rising.amplitude < 3);
  assert.equal(at(0.4).amplitude, 3);
});

test("it settles again before the end, and the track and dot make way", () => {
  assert.ok(at(0.9).amplitude > 0 && at(0.9).amplitude < 3);
  const end = at(1);
  assert.equal(end.amplitude, 0);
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
