// A stand-in Jellyfin server for the simulator runs: Quick Connect, a small made-up
// library, covers, lyrics, silent audio and playback reports. It answers only requests
// signed the way Jellyfin 12 wants them (the Authorization header, or ApiKey on media
// addresses), so a wrongly signed channel shows up in the pictures.
import { createServer } from "node:http";
import { coverFor, wav } from "./fixtures.mjs";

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
  "Northern Window", "Amber Street", "The Long Way", "Porch Light",
];
const words = [
  "We left the porch light burning", "for anyone still out", "paper lanterns on the water",
  "carry every word we doubt", "and the river doesn't answer", "but it takes them all the same",
];

const albums = albumNames.map(([name, a], i) => ({
  Id: `al${i}`, Name: name, Type: "MusicAlbum", AlbumArtist: artists[a][0], ProductionYear: 2016 + (i % 9),
  AlbumArtists: [{ Id: `ar${a}`, Name: artists[a][0] }],
  UserData: { IsFavorite: i % 4 === 0 }, artist: a,
}));
const songs = albums.flatMap((album, i) =>
  Array.from({ length: 9 }, (_, n) => ({
    Id: `s${i}x${n}`, Name: songNames[(i + n) % songNames.length], Type: "Audio", AlbumId: album.Id, Album: album.Name,
    AlbumArtist: album.AlbumArtist, Artists: [album.AlbumArtist], AlbumArtists: album.AlbumArtists,
    IndexNumber: n + 1, RunTimeTicks: 300_000_000,
    UserData: { IsFavorite: (i === 0 && n === 2) || (i + n) % 11 === 5 }, artist: album.artist,
    Genres: [["Indie", "Folk", "Dream pop", "Country", "Ambient"][album.artist]],
    ProviderIds: i === 1 ? { MusicBrainzRecording: "00000000-0000-4000-8000-000000000001" } : {},
  })),
);
const playlists = ["Sunday Morning", "Long Drive", "Rain on Glass"].map((Name, i) => ({ Id: `pl${i}`, Name, Type: "Playlist", UserData: {} }));
const people = artists.map(([Name], i) => ({ Id: `ar${i}`, Name, Type: "MusicArtist", UserData: {} }));
const everything = [...albums, ...songs, ...playlists, ...people];

const strip = ({ artist, ...item }) => item;

export async function startServer(port, requests) {
  const audio = wav(30);
  let polls = 0;
  const server = createServer((req, res) => {
    const url = new URL(req.url, "http://x");
    const path = url.pathname;
    const q = url.searchParams;
    requests.push(`${req.method} ${path}${url.search.replace(/ApiKey=[^&]*/, "ApiKey=…")}`);
    const json = (data, code = 200) => {
      const body = Buffer.from(JSON.stringify(data));
      res.writeHead(code, { "Content-Type": "application/json", "Content-Length": body.length }).end(body);
    };
    const empty = (code = 204) => res.writeHead(code, { "Content-Length": 0 }).end();
    const list = (items) => {
      const from = Number(q.get("StartIndex") ?? 0);
      const to = from + Number(q.get("Limit") ?? 1000);
      json({ Items: items.slice(from, to).map(strip), TotalRecordCount: items.length });
    };

    let match;
    if ((match = /^\/Items\/([\w]+)\/Images\/Primary$/.exec(path))) {
      const item = everything.find((x) => x.Id === match[1]);
      if (!item || item.artist === undefined) return empty(404);
      const body = coverFor(artists[item.artist][1]);
      return res.writeHead(200, { "Content-Type": "image/png", "Content-Length": body.length }).end(body);
    }
    if (/^\/Audio\/[\w]+\/universal$/.test(path)) {
      if (q.get("ApiKey") !== "stand-in-token") return empty(401);
      res.writeHead(200, { "Content-Type": "audio/wav", "Content-Length": audio.length });
      return res.end(req.method === "HEAD" ? undefined : audio);
    }

    const auth = req.headers.authorization ?? "";
    if (!/^MediaBrowser Client="Encore", Device="[^"]+", DeviceId="[^"]+", Version="[^"]+"/.test(auth)) {
      requests.push(`BAD HEADER on ${path}`);
      return empty(401);
    }
    if (path === "/QuickConnect/Initiate" && req.method === "POST") return json({ Secret: "stand-in-secret", Code: "482917", Authenticated: false });
    if (path === "/QuickConnect/Connect") return json({ Authenticated: ++polls >= 2 });
    if (path === "/Users/AuthenticateWithQuickConnect") return json({ AccessToken: "stand-in-token", ServerId: "fakeserver1", User: { Id: "u1", Name: "Sam" } });
    if (path === "/System/Info/Public") return json({ Id: "fakeserver1", ServerName: "Home server", Version: "12.0.0" });
    if (!auth.includes('Token="stand-in-token"')) return empty(401);

    if (path === "/Items") {
      if (q.get("Ids")) return list(q.get("Ids").split(",").map((id) => everything.find((x) => x.Id === id)).filter(Boolean));
      if (q.get("ParentId")) return list(songs.filter((s) => s.AlbumId === q.get("ParentId")));
      if (q.get("AlbumArtistIds")) return list(albums.filter((a) => `ar${a.artist}` === q.get("AlbumArtistIds")));
      const types = (q.get("IncludeItemTypes") ?? "").split(",");
      let found = everything.filter((x) => types.includes(x.Type));
      if (q.get("SearchTerm")) found = found.filter((x) => x.Name.toLowerCase().includes(q.get("SearchTerm").toLowerCase()));
      if (q.get("Filters") === "IsFavorite") found = found.filter((x) => x.UserData.IsFavorite);
      if (q.get("Filters") === "IsPlayed") found = found.filter((x) => x.Id === "s0x1");
      if (q.get("SortBy")?.startsWith("SortName")) found = [...found].sort((a, b) => a.Name.localeCompare(b.Name));
      return list(found);
    }
    if (path === "/Artists/AlbumArtists") return list(people);
    if (/^\/Playlists\/[\w]+\/Items$/.test(path) && req.method === "POST") return empty();
    // The first playlist draws on many albums, the second on one (shown whole), the third
    // on two (a mix of both).
    if (path === "/Playlists/pl1/Items") return list(songs.slice(18, 23));
    if (path === "/Playlists/pl2/Items") return list(songs.slice(0, 12));
    if (/^\/Playlists\/[\w]+\/Items$/.test(path)) return list(songs.filter((_, i) => i % 7 === 0));
    if (/^\/Items\/[\w]+\/InstantMix$/.test(path)) return list(songs.filter((_, i) => i % 5 === 0));
    if (/^\/Audio\/[\w]+\/Lyrics$/.test(path)) {
      if (!path.includes("/s0x")) return empty(404);
      return json({ Lyrics: words.map((Text, i) => ({ Text, Start: i * 40_000_000 })) });
    }
    if (path.startsWith("/Sessions/")) return empty();
    if (path.startsWith("/UserFavoriteItems/")) return json({ IsFavorite: req.method === "POST" });
    return empty(404);
  });
  await new Promise((resolve) => server.listen(port, "127.0.0.1", resolve));
  return server;
}
