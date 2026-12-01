// Runs the Roku channel in the BrightScript simulator (brs-node) as the Encore app on a
// phone would drive it, and saves pictures of the screen. A stand-in for the phone's relay
// serves a made-up song, its cover and its details on 127.0.0.1.
//
//   node run.mjs <channel.zip> <out folder> <scenario.json>
//
// A scenario is { "start": {launch parameters}, "steps": [ ... ] }. Steps:
//   { "wait": ms } · { "key": "Play" } · { "input": {parameters} } · { "shot": "name" }
//   { "hold": "Fwd", "ms": 1500 } · { "phone": "gone" } or "back" (the phone stops or
//   starts answering again)
// A shot may say what it must show: "shows": [[x, y, "#rrggbb"], ...], colours at points
// of the 1920x1080 picture. The run fails when one is off. With "within": ms the picture
// is taken again until it matches, for as long as that.
// "/info/own<n>" is a song's details as a phone with the same music server sends them.
// "never" lists pieces of requests that must not have been made, "unsaid" messages the
// channel must not have printed.
// "{relay}" in a parameter becomes the stand-in relay's address. With "server": true the
// stand-in music server runs on 127.0.0.1:18096, where the simulator build "finds" it.
// "companion": true runs a stand-in Encore server on 127.0.0.1:18097 (or "companionPort");
// "listener" is the user a phone's song details name. "expect" lists pieces of requests that must have been made, "said" pieces of the
// channel's own messages. "registry": true keeps what the channel saved for a later run.
import { spawn } from "node:child_process";
import { createWriteStream, existsSync, mkdirSync, readFileSync, renameSync, rmSync } from "node:fs";
import { createServer } from "node:http";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { cover, songs, wav } from "./fixtures.mjs";
import { startCompanion } from "./companion.mjs";
import { startServer } from "./jellyfin.mjs";
import { near, pixels } from "./png.mjs";

const here = path.dirname(fileURLToPath(import.meta.url));
const [zip, outArg, scenarioArg] = process.argv.slice(2);
if (!zip || !outArg || !scenarioArg) throw new Error("usage: node run.mjs <channel.zip> <out> <scenario.json>");
const out = path.resolve(outArg);
mkdirSync(out, { recursive: true });
const scenario = JSON.parse(readFileSync(scenarioArg, "utf8"));
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// --- The stand-in relay: /p/song/<n>, /p/art/<n>, /p/info/<n>, /p/ctl/<command>. ---
const requests = [];
const audio = wav(30);
let gone = false;
const relay = createServer((req, res) => {
  requests.push(`${req.method} ${req.url}`);
  if (gone) return req.socket.destroy();
  const [, pass, kind, arg] = req.url.split("?")[0].split("/");
  const n = Number(arg ?? 0);
  if (pass !== "p") return res.writeHead(404).end();
  if (kind === "art" && songs[n]) {
    const body = cover(n);
    return res.writeHead(200, { "Content-Type": "image/png", "Content-Length": body.length }).end(body);
  }
  const own = kind === "info" ? /^own(\d)$/.exec(arg ?? "") : null;
  if (kind === "info" && (own || songs[n])) {
    const body = Buffer.from(JSON.stringify(own ? ownInfo(Number(own[1])) : songs[n].info));
    return res.writeHead(200, { "Content-Type": "application/json", "Content-Length": body.length }).end(body);
  }
  if (kind === "song" && songs[n]) {
    const range = /^bytes=(\d+)-(\d*)$/.exec(req.headers.range ?? "");
    const from = range ? Number(range[1]) : 0;
    const to = range && range[2] ? Number(range[2]) : audio.length - 1;
    const head = { "Content-Type": "audio/wav", "Accept-Ranges": "bytes", "Content-Length": to - from + 1 };
    if (range) head["Content-Range"] = `bytes ${from}-${to}/${audio.length}`;
    res.writeHead(range ? 206 : 200, head);
    return res.end(req.method === "HEAD" ? undefined : audio.subarray(from, to + 1));
  }
  if (kind === "ctl") return res.writeHead(204).end();
  return res.writeHead(404).end();
});
/** Song `n`'s details with the server's numbers: the queue from it on (queue number 100 + n first). */
function ownInfo(n) {
  const queue = Array.from({ length: 5 }, (_, i) => {
    const s = songs[(n + i) % songs.length];
    return { id: String(100 + n + i), title: s.title, artist: s.artist, ms: 30_000, item: `s0x${n + i}` };
  });
  return { ...songs[n % songs.length].info, listener: scenario.listener, server: "fakeserver1", mode: "off", index: 0, next: queue[1], queue };
}
await new Promise((r) => relay.listen(0, "127.0.0.1", r));
// On the usual port where the TV's own suggestion should find it, with no search.
const companion = scenario.companion ? await startCompanion(scenario.companionPort ?? 18097, requests) : null;
const base = `http://127.0.0.1:${relay.address().port}/p`;
const server = scenario.server ? await startServer(18096, requests) : null;
const fill = (params) =>
  Object.fromEntries(Object.entries(params).map(([k, v]) => [k, String(v).replaceAll("{relay}", base)]));

// --- The simulator, in a pseudo-terminal so it takes Ctrl+S (save the screen). ---
const snapshot = path.join(out, "screen.png");
rmSync(snapshot, { force: true });
const cli = path.join(here, "node_modules", "brs-node", "bin", "brs.cli.js");
const link = Object.entries(fill(scenario.start ?? {}))
  .map(([k, v]) => `${k}=${v}`)
  .join(",");
const args = [process.execPath, cli, path.resolve(zip), "--ecp", "--snapshot", snapshot, "--colors", "0", "--debug"];
if (link) args.push("--deep-link", link);
// The Roku's registry, kept on disk from one run to the next.
if (scenario.registry) args.push("--registry");
const quote = (s) => `'${s.replaceAll("'", `'\\''`)}'`;
const log = createWriteStream(path.join(out, "simulator.log"));
let text = "";
const child = spawn("script", ["-qfec", args.map(quote).join(" "), "/dev/null"], { detached: true });
// A crash stops at the simulator's debugger: ask it where, once, and keep the answer.
let crashed = "";
for (const stream of [child.stdout, child.stderr])
  stream.on("data", (d) => {
    log.write(d);
    text = (text + d).slice(-400_000);
    if (crashed) crashed = (crashed + d).slice(0, 20_000);
    else if (String(d).includes("Brightscript Debugger>")) {
      crashed = text.slice(-6000);
      child.stdin.write("bt\r");
      setTimeout(() => child.stdin.write("var\r"), 700);
    }
  });
let exited = false;
child.on("exit", (code) => {
  exited = true;
  console.log(`simulator exited (${code})`);
});

const ecp = async (route) => {
  try {
    const r = await fetch(`http://127.0.0.1:8060/${route}`, { method: "POST", signal: AbortSignal.timeout(4000) });
    console.log(`ecp ${route.split("?")[0]} -> ${r.status}`);
  } catch (e) {
    console.log(`ecp ${route.split("?")[0]} failed: ${e.cause?.code ?? e.name}`);
  }
};
const shots = [];
/** Saves the screen as `<name>.png`; false when the simulator gave no picture. */
const take = async (name) => {
  rmSync(snapshot, { force: true });
  child.stdin.write("\x13");
  for (let i = 0; i < 40 && !existsSync(snapshot); i++) await sleep(100);
  await sleep(300);
  if (!existsSync(snapshot)) return false;
  renameSync(snapshot, path.join(out, `${name}.png`));
  return true;
};
/** Which of the scenario's colours the saved picture doesn't have. */
const wrong = (name, shows) => {
  const at = pixels(readFileSync(path.join(out, `${name}.png`)));
  return shows.map(([x, y, colour]) => ({ x, y, colour, found: at(x, y) })).filter((p) => !near(p.found, p.colour));
};
const shot = async (name, shows = [], within = 0) => {
  const until = Date.now() + within;
  for (;;) {
    if (!(await take(name))) return console.log(`no picture for ${name}`);
    const off = wrong(name, shows);
    if (off.length && Date.now() < until) {
      await sleep(100);
      continue;
    }
    shots.push(name);
    for (const { x, y, colour, found } of off) {
      console.log(`WRONG PICTURE: ${name} at ${x},${y} should be ${colour}, is ${found}`);
      process.exitCode = 1;
    }
    return;
  }
};

await sleep(6000);
for (const step of scenario.steps ?? []) {
  if (exited || crashed) break;
  if (step.wait) await sleep(step.wait);
  else if (step.key) await ecp(`keypress/${step.key}`);
  else if (step.hold) {
    await ecp(`keydown/${step.hold}`);
    await sleep(step.ms);
    await ecp(`keyup/${step.hold}`);
  } else if (step.phone) gone = step.phone === "gone";
  else if (step.input) await ecp(`input?${new URLSearchParams(fill(step.input))}`);
  else if (step.shot) await shot(step.shot, step.shows, step.within);
}

try {
  process.kill(-child.pid, "SIGKILL");
} catch {}
relay.closeAllConnections();
relay.close();
server?.closeAllConnections();
server?.close();
companion?.closeAllConnections();
companion?.close();
log.end();

if (crashed) {
  console.log("the channel crashed:");
  const plain = crashed.replace(/\x1b\[[0-9;?]*[A-Za-z]/g, "").split(/\r?\n/);
  console.log(plain.filter((l) => /[A-Za-z]{3}/.test(l)).slice(-60).join("\n"));
  process.exitCode = 1;
}
console.log(`pictures: ${shots.join(", ") || "none"}`);
console.log(`requests (${requests.length}):`);
for (const r of [...new Set(requests)].filter((r) => !r.includes("/Images/")).slice(0, 80)) console.log(`  ${r}`);
const said = text.replace(/\x1b\[[0-9;?]*[A-Za-z]/g, "");
for (const wanted of scenario.said ?? [])
  if (!said.includes(wanted)) {
    console.log(`MISSING: the channel never said "${wanted}"`);
    process.exitCode = 1;
  }
for (const unwanted of scenario.unsaid ?? [])
  if (said.includes(unwanted)) {
    console.log(`UNWANTED: the channel said "${unwanted}"`);
    process.exitCode = 1;
  }
for (const wanted of scenario.expect ?? [])
  if (!requests.some((r) => r.includes(wanted))) {
    console.log(`MISSING: no request with "${wanted}"`);
    process.exitCode = 1;
  }
for (const unwanted of scenario.never ?? [])
  if (requests.some((r) => r.includes(unwanted))) {
    console.log(`UNWANTED: a request with "${unwanted}"`);
    process.exitCode = 1;
  }
if (requests.some((r) => r.startsWith("BAD HEADER"))) process.exitCode = 1;
// The channel's own messages and any complaint from the simulator, without the drawn frames.
const lines = text
  .replace(/\x1b\[[0-9;?]*[A-Za-z]/g, "")
  .split(/\r?\n/)
  .filter((l) => /\[encore\]|error|warning|exception|syntax|compile|not (yet )?(implemented|supported)|crash|BrightScript/i.test(l));
console.log(`simulator messages (${lines.length}):`);
for (const l of [...new Set(lines)].slice(-80)) console.log(`  ${l.trim().slice(0, 300)}`);
const wanted = (scenario.steps ?? []).filter((s) => s.shot).length;
if (shots.length < wanted) process.exitCode = 1;
