// Stand-in servers for the browser tests: a Jellyfin or an Emby with a small made-up
// library, the companion, and the built players over http. Nothing real.
import { createServer } from "node:http";
import { readFile } from "node:fs/promises";
import { dirname, extname, join, normalize } from "node:path";
import { fileURLToPath } from "node:url";
import { recapReply, shownAs, standIn } from "./recap-standin.mjs";
import { coverFor, wav } from "../../tools/roku/sim/fixtures.mjs";

const here = dirname(fileURLToPath(import.meta.url));

const artists = [
  ["June Avenue", [[47, 140, 143], [28, 46, 87], [255, 236, 214]]],
  ["Harbor Lights", [[224, 138, 91], [107, 45, 82], [255, 244, 225]]],
  ["The Quiet Fields", [[111, 174, 121], [29, 59, 51], [236, 245, 225]]],
  ["Mira Vale", [[216, 178, 87], [106, 59, 30], [255, 240, 200]]],
  ["Ode Hall", [[125, 99, 214], [35, 26, 74], [230, 222, 255]]],
];
const albumNames = [
  ["Low Tide", 0], ["Harbor Songs", 1], ["Field Notes", 2], ["Amber Road", 3], ["Glasswork", 4],
  ["Night Ferry", 0], ["Green Room", 1], ["Salt and Pine", 3], ["Quiet Hours", 4], ["Lanterns Live", 0],
  ["North of Here", 2], ["Second Light", 1], ["Slate and Silver", 4], ["Orchard Roads", 3],
];
const songNames = [
  "Paper Lanterns", "Second Summer", "Tidewater", "Hold the Door", "Lighthouse Hours", "Slow Harbor",
  "Northern Window", "Amber Street", "The Long Way",
  // A name that is markup, to be shown as the text it is.
  "<img src=x onerror=window.__broken=1>",
];
const words = [
  "We left the porch light burning", "for anyone still out", "paper lanterns on the water",
  "carry every word we doubt", "and the river doesn't answer", "but it takes them all the same",
];
export const SECONDS = 30;
export const LONG_NAME = "The Longest Evening on the Water, When Every Lantern Came Home Again (Extended Reprise)";

function library() {
  const albums = albumNames.map(([name, a], i) => ({
    Id: `al${i}`, Name: name, Type: "MusicAlbum", AlbumArtist: artists[a][0], ProductionYear: 2016 + (i % 9),
    AlbumArtists: [{ Id: `ar${a}`, Name: artists[a][0] }], UserData: { IsFavorite: i % 4 === 0 }, artist: a,
  }));
  const songs = albums.flatMap((album, i) =>
    Array.from({ length: 10 }, (_, n) => ({
      Id: `s${i}x${n}`, Name: songNames[(i + n) % songNames.length], Type: "Audio", AlbumId: album.Id, Album: album.Name,
      AlbumArtist: album.AlbumArtist, Artists: [album.AlbumArtist], AlbumArtists: album.AlbumArtists, IndexNumber: n + 1,
      RunTimeTicks: SECONDS * 10_000_000, UserData: { IsFavorite: (i === 0 && n === 2) || (i + n) % 11 === 5 },
      artist: album.artist, Genres: [["Indie", "Folk", "Dream pop", "Country", "Ambient"][album.artist]], ProviderIds: {},
    })),
  );
  // One name too long for any player's line.
  songs[10].Name = LONG_NAME;
  const playlists = ["Sunday Morning", "Long Drive", "Rain on Glass"].map((Name, i) => ({ Id: `pl${i}`, Name, Type: "Playlist", UserData: {} }));
  const people = artists.map(([Name], i) => ({ Id: `ar${i}`, Name, Type: "MusicArtist", UserData: {} }));
  return { albums, songs, playlists, people, everything: [...albums, ...songs, ...playlists, ...people] };
}

const strip = ({ artist, ...item }) => item;

function listen(server, port) {
  return new Promise((resolve) => server.listen(port, "127.0.0.1", () => resolve(server)));
}

function cors(res) {
  res.setHeader("Access-Control-Allow-Origin", "*");
  res.setHeader("Access-Control-Allow-Methods", "GET, POST, DELETE");
  res.setHeader("Access-Control-Allow-Headers", "authorization, content-type, x-emby-authorization");
}

function bodyOf(req) {
  return new Promise((resolve) => {
    let text = "";
    req.on("data", (d) => (text += d));
    req.on("end", () => resolve(text === "" ? undefined : JSON.parse(text)));
  });
}

function sound(req, res, audio) {
  const range = /^bytes=(\d+)-(\d*)$/.exec(req.headers.range ?? "");
  const from = range ? Number(range[1]) : 0;
  const to = range && range[2] ? Math.min(Number(range[2]), audio.length - 1) : audio.length - 1;
  const body = audio.subarray(from, to + 1);
  const headers = { "Content-Type": "audio/wav", "Content-Length": body.length, "Accept-Ranges": "bytes" };
  if (range) headers["Content-Range"] = `bytes ${from}-${to}/${audio.length}`;
  res.writeHead(range ? 206 : 200, headers).end(body);
}

/** A stand-in Jellyfin or Emby. `log` gets one entry per request. */
export function mediaServer(kind, port, log) {
  const emby = kind === "emby";
  const { songs, playlists, albums, people, everything } = library();
  const audio = wav(SECONDS);
  const token = `${kind}-stand-in-token`;
  let polls = 0;
  // The first playlist keeps the order it is given.
  const ordered = songs.filter((_, i) => i % 7 === 0).map((s, i) => ({ ...s, PlaylistItemId: `entry${i}` }));
  const server = createServer(async (req, res) => {
    cors(res);
    if (req.method === "OPTIONS") return res.writeHead(204).end();
    const url = new URL(req.url, "http://x");
    let path = url.pathname;
    const q = new Map([...url.searchParams].map(([k, v]) => [k.toLowerCase(), v]));
    const body = await bodyOf(req);
    log.push({ server: kind, method: req.method, path, query: Object.fromEntries(q), body });
    const json = (data, code = 200) => {
      const out = Buffer.from(JSON.stringify(data));
      res.writeHead(code, { "Content-Type": "application/json", "Content-Length": out.length }).end(out);
    };
    const empty = (code = 204) => res.writeHead(code).end();
    const list = (items) => {
      const from = Number(q.get("startindex") ?? 0);
      const to = from + Number(q.get("limit") ?? 1000);
      json({ Items: items.slice(from, to).map(strip), TotalRecordCount: items.length });
    };
    const info = emby
      ? { Id: "fakeemby1", ServerName: "Emby at home", Version: "4.10.2.0" }
      : { Id: "fakeserver1", ServerName: "Home server", Version: "12.0.0", ProductName: "Jellyfin Server" };
    if (path === "/System/Info/Public") return json(info);
    if (emby) {
      if (!path.startsWith("/emby/")) return empty(404);
      path = path.slice(5);
    }

    let match;
    if ((match = /^\/Items\/(\w+)\/Images\/Primary$/.exec(path))) {
      const item = everything.find((x) => x.Id === match[1]);
      // One artist has a photo (a drawn one); the recap's test can take all pictures away.
      const photo = match[1] === "ar0" && item ? shownAs.photo() : null;
      if (shownAs.noArt || (!photo && (!item || item.artist === undefined))) return empty(404);
      const png = photo || coverFor(artists[item.artist][1]);
      return res.writeHead(200, { "Content-Type": "image/png", "Content-Length": png.length }).end(png);
    }
    if (/^\/Audio\/\w+\/universal$/.test(path)) {
      if (q.get(emby ? "api_key" : "apikey") !== token) return empty(401);
      return sound(req, res, audio);
    }

    const auth = req.headers[emby ? "x-emby-authorization" : "authorization"] ?? "";
    if (!/^MediaBrowser Client="Encore", Device="[^"]+", DeviceId="[^"]+", Version="[^"]+"/.test(auth)) {
      log.push({ server: kind, problem: `bad header on ${path}` });
      return empty(401);
    }
    const session = { AccessToken: token, ServerId: info.Id, User: { Id: "u1", Name: "Sam" } };
    if (!emby && path === "/QuickConnect/Initiate") {
      polls = 0;
      return json({ Secret: "stand-in-secret", Code: "482917" });
    }
    if (!emby && path === "/QuickConnect/Connect") return json({ Authenticated: ++polls >= 2 });
    if (!emby && path === "/Users/AuthenticateWithQuickConnect") return json(session);
    if (path === "/Users/AuthenticateByName") return body?.Username === "sam" && body?.Pw === "stand-in-pass" ? json(session) : empty(401);
    if (!auth.includes(`Token="${token}"`)) return empty(401);

    if (path === "/Items") {
      if (q.get("ids")) {
        const found = q.get("ids").split(",").map((id) => everything.find((x) => x.Id === id)).filter(Boolean);
        if (emby && (q.get("fields") ?? "").includes("MediaStreams")) {
          return json({ Items: found.map((s) => ({ ...strip(s), MediaStreams: [{ Type: "Subtitle", Index: 2, Codec: "lrc", IsTextSubtitleStream: true }], MediaSources: [{ Id: `src-${s.Id}` }] })) });
        }
        return list(found);
      }
      if (q.get("parentid")) return list(songs.filter((s) => s.AlbumId === q.get("parentid")));
      if (q.get("albumartistids")) return list(albums.filter((a) => `ar${a.artist}` === q.get("albumartistids")));
      const types = (q.get("includeitemtypes") ?? "").split(",");
      let found = everything.filter((x) => types.includes(x.Type));
      if (q.get("artistids")) found = found.filter((x) => `ar${x.artist}` === q.get("artistids"));
      if (q.get("searchterm")) found = found.filter((x) => x.Name.toLowerCase().includes(q.get("searchterm").toLowerCase()));
      if (q.get("filters") === "IsFavorite") found = found.filter((x) => x.UserData.IsFavorite);
      if (q.get("filters") === "IsPlayed") found = found.filter((x) => x.Id === "s0x1");
      if (q.get("sortby")?.startsWith("SortName")) found = [...found].sort((a, b) => a.Name.localeCompare(b.Name));
      return list(found);
    }
    if (path === "/Artists/AlbumArtists") return list(people);
    if (/^\/Playlists\/\w+\/Items$/.test(path) && req.method === "POST") return empty();
    if (!emby && (match = /^\/Playlists\/(\w+)$/.exec(path)) && req.method === "POST") {
      playlists.find((p) => p.Id === match[1]).Name = body.Name;
      return empty();
    }
    if (emby && (match = /^\/Users\/u1\/Items\/(pl\d)$/.exec(path))) return json(strip(playlists.find((p) => p.Id === match[1])));
    if (emby && (match = /^\/Items\/(pl\d)$/.exec(path)) && req.method === "POST") {
      playlists.find((p) => p.Id === match[1]).Name = body.Name;
      return empty();
    }
    if (!emby && (match = /^\/Playlists\/pl1\/Items\/(\w+)\/Move\/(\d+)$/.exec(path)) && req.method === "POST") {
      const at = ordered.findIndex((s) => s.PlaylistItemId === match[1]);
      if (at < 0) return empty(404);
      ordered.splice(Number(match[2]), 0, ...ordered.splice(at, 1));
      return empty();
    }
    if (path === "/Playlists/pl1/Items" && req.method === "GET") return list(ordered);
    // Rain on Glass draws on two albums, Sunday Morning on one, Long Drive on many.
    if (path === "/Playlists/pl2/Items") return list(songs.slice(0, 14));
    if (path === "/Playlists/pl0/Items" && req.method === "GET") return list(songs.slice(20, 26));
    if (/^\/Playlists\/\w+\/Items$/.test(path)) return list(songs.filter((_, i) => i % 7 === 0));
    if (/^\/Items\/\w+\/InstantMix$/.test(path)) return list(songs.filter((_, i) => i % 5 === 3));
    if (!emby && /^\/Audio\/\w+\/Lyrics$/.test(path)) {
      // One album has no words.
      if (path.includes("/s13x")) return empty(404);
      return json({ Lyrics: words.map((Text, i) => ({ Text, Start: i * 40_000_000 })) });
    }
    if (emby && /^\/Items\/\w+\/src-\w+\/Subtitles\/2\/Stream\.js$/.test(path)) {
      return json({ TrackEvents: words.map((Text, i) => ({ Text, StartPositionTicks: i * 40_000_000 })) });
    }
    if (path.startsWith("/Sessions/")) return empty();
    if (!emby && path.startsWith("/UserFavoriteItems/")) return json({ IsFavorite: req.method === "POST" });
    if (emby && path.startsWith("/Users/u1/FavoriteItems/")) return json({ IsFavorite: req.method === "POST" });
    log.push({ server: kind, problem: `no such path ${path}` });
    return empty(404);
  });
  return listen(server, port);
}

/** A stand-in companion server. */
export function companion(port, log) {
  let turn = 0;
  const server = createServer(async (req, res) => {
    cors(res);
    if (req.method === "OPTIONS") return res.writeHead(204).end();
    const url = new URL(req.url, "http://x");
    const body = await bodyOf(req);
    log.push({ server: "companion", method: req.method, path: url.pathname + url.search, body });
    const json = (data) => res.writeHead(200, { "Content-Type": "application/json" }).end(JSON.stringify(data));
    const pair = () => {
      turn += 1;
      return { device_id: "dev1", access_token: `access${turn}`, refresh_token: `refresh${turn}` };
    };
    if (url.pathname === "/health") return json({ status: "ok", server_version: "1.0.0", core_version: "1" });
    if (url.pathname === "/auth/exchange") return json(pair());
    if (url.pathname === "/auth/refresh") {
      // A test that starts connected brings the seeded key.
      if (body?.refresh_token !== `refresh${turn}` && body?.refresh_token !== standIn.seeded) return res.writeHead(401).end();
      return json(pair());
    }
    if (req.headers.authorization !== `Bearer access${turn}`) return res.writeHead(401).end();
    if (url.pathname === "/tv/plays") return json({ accepted: body.plays.map((p) => p.id), stored: body.plays.length, state: "ok" });
    if (url.pathname === "/tv/mixes") {
      return json({
        state: "ok",
        mixes: [
          { id: "daily-1", title: "Daily mix 1", subtitle: "June Avenue and more", items: ["s0x0", "s5x1", "s9x2", "s2x3"] },
          { id: "daily-2", title: "Daily mix 2", subtitle: "Ode Hall and more", items: ["s4x0", "s8x1", "s12x2"] },
        ],
      });
    }
    const recap = recapReply(url.pathname);
    if (recap) return json(recap);
    if (url.pathname === "/devices/dev1" && req.method === "DELETE") return res.writeHead(204).end();
    return res.writeHead(404).end();
  });
  return listen(server, port);
}

const TYPES = { ".html": "text/html; charset=utf-8", ".js": "text/javascript", ".css": "text/css", ".png": "image/png", ".ttf": "font/ttf", ".webmanifest": "application/manifest+json" };

/** The built players: /web/, /webos/ and /tizen/. */
export function files(port) {
  const root = join(here, "..", "dist");
  const server = createServer(async (req, res) => {
    let path = normalize(decodeURIComponent(new URL(req.url, "http://x").pathname)).replace(/\\/g, "/");
    if (path.endsWith("/")) path += "index.html";
    try {
      const data = await readFile(join(root, path));
      res.writeHead(200, { "Content-Type": TYPES[extname(path)] ?? "application/octet-stream" }).end(data);
    } catch {
      res.writeHead(404).end();
    }
  });
  return listen(server, port);
}
