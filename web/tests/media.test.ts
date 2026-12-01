import assert from "node:assert/strict";
import { test } from "node:test";
import { embyLines, embyLyricStream, jellyfinLines, lineAt } from "../src/media/lyrics";
import { coversOf, itemsIn, songFrom, Song } from "../src/media/model";
import { authValue, MediaServer, passwordSignIn, probe, quickPoll, quickStart, ServerInfo, Session } from "../src/media/server";
import { fakeHttp, song } from "./helpers";

const device = { id: "encore-web-x1", name: "Web player (Chrome)", version: "1.0.0" };
const jellyfin: ServerInfo = { kind: "jellyfin", address: "http://music.local:8096", id: "srv", name: "Home" };
const emby: ServerInfo = { ...jellyfin, kind: "emby" };
const session = (info: ServerInfo): Session => ({ ...info, token: "tok en", userId: "u1", userName: "Sam" });
const cover = (id: string, width: number) => id + "@" + width;

test("a playlist is renamed as each server wants it, and moved on Jellyfin only", async () => {
  const fake = fakeHttp((call) => (call.method === "GET" ? [200, { Id: "pl1", Name: "Old", Overview: "kept" }] : [204]));
  const one = new MediaServer(fake.http, session(jellyfin), device);
  assert.equal(await one.renamePlaylist("pl1", "New"), "done");
  assert.equal(await one.movePlaylistEntry("pl1", "entry2", 0), "done");
  assert.ok(fake.calls[0]?.url.endsWith("/Playlists/pl1"));
  assert.deepEqual(fake.calls[0]?.body, { Name: "New" });
  assert.ok(fake.calls[1]?.url.endsWith("/Playlists/pl1/Items/entry2/Move/0"));
  assert.equal(one.canReorder(), true);
  fake.calls.length = 0;
  const other = new MediaServer(fake.http, session(emby), device);
  assert.equal(other.canReorder(), false);
  assert.equal(await other.renamePlaylist("pl1", "New"), "done");
  assert.ok(fake.calls[0]?.url.endsWith("/emby/Users/u1/Items/pl1"));
  assert.ok(fake.calls[1]?.url.endsWith("/emby/Items/pl1"));
  assert.deepEqual(fake.calls[1]?.body, { Id: "pl1", Name: "New", Overview: "kept" });
  const refusing = new MediaServer(fakeHttp(() => [403]).http, session(jellyfin), device);
  assert.equal(await refusing.renamePlaylist("pl1", "New"), "refused");
});

test("a song from what the server says, and nothing odd gets through", () => {
  const raw = {
    Id: "s1",
    Name: "Paper Lanterns",
    Type: "Audio",
    AlbumId: "al1",
    Album: "Low Tide",
    AlbumArtist: "June Avenue",
    Artists: ["June Avenue", "Mira Vale"],
    AlbumArtists: [{ Id: "ar0", Name: "June Avenue" }],
    RunTimeTicks: 300000000,
    UserData: { IsFavorite: true },
    ProviderIds: { MusicBrainzRecording: "mb" },
  };
  const found = songFrom(raw, cover);
  assert.equal(found.artist, "June Avenue, Mira Vale");
  assert.equal(found.keyArtist, "June Avenue");
  assert.equal(found.ms, 30000);
  assert.equal(found.art, "al1@600");
  assert.equal(found.artistId, "ar0");
  assert.equal(found.mbid, "mb");
  assert.equal(found.favourite, true);
  const items = itemsIn({ Items: [raw, { Id: "../x", Type: "Audio" }, { Id: "ar0", Type: "MusicArtist", Name: "J" }, null] }, cover);
  assert.deepEqual(
    items.map((i) => i.kind),
    ["song", "artist"],
  );
  assert.deepEqual(itemsIn("nonsense", cover), []);
});

test("lyrics from both servers", () => {
  const lines = jellyfinLines({ Lyrics: [{ Text: "one", Start: 10000000 }, { Text: "two", Start: 40000000 }] });
  assert.equal(lineAt(lines, 0), -1);
  assert.equal(lineAt(lines, 1000), 0);
  assert.equal(lineAt(lines, 9000), 1);
  const plain = jellyfinLines({ Lyrics: [{ Text: "words only" }] });
  assert.equal(plain.length, 1);
  assert.equal(lineAt(plain, 5000), -1);
  assert.deepEqual(jellyfinLines({}), []);
  const track = embyLines({ TrackEvents: [{ Text: "a", StartPositionTicks: 0 }, { Text: "b\nc", StartPositionTicks: 20000000 }] });
  assert.deepEqual(track, [{ ms: 0, text: "a" }, { ms: 2000, text: "b c" }]);
  assert.equal(embyLines({ TrackEvents: [{ Text: "a" }] })[0]?.ms, -1);
  const item = { MediaStreams: [{ Type: "Audio", Index: 0 }, { Type: "Subtitle", Index: 1, Codec: "srt" }, { Type: "Subtitle", Index: 2, Codec: "lrc" }] };
  assert.equal(embyLyricStream(item), 2);
  assert.equal(embyLyricStream({}), -1);
});

test("which server answers", async () => {
  const jf = fakeHttp(() => [200, { Id: "srv", ProductName: "Jellyfin Server", ServerName: "Home" }]);
  assert.equal((await probe(jf.http, jellyfin.address)).kind, "jellyfin");
  const em = fakeHttp(() => [200, { Id: "srv", ServerName: "Home", Version: "4.10" }]);
  assert.equal((await probe(em.http, jellyfin.address)).kind, "emby");
  await assert.rejects(probe(fakeHttp(() => [200, { hello: 1 }]).http, jellyfin.address), /isn't a Jellyfin or Emby/);
  await assert.rejects(probe(fakeHttp(() => [0]).http, jellyfin.address), /Nothing answered/);
});

test("signing in sends the right header and keeps no password", async () => {
  assert.equal(authValue(device, ""), 'MediaBrowser Client="Encore", Device="Web%20player%20(Chrome)", DeviceId="encore-web-x1", Version="1.0.0"');
  const fake = fakeHttp(() => [200, { AccessToken: "t1", ServerId: "srv", User: { Id: "u1", Name: "Sam" } }]);
  const made = await passwordSignIn(fake.http, emby, device, "sam", "secret");
  assert.equal(fake.calls[0]?.url, "http://music.local:8096/emby/Users/AuthenticateByName");
  assert.ok(fake.calls[0]?.headers?.["X-Emby-Authorization"]);
  assert.ok(!JSON.stringify(made).includes("secret"));
  await assert.rejects(passwordSignIn(fakeHttp(() => [401]).http, jellyfin, device, "sam", "x"), /didn't accept/);
});

test("Quick Connect: only Jellyfin, waiting until approved", async () => {
  assert.equal(await quickStart(fakeHttp(() => [500]).http, emby, device), null);
  assert.equal(await quickStart(fakeHttp(() => [401]).http, jellyfin, device), null);
  const code = await quickStart(fakeHttp(() => [200, { Code: "482917", Secret: "s e" }]).http, jellyfin, device);
  assert.equal(code?.code, "482917");
  let approved = false;
  const fake = fakeHttp((call) =>
    call.method === "GET" ? [200, { Authenticated: approved }] : [200, { AccessToken: "t", User: { Id: "u1" } }],
  );
  assert.equal(await quickPoll(fake.http, jellyfin, device, "s e"), null);
  assert.ok(fake.calls[0]?.url.endsWith("secret=s%20e"));
  approved = true;
  assert.equal((await quickPoll(fake.http, jellyfin, device, "s e"))?.token, "t");
  await assert.rejects(quickPoll(fakeHttp(() => [404]).http, jellyfin, device, "x"), /run out/);
});

test("each server's own paths", async () => {
  for (const info of [jellyfin, emby]) {
    const fake = fakeHttp(() => [200, { Items: [] }]);
    const server = new MediaServer(fake.http, session(info), device);
    await server.setFavourite("s1", true);
    await server.search("a b");
    const url = new URL(server.streamUrl("s1", ["mp3", "m4a|aac"], false, 1500));
    if (info.kind === "emby") {
      assert.ok(fake.calls[0]?.url.endsWith("/emby/Users/u1/FavoriteItems/s1"));
      assert.equal(url.searchParams.get("api_key"), "tok en");
      assert.equal(url.pathname, "/emby/Audio/s1/universal");
    } else {
      assert.ok(fake.calls[0]?.url.endsWith("/UserFavoriteItems/s1?userId=u1"));
      assert.equal(url.searchParams.get("ApiKey"), "tok en");
    }
    assert.equal(url.searchParams.get("container"), "mp3,m4a|aac");
    assert.equal(url.searchParams.get("startTimeTicks"), "15000000");
    assert.ok(fake.calls[1]?.url.includes("SearchTerm=a%20b"));
    assert.ok(!fake.calls.some((c) => c.url.includes("tok")), "the key stays out of ordinary requests");
    assert.ok(!server.cover("al1", 400).includes("tok"));
  }
});

test("songs by ID keep the order asked for, in batches", async () => {
  const fake = fakeHttp((call) => {
    const ids = (new URL(call.url).searchParams.get("Ids") || "").split(",");
    return [200, { Items: ids.filter((i) => i !== "s3").reverse().map((Id) => ({ Id, Type: "Audio" })) }];
  });
  const server = new MediaServer(fake.http, session(jellyfin), device);
  const wanted = Array.from({ length: 100 }, (_, i) => "s" + i);
  const found = await server.songs(wanted.concat("bad id"));
  assert.equal(fake.calls.length, 2);
  assert.deepEqual(
    found.map((s: Song) => s.id),
    wanted.filter((i) => i !== "s3"),
  );
});

test("a refused sign-in is reported once the server says 401", async () => {
  let out = 0;
  const server = new MediaServer(fakeHttp(() => [401]).http, session(jellyfin), device, () => out++);
  await assert.rejects(server.playlists());
  assert.equal(out, 1);
});

test("a playlist's cover mixes its albums; one album is shown whole", () => {
  const four = ["a", "b", "c", "d", "e"].map((x) => song(x, { albumId: x, art: x }));
  assert.deepEqual(coversOf(four), ["a", "b", "c", "d"]);
  assert.deepEqual(coversOf([song("1", { art: "x" }), song("2", { art: "x" })]), ["x"]);
  assert.deepEqual(coversOf([]), []);
  assert.deepEqual(coversOf([four[0]!, four[0]!, four[1]!]), ["a", "b", "b", "a"]);
  assert.deepEqual(coversOf(four.slice(0, 3)), ["a", "b", "c", "a"]);
});
