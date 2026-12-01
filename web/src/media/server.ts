// The music server: Jellyfin, or Emby, which speaks the API Jellyfin was forked from
// (core/encore-sources/src/jellyfin, ADR core-0022). Browsing, covers, streams, lyrics,
// favourites and playback reports go straight to it.
import { Http, Reply } from "../core/http";
import { list, num, obj, Params, query, str } from "../core/util";
import { embyLines, embyLyricStream, jellyfinLines, Line } from "./lyrics";
import { Item, itemsIn, Song, songsOnly, validId } from "./model";

export type Kind = "jellyfin" | "emby";

export interface ServerInfo {
  kind: Kind;
  /** The address as normalized. */
  address: string;
  id: string;
  name: string;
}

export interface Session extends ServerInfo {
  token: string;
  userId: string;
  userName: string;
}

export interface Device {
  /** Random, made once; nothing personal. */
  id: string;
  name: string;
  version: string;
}

export class ServerError extends Error {
  readonly status: number;
  constructor(status: number, message: string) {
    super(message);
    this.status = status;
    // Extending Error needs this once lowered to ES5 (every engine the player supports
    // has it).
    (Object as unknown as { setPrototypeOf(o: object, p: object): void }).setPrototypeOf(this, ServerError.prototype);
  }
}

/** The words of a failure, for the screen. */
export function saidBy(error: unknown): string {
  return error instanceof Error && error.message ? error.message : "That didn't work.";
}

export function authValue(device: Device, token: string): string {
  const quoted = (key: string, value: string) => key + '="' + encodeURIComponent(value) + '"';
  const parts = [quoted("Client", "Encore"), quoted("Device", device.name), quoted("DeviceId", device.id), quoted("Version", device.version)];
  if (token !== "") parts.push(quoted("Token", token));
  return "MediaBrowser " + parts.join(", ");
}

/** The API's root: Emby serves it under `/emby`, and a proxy may pass only that. */
export function apiRoot(kind: Kind, address: string): string {
  return kind === "emby" && !/\/emby$/i.test(address) ? address + "/emby" : address;
}

function authHeaders(kind: Kind, device: Device, token: string): { [name: string]: string } {
  const headers: { [name: string]: string } = {};
  headers[kind === "emby" ? "X-Emby-Authorization" : "Authorization"] = authValue(device, token);
  return headers;
}

/** What `/System/Info/Public` says is there. */
export function probe(http: Http, address: string): Promise<ServerInfo> {
  return http({ method: "GET", url: address + "/System/Info/Public" }).then((reply) => {
    if (reply.status === 0) throw new ServerError(0, "Nothing answered at that address.");
    const info = obj(reply.data);
    const product = str(info.ProductName).toLowerCase();
    const id = str(info.Id);
    // Emby names no product: an ID and a server name are the least it sends.
    let kind: Kind | "" = "";
    if (product.indexOf("jellyfin") >= 0) kind = "jellyfin";
    else if (product.indexOf("emby") >= 0 || (product === "" && str(info.ServerName) !== "")) kind = "emby";
    if (!reply.ok || id === "" || kind === "") throw new ServerError(reply.status, "That isn't a Jellyfin or Emby server.");
    return { kind: kind, address: address, id: id, name: str(info.ServerName) || "Music server" };
  });
}

function sessionFrom(info: ServerInfo, data: unknown): Session {
  const result = obj(data);
  const user = obj(result.User);
  const token = str(result.AccessToken);
  const userId = str(user.Id);
  if (token === "" || !validId(userId)) throw new ServerError(200, "The server's answer had no sign-in in it.");
  return {
    kind: info.kind,
    address: info.address,
    id: str(result.ServerId) || info.id,
    name: info.name,
    token: token,
    userId: userId,
    userName: str(user.Name),
  };
}

/** Sign in with a password, which is sent once and never kept. */
export function passwordSignIn(http: Http, info: ServerInfo, device: Device, user: string, password: string): Promise<Session> {
  return http({
    method: "POST",
    url: apiRoot(info.kind, info.address) + "/Users/AuthenticateByName",
    headers: authHeaders(info.kind, device, ""),
    body: { Username: user, Pw: password },
  }).then((reply) => {
    if (reply.status === 401 || reply.status === 403) throw new ServerError(reply.status, "The server didn't accept that name and password.");
    if (!reply.ok) throw new ServerError(reply.status, "Signing in didn't work.");
    return sessionFrom(info, reply.data);
  });
}

export interface QuickCode {
  code: string;
  secret: string;
}

/** Ask for a Quick Connect code; nothing (null) when the server has none (Emby, or off). */
export function quickStart(http: Http, info: ServerInfo, device: Device): Promise<QuickCode | null> {
  if (info.kind === "emby") return Promise.resolve(null);
  return http({ method: "POST", url: info.address + "/QuickConnect/Initiate", headers: authHeaders(info.kind, device, "") }).then((reply) => {
    const code = str(obj(reply.data).Code);
    const secret = str(obj(reply.data).Secret);
    return reply.ok && code !== "" && secret !== "" ? { code: code, secret: secret } : null;
  });
}

/** Whether the code has been approved: the session if so, null while waiting. A code the
 *  server no longer knows is an error. */
export function quickPoll(http: Http, info: ServerInfo, device: Device, secret: string): Promise<Session | null> {
  const headers = authHeaders(info.kind, device, "");
  return http({ method: "GET", url: info.address + "/QuickConnect/Connect?" + query({ secret: secret }), headers: headers }).then((reply) => {
    if (reply.status === 404 || reply.status === 400) throw new ServerError(reply.status, "That code has run out.");
    if (!reply.ok || obj(reply.data).Authenticated !== true) return null;
    return http({ method: "POST", url: info.address + "/Users/AuthenticateWithQuickConnect", headers: headers, body: { Secret: secret } }).then((done) => {
      if (!done.ok) throw new ServerError(done.status, "Signing in didn't work.");
      return sessionFrom(info, done.data);
    });
  });
}

export type Edit = "done" | "refused" | "failed";

export interface Page {
  items: Item[];
  total: number;
}

export type Tab = "albums" | "artists" | "playlists" | "songs" | "favourites";

export const PAGE = 96;

const SONG_FIELDS = "Genres,ProviderIds";

export class MediaServer {
  private readonly root: string;

  constructor(
    private readonly http: Http,
    readonly session: Session,
    private readonly device: Device,
    /** Called once the server no longer accepts the sign-in. */
    private readonly onSignedOut: () => void = () => undefined,
  ) {
    this.root = apiRoot(session.kind, session.address);
  }

  private call(method: "GET" | "POST" | "DELETE", path: string, body?: unknown): Promise<Reply> {
    const headers = authHeaders(this.session.kind, this.device, this.session.token);
    return this.http({ method: method, url: this.root + path, headers: headers, body: body }).then((reply) => {
      if (reply.status === 401) this.onSignedOut();
      return reply;
    });
  }

  private get(path: string): Promise<unknown> {
    return this.call("GET", path).then((reply) => {
      if (!reply.ok) {
        const why = reply.status === 0 ? "The music server doesn't answer." : "The music server said no (" + reply.status + ").";
        throw new ServerError(reply.status, why);
      }
      return reply.data;
    });
  }

  readonly cover = (id: string, width: number): string =>
    id === "" ? "" : this.root + "/Items/" + encodeURIComponent(id) + "/Images/Primary?maxWidth=" + width + "&quality=90";

  private page(path: string, params: Params): Promise<Page> {
    params.userId = this.session.userId;
    return this.get(path + "?" + query(params)).then((data) => {
      const items = itemsIn(data, this.cover);
      return { items: items, total: num(obj(data).TotalRecordCount) || items.length };
    });
  }

  private find(params: Params): Promise<Item[]> {
    params.Fields = SONG_FIELDS;
    return this.page("/Items", params).then((p) => p.items);
  }

  lastPlayed(): Promise<Song | undefined> {
    const params = { Recursive: true, IncludeItemTypes: "Audio", Filters: "IsPlayed", SortBy: "DatePlayed", SortOrder: "Descending", Limit: 1 };
    return this.find(params).then((items) => songsOnly(items)[0]);
  }

  recentAlbums(): Promise<Item[]> {
    return this.find({ Recursive: true, IncludeItemTypes: "MusicAlbum", SortBy: "DateCreated,SortName", SortOrder: "Descending", Limit: 18 });
  }

  favouriteAlbums(): Promise<Item[]> {
    return this.find({ Recursive: true, IncludeItemTypes: "MusicAlbum", Filters: "IsFavorite", SortBy: "SortName", Limit: 40 });
  }

  playlists(): Promise<Item[]> {
    return this.find({ Recursive: true, IncludeItemTypes: "Playlist", SortBy: "SortName", Limit: 200 });
  }

  library(tab: Tab, from: number): Promise<Page> {
    if (tab === "artists") return this.page("/Artists/AlbumArtists", { SortBy: "SortName", Recursive: true, Limit: PAGE, StartIndex: from });
    const types = { albums: "MusicAlbum", playlists: "Playlist", songs: "Audio", favourites: "MusicAlbum,Audio" };
    return this.page("/Items", {
      Recursive: true,
      Limit: PAGE,
      StartIndex: from,
      SortBy: "SortName",
      Fields: SONG_FIELDS,
      IncludeItemTypes: types[tab],
      Filters: tab === "favourites" ? "IsFavorite" : undefined,
    });
  }

  search(text: string): Promise<Item[]> {
    return this.find({ Recursive: true, IncludeItemTypes: "MusicArtist,MusicAlbum,Audio", Limit: 40, SearchTerm: text });
  }

  albumSongs(id: string): Promise<Song[]> {
    return this.find({ ParentId: id, SortBy: "ParentIndexNumber,IndexNumber,SortName" }).then(songsOnly);
  }

  artistAlbums(id: string): Promise<Item[]> {
    return this.find({ Recursive: true, IncludeItemTypes: "MusicAlbum", AlbumArtistIds: id, SortBy: "ProductionYear,SortName" });
  }

  artistSongs(id: string, limit: number): Promise<Song[]> {
    return this.find({ Recursive: true, IncludeItemTypes: "Audio", ArtistIds: id, SortBy: "Random", Limit: limit }).then(songsOnly);
  }

  playlistSongs(id: string): Promise<Song[]> {
    return this.page("/Playlists/" + encodeURIComponent(id) + "/Items", { Fields: SONG_FIELDS }).then((p) => songsOnly(p.items));
  }

  /** The songs with these IDs, in this order; those the server no longer has are left out. */
  songs(ids: string[]): Promise<Song[]> {
    const wanted = ids.filter(validId);
    const batches: string[][] = [];
    for (let i = 0; i < wanted.length; i += 80) batches.push(wanted.slice(i, i + 80));
    return Promise.all(batches.map((batch) => this.find({ Ids: batch.join(",") }))).then((found) => {
      const byId: { [id: string]: Song } = {};
      found.forEach((items) => songsOnly(items).forEach((s) => (byId["=" + s.id] = s)));
      const out: Song[] = [];
      wanted.forEach((id) => {
        const song = byId["=" + id];
        if (song) out.push(song);
      });
      return out;
    });
  }

  /** The server's ID of the artist `name`, as a song credits them; "" when it doesn't. */
  creditedArtist(songId: string, name: string): Promise<string> {
    const wanted = name.trim().toLowerCase();
    return this.get("/Items?" + query({ userId: this.session.userId, Ids: songId })).then((data) => {
      const item = obj(list(obj(data).Items)[0]);
      const credits = list(item.ArtistItems).concat(list(item.AlbumArtists)).map(obj);
      for (let i = 0; i < credits.length; i++) {
        const credit = credits[i] as { [key: string]: unknown };
        if (str(credit.Name).trim().toLowerCase() === wanted && validId(str(credit.Id))) return str(credit.Id);
      }
      return "";
    });
  }

  instantMix(id: string): Promise<Song[]> {
    return this.page("/Items/" + encodeURIComponent(id) + "/InstantMix", { Limit: 40, Fields: SONG_FIELDS }).then((p) => songsOnly(p.items));
  }

  likedSongs(limit: number): Promise<Song[]> {
    return this.find({ Recursive: true, IncludeItemTypes: "Audio", Filters: "IsFavorite", SortBy: "Random", Limit: limit }).then(songsOnly);
  }

  /** A song's words: empty when it has none; fails when the server didn't answer. */
  lyrics(id: string): Promise<Line[]> {
    const none = (reply: Reply): Line[] => {
      if (reply.status === 404) return [];
      throw new ServerError(reply.status, "The words didn't arrive.");
    };
    const item = encodeURIComponent(id);
    if (this.session.kind === "jellyfin") {
      return this.call("GET", "/Audio/" + item + "/Lyrics").then((reply) => (reply.ok ? jellyfinLines(reply.data) : none(reply)));
    }
    const params = query({ userId: this.session.userId, Ids: id, Fields: "MediaStreams,MediaSources" });
    return this.get("/Items?" + params).then((data) => {
      const found = list(obj(data).Items)[0];
      const index = embyLyricStream(found);
      if (index < 0) return Promise.resolve<Line[]>([]);
      const source = str(obj(list(obj(found).MediaSources)[0]).Id) || "mediasource_" + id;
      const path = "/Items/" + item + "/" + encodeURIComponent(source) + "/Subtitles/" + index + "/Stream.js";
      return this.call("GET", path).then((reply) => (reply.ok ? embyLines(reply.data) : none(reply)));
    });
  }

  setFavourite(id: string, on: boolean): Promise<boolean> {
    const item = encodeURIComponent(id);
    const path =
      this.session.kind === "emby"
        ? "/Users/" + encodeURIComponent(this.session.userId) + "/FavoriteItems/" + item
        : "/UserFavoriteItems/" + item + "?" + query({ userId: this.session.userId });
    return this.call(on ? "POST" : "DELETE", path).then((r) => r.ok);
  }

  /** "added", "refused" (not this user's playlist) or "failed". */
  addToPlaylist(playlistId: string, ids: string[]): Promise<"added" | "refused" | "failed"> {
    const path = "/Playlists/" + encodeURIComponent(playlistId) + "/Items?" + query({ userId: this.session.userId, ids: ids.join(",") });
    return this.call("POST", path).then((r) => (r.ok ? "added" : r.status === 403 ? "refused" : "failed"));
  }

  /** Gives a playlist another name. */
  renamePlaylist(id: string, name: string): Promise<Edit> {
    const item = encodeURIComponent(id);
    const how = (r: Reply): Edit => (r.ok ? "done" : r.status === 401 || r.status === 403 ? "refused" : "failed");
    if (this.session.kind === "jellyfin") return this.call("POST", "/Playlists/" + item, { Name: name }).then(how);
    // Emby has no call for it: the item is saved back with its new name (ADR core-0022).
    return this.call("GET", "/Users/" + encodeURIComponent(this.session.userId) + "/Items/" + item).then((found) => {
      const changed = obj(found.data);
      if (!found.ok || str(changed.Id) === "") return how(found);
      changed.Name = name;
      return this.call("POST", "/Items/" + item, changed).then(how);
    });
  }

  /** Whether a playlist's order can be changed from here. Emby's entry numbers can't be
   *  trusted to name an entry (ADR core-0022): the phone app writes the whole list again
   *  instead, which a closed browser tab could leave half done. */
  canReorder(): boolean {
    return this.session.kind === "jellyfin";
  }

  /** Moves an entry of a playlist to place `to` (from 0). */
  movePlaylistEntry(id: string, entryId: string, to: number): Promise<Edit> {
    const path = "/Playlists/" + encodeURIComponent(id) + "/Items/" + encodeURIComponent(entryId) + "/Move/" + Math.max(0, Math.floor(to));
    return this.call("POST", path).then((r): Edit => (r.ok ? "done" : r.status === 403 ? "refused" : "failed"));
  }

  report(what: "start" | "progress" | "stop", id: string, positionMs: number, paused: boolean): void {
    const paths = { start: "/Sessions/Playing", progress: "/Sessions/Playing/Progress", stop: "/Sessions/Playing/Stopped" };
    this.call("POST", paths[what], {
      ItemId: id,
      PositionTicks: Math.max(0, Math.floor(positionMs)) * 10000,
      IsPaused: paused,
      CanSeek: true,
      PlayMethod: "DirectStream",
    });
  }

  signOut(): Promise<void> {
    return this.call("POST", "/Sessions/Logout").then(() => undefined);
  }

  /**
   * Where to play a song from: the file as it is where this device can play it (`containers`,
   * Jellyfin's list), converted to MP3 by the server otherwise. `startMs` starts a
   * converted stream partway (such a stream can't be sought). The key is in the address,
   * as players send no headers.
   */
  streamUrl(id: string, containers: string[], smaller: boolean, startMs: number): string {
    const params: Params = {
      userId: this.session.userId,
      deviceId: this.device.id,
      container: containers.join(","),
      audioCodec: "mp3",
      transcodingContainer: "mp3",
      transcodingProtocol: "http",
      maxStreamingBitrate: smaller ? 192000 : 140000000,
      audioBitRate: smaller ? 192000 : undefined,
      startTimeTicks: startMs > 0 ? Math.floor(startMs) * 10000 : undefined,
    };
    params[this.session.kind === "emby" ? "api_key" : "ApiKey"] = this.session.token;
    return this.root + "/Audio/" + encodeURIComponent(id) + "/universal?" + query(params);
  }
}
