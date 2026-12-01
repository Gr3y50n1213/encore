// The Encore companion server (ADR android-0014): a player on its own sends its plays
// there and gets the day's mixes. Connecting is the user's choice; the media server's
// token is sent once, and the player keeps its own refresh token.
import { Http, Reply } from "../core/http";
import { readJson, Store, writeJson } from "../core/storage";
import { list, obj, query, str } from "../core/util";
import { PlayLog } from "../history/playlog";
import { validId } from "../media/model";
import { Device, ServerError, Session } from "../media/server";
import { Recap, recapFrom } from "../recap/model";

export interface Link {
  url: string;
  refresh: string;
  /** The companion's ID for this player. */
  device: string;
}

/** What the companion last said; "" before it has. */
export type State = "" | "ok" | "waiting" | "off" | "learningOff" | "private" | "noList" | "old" | "away" | "signedOut";

export interface Mix {
  id: string;
  title: string;
  subtitle: string;
  items: string[];
}

export type Platform = "web" | "webos" | "tizen";

/** Runs one at a time, across tabs where the browser can (a refresh token works once). */
export type Lock = <T>(run: () => Promise<T>) => Promise<T>;

const KEY = "companion";
const STATES: State[] = ["ok", "waiting", "off", "learningOff", "private", "noList"];

export class Companion {
  state: State = "";
  private access = "";
  /** Requests go one at a time, so a refresh token is never used twice at once. */
  private last: Promise<unknown> = Promise.resolve();
  private sending = false;

  constructor(
    private readonly http: Http,
    private readonly store: Store,
    private readonly log: PlayLog,
    private readonly lock: Lock = (run) => run(),
  ) {}

  link(): Link | undefined {
    const kept = obj(readJson(this.store, KEY));
    const link = { url: str(kept.url), refresh: str(kept.refresh), device: str(kept.device) };
    return link.url !== "" && link.refresh !== "" ? link : undefined;
  }

  /** Whether an Encore server answers there: its version. */
  check(url: string): Promise<string> {
    return this.http({ method: "GET", url: url + "/health", timeoutMs: 8000 }).then((reply) => {
      const health = obj(reply.data);
      if (!reply.ok || str(health.core_version) === "") {
        throw new ServerError(reply.status, "No Encore server answered at that address.");
      }
      return str(health.server_version);
    });
  }

  connect(url: string, session: Session, device: Device, platform: Platform): Promise<void> {
    return this.http({
      method: "POST",
      url: url + "/auth/exchange",
      body: { server_id: session.id, media_token: session.token, device_id: device.id, device_name: device.name, platform: platform },
    }).then((reply) => {
      const data = obj(reply.data);
      const refresh = str(data.refresh_token);
      if (!reply.ok || refresh === "") {
        const why =
          reply.status === 403
            ? "The Encore server refused. Check that it serves your music server, and remove this player from its Devices list."
            : "Connecting didn't work. Check that the Encore server is up to date and running.";
        throw new ServerError(reply.status, why);
      }
      this.access = str(data.access_token);
      writeJson(this.store, KEY, { url: url, refresh: refresh, device: str(data.device_id) });
      this.state = "";
    });
  }

  private signedOut(): void {
    this.forget();
    this.state = "signedOut";
  }

  private forget(): void {
    this.access = "";
    this.store.remove(KEY);
    this.log.clear();
  }

  /** A new pair of keys; false when the player is no longer signed in or nothing answered. */
  private renew(): Promise<boolean> {
    return this.lock(() => {
      // Read inside the lock: another tab may have used the one seen before.
      const link = this.link();
      this.access = "";
      if (!link) return Promise.resolve(false);
      return this.http({ method: "POST", url: link.url + "/auth/refresh", body: { refresh_token: link.refresh } }).then((reply) => {
        if (reply.status === 401) this.signedOut();
        const data = obj(reply.data);
        const refresh = str(data.refresh_token);
        const now = this.link();
        // Left meanwhile: the answer is for nobody.
        if (!reply.ok || refresh === "" || !now || now.url !== link.url) return false;
        this.access = str(data.access_token);
        writeJson(this.store, KEY, { url: now.url, refresh: refresh, device: now.device });
        return this.access !== "";
      });
    });
  }

  private request(method: "GET" | "POST" | "DELETE", path: string, body?: unknown): Promise<Reply> {
    const nothing: Reply = { ok: false, status: 0, data: undefined };
    const run = (): Promise<Reply> => {
      const send = (): Promise<Reply> => {
        const link = this.link();
        if (!link) return Promise.resolve(nothing);
        return this.http({ method: method, url: link.url + path, headers: { Authorization: "Bearer " + this.access }, body: body });
      };
      const first = this.access === "" ? this.renew() : Promise.resolve(true);
      return first.then((ready) => {
        if (!ready) return nothing;
        return send().then((reply) => {
          if (reply.status !== 401) return reply;
          return this.renew().then((again) => (again ? send() : nothing));
        });
      });
    };
    const next = this.last.then(run, run);
    this.last = next;
    return next;
  }

  private take(reply: Reply): boolean {
    if (this.state === "signedOut") return false;
    if (reply.status === 404) this.state = "old";
    else if (!reply.ok) this.state = "away";
    else {
      const said = str(obj(reply.data).state) as State;
      this.state = STATES.indexOf(said) >= 0 ? said : "away";
      return true;
    }
    return false;
  }

  sendPlays(): Promise<void> {
    const plays = this.log.waiting();
    if (!this.link() || plays.length === 0 || this.sending) return Promise.resolve();
    this.sending = true;
    return this.request("POST", "/tv/plays", { plays: plays }).then((reply) => {
      this.sending = false;
      if (this.link() && this.take(reply)) this.log.sent(list(obj(reply.data).accepted).map(str));
    });
  }

  mixes(utcOffsetMinutes: number): Promise<Mix[]> {
    if (!this.link()) return Promise.resolve([]);
    return this.request("GET", "/tv/mixes?" + query({ utcOffsetMinutes: utcOffsetMinutes })).then((reply) => {
      if (!this.link() || !this.take(reply)) return [];
      return list(obj(reply.data).mixes)
        .map((raw) => {
          const mix = obj(raw);
          const items = list(mix.items).map(str).filter(validId).slice(0, 60);
          return { id: str(mix.id), title: str(mix.title), subtitle: str(mix.subtitle), items: items };
        })
        .filter((m) => m.items.length > 0)
        .slice(0, 12);
    });
  }

  /** The newest year recap this player may show; nothing when there is none, the profile's
   *  choices keep it back, or the server is older. What Settings says stays as it was:
   *  plays and mixes may be fine. */
  recap(): Promise<Recap | undefined> {
    if (!this.link()) return Promise.resolve(undefined);
    return this.request("GET", "/tv/recap").then((reply) => {
      const year = reply.ok ? Number(list(obj(reply.data).years)[0]) : NaN;
      if (!this.link() || !(year >= 2000 && year <= 2100)) return undefined;
      return this.request("GET", "/tv/recap/" + Math.floor(year)).then((found) => (found.ok && this.link() ? recapFrom(found.data) : undefined));
    });
  }

  /** Sends what waits, removes this player on the server and forgets everything. */
  leave(): Promise<void> {
    const link = this.link();
    if (!link) return Promise.resolve();
    return this.sendPlays()
      .then(() => this.request("DELETE", "/devices/" + encodeURIComponent(link.device) + "?leave=true"))
      .then(() => {
        this.forget();
        this.state = "";
      });
  }

  /** What Settings says about it. */
  words(): string {
    const link = this.link();
    if (!link) {
      return this.state === "signedOut"
        ? "This player was signed out from another device."
        : "Plays here join your history, and your mixes show on Home.";
    }
    const said: { [state: string]: string } = {
      waiting: "Waiting for your phone: update Encore on it and open it once. Plays wait here.",
      learningOff: "Learn from my listening is off on your phone, so plays here aren't kept.",
      private: "Private listening is on on your phone, so plays here aren't kept.",
      off: "Sync listening to my server is off on your phone, so plays here aren't kept.",
      noList: "Connected. Mixes appear once your phone has synced its library.",
      old: "Update the Encore server to record plays and show mixes here.",
      away: "The Encore server doesn't answer. Plays wait here.",
    };
    return said[this.state] || "Connected to " + link.url + ". Plays here go into your history.";
  }
}
