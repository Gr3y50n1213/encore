// Encore in a browser, on an LG TV and on a Samsung TV.
import { Companion, Lock } from "./companion/companion";
import { xhrHttp } from "./core/http";
import { claimKeys, containers, deviceName, Target } from "./core/platform";
import { deviceStore, readJson, writeJson } from "./core/storage";
import { normalizeAddress } from "./core/url";
import { obj, randomText, str } from "./core/util";
import { PlayLog } from "./history/playlog";
import { Device, MediaServer, Session } from "./media/server";
import { Player } from "./player/player";
import { App, Context, readSettings } from "./ui/app";
import { homePage } from "./ui/pages/home";
import { libraryPage } from "./ui/pages/library";
import { playingPage } from "./ui/pages/playing";
import { searchPage } from "./ui/pages/search";
import { Account, settingsPage } from "./ui/pages/settings";
import { signInPage } from "./ui/pages/signin";
import { sleepView } from "./ui/pages/sleep";

const target: Target = __TARGET__;
const store = deviceStore();
const SESSION = "session";

function device(): Device {
  let id = store.get("device");
  if (id === "") {
    id = "encore-" + target + "-" + randomText(20);
    store.set("device", id);
  }
  return { id: id, name: deviceName(target, navigator.userAgent), version: __VERSION__ };
}

function savedSession(): Session | undefined {
  const s = obj(readJson(store, SESSION));
  const kind = str(s.kind);
  const address = normalizeAddress(str(s.address));
  if ((kind !== "jellyfin" && kind !== "emby") || address === "" || str(s.token) === "" || str(s.userId) === "") return undefined;
  return {
    kind: kind,
    address: address,
    id: str(s.id),
    name: str(s.name),
    token: str(s.token),
    userId: str(s.userId),
    userName: str(s.userName),
  };
}

/** One tab at a time, where the browser has locks. */
const lock: Lock = <T>(run: () => Promise<T>): Promise<T> => {
  const locks = (navigator as unknown as { locks?: { request(name: string, run: () => Promise<T>): Promise<T> } }).locks;
  return locks ? locks.request("encore-companion", run) : run();
};

function mediaSession(player: Player): void {
  interface Session {
    metadata: unknown;
    playbackState: string;
    setActionHandler(action: string, handler: (details: { seekTime?: number }) => void): void;
  }
  const session = (navigator as unknown as { mediaSession?: Session }).mediaSession;
  const Metadata = (window as unknown as { MediaMetadata?: new (data: unknown) => unknown }).MediaMetadata;
  if (!session || !Metadata) return;
  const on = (action: string, handler: (details: { seekTime?: number }) => void) => {
    try {
      session.setActionHandler(action, handler);
    } catch (e) {
      // This browser doesn't offer that button.
    }
  };
  on("play", () => player.resume());
  on("pause", () => player.pause());
  on("previoustrack", () => player.previous());
  on("nexttrack", () => player.next());
  on("seekto", (d) => player.seek((d.seekTime || 0) * 1000));
  player.subscribe((change) => {
    const song = player.current();
    if (!song) return;
    if (change === "song") {
      session.metadata = new Metadata({ title: song.title, artist: song.artist, album: song.album, artwork: [{ src: song.art }] });
    }
    if (change === "song" || change === "state") session.playbackState = player.wanted ? "playing" : "paused";
  });
}

function start(): void {
  const host = document.getElementById("encore") as HTMLElement;
  const app = new App(target, host);
  const me = device();
  claimKeys(target);
  let running: Context | null = null;
  let timers: number[] = [];
  const log = new PlayLog(
    store,
    randomText(10),
    {
      now: () => Date.now(),
      steady: () => (window.performance && performance.now ? performance.now() : Date.now()),
      utcOffsetMinutes: () => -new Date().getTimezoneOffset(),
    },
    () => !!store.get("companion"),
  );
  const companion = new Companion(xhrHttp, store, log, lock);

  const stop = () => {
    timers.forEach((t) => window.clearInterval(t));
    timers = [];
    running = null;
  };

  const signIn = (address: string, message: string) => {
    app.alone(
      signInPage({
        app: app,
        http: xhrHttp,
        device: me,
        address: address,
        message: message,
        done: (session) => {
          writeJson(store, SESSION, session);
          enter(session);
        },
      }),
    );
  };

  const forget = () => {
    stop();
    ["session", "queue", "recap"].forEach((k) => store.remove(k));
  };

  const enter = (session: Session) => {
    const server: MediaServer = new MediaServer(xhrHttp, session, me, () => {
      // The server no longer takes this sign-in.
      if (!running || running.server !== server) return;
      running.player.stop();
      forget();
      signIn(session.address, "You were signed out by the music server. Sign in again.");
    });
    const sound = new Audio();
    sound.preload = "auto";
    const settings = readSettings(store);
    const player = new Player({
      sound: sound,
      server: server,
      log: log,
      store: store,
      containers: containers(target, (type) => sound.canPlayType(type) !== ""),
      smaller: () => settings.smaller,
      say: (message) => app.toast(message),
      played: () => {
        companion.sendPlays().then(() => {
          if (running) running.mixesAt = 0;
        });
      },
      now: () => Date.now(),
    });
    const context: Context = { app: app, server: server, player: player, companion: companion, store: store, settings: settings, mixes: [], mixesAt: 0, recapAt: 0 };
    running = context;
    const account: Account = {
      device: me,
      platform: target,
      // Served by the companion at /web/: it is the one to suggest.
      servedBy: target === "web" && /^\/web\//.test(location.pathname) ? location.protocol + "//" + location.host : "",
      signOut: () => {
        player.stop();
        const done = () => {
          server.signOut();
          log.clear();
          forget();
          signIn(session.address, "");
        };
        companion.leave().then(done, done);
      },
    };
    app.signedIn(context, {
      home: () => homePage(context),
      library: () => libraryPage(context),
      search: () => searchPage(context),
      playing: () => playingPage(context),
      settings: () => settingsPage(context, account),
    });
    app.sleepView = () => (player.current() ? sleepView(context) : null);
    mediaSession(player);
    app.section("home");
    player.restore().then((restored) => {
      if (restored && settings.opens === "playing" && running === context) app.section("playing");
    });
    log.recover();
    companion.sendPlays();
    timers.push(
      window.setInterval(() => {
        player.tick();
        app.tick();
      }, 1000),
      window.setInterval(() => {
        log.recover();
        companion.sendPlays();
      }, 40000),
    );
  };

  window.addEventListener("pagehide", () => {
    if (running) running.player.closing();
  });
  // A TV app pauses while it is out of sight, and goes on when it is back.
  let resumeLater = false;
  document.addEventListener("visibilitychange", () => {
    if (!running) return;
    const player = running.player;
    player.remember();
    if (target === "web") return;
    if (document.hidden) {
      resumeLater = player.wanted;
      player.pause();
    } else if (resumeLater) {
      resumeLater = false;
      player.resume();
    }
  });

  const session = savedSession();
  if (session) enter(session);
  else signIn("", "");
}

start();
