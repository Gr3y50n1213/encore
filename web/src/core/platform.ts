// What differs between a browser, an LG TV and a Samsung TV: the remote's keys, leaving
// the app, the screen saver and what plays as it is.

export type Target = "web" | "webos" | "tizen";

export type Key =
  | "up"
  | "down"
  | "left"
  | "right"
  | "ok"
  | "back"
  | "toggle"
  | "play"
  | "pause"
  | "stop"
  | "next"
  | "previous"
  | "rewind"
  | "forward"
  | "menu";

const KEYS: { [code: number]: Key } = {
  13: "ok",
  37: "left",
  38: "up",
  39: "right",
  40: "down",
  19: "pause",
  176: "next",
  177: "previous",
  178: "stop",
  179: "toggle",
  405: "menu", // the yellow key
  412: "rewind",
  413: "stop",
  415: "play",
  417: "forward",
  461: "back", // webOS
  10009: "back", // Tizen
  10232: "previous",
  10233: "next",
  10252: "toggle",
};

/** The key pressed, if the player uses it. In a browser, Escape goes back. */
export function keyOf(code: number, tv: boolean): Key | undefined {
  if (code === 27 || (tv && code === 8)) return "back";
  return KEYS[code];
}

interface TvWindow {
  tizen?: {
    tvinputdevice?: { registerKey(name: string): void };
    application: { getCurrentApplication(): { exit(): void } };
  };
  webapis?: {
    appcommon?: {
      setScreenSaver(state: unknown): void;
      AppCommonScreenSaverState: { SCREEN_SAVER_ON: unknown; SCREEN_SAVER_OFF: unknown };
    };
  };
  webOSSystem?: { platformBack?(): void };
  PalmSystem?: { platformBack?(): void };
}

const tv = (): TvWindow => window as unknown as TvWindow;

/** Ask a Samsung TV for the remote's media keys, which it keeps to itself otherwise. */
export function claimKeys(target: Target): void {
  const input = tv().tizen && tv().tizen!.tvinputdevice;
  if (target !== "tizen" || !input) return;
  const names = ["MediaPlayPause", "MediaPlay", "MediaPause", "MediaStop", "MediaRewind", "MediaFastForward"];
  names.concat(["MediaTrackPrevious", "MediaTrackNext", "ColorF2Yellow"]).forEach((name) => {
    try {
      input.registerKey(name);
    } catch (e) {
      // A remote without that key.
    }
  });
}

/** Back to the TV's own screen. */
export function leaveApp(target: Target): void {
  try {
    if (target === "tizen" && tv().tizen) {
      tv().tizen!.application.getCurrentApplication().exit();
      return;
    }
    const system = tv().webOSSystem || tv().PalmSystem;
    if (target === "webos" && system && system.platformBack) {
      system.platformBack();
      return;
    }
  } catch (e) {
    // Fall back to closing the window.
  }
  window.close();
}

/** Keep a Samsung TV's screen saver away while music plays on the player's screens. */
export function holdScreen(target: Target, playing: boolean): void {
  const common = tv().webapis && tv().webapis!.appcommon;
  if (target !== "tizen" || !common) return;
  try {
    const states = common.AppCommonScreenSaverState;
    common.setScreenSaver(playing ? states.SCREEN_SAVER_OFF : states.SCREEN_SAVER_ON);
  } catch (e) {
    // The TV keeps its own way.
  }
}

/** Jellyfin's names of the files this device plays without the server converting them. */
export function containers(target: Target, canPlay: (type: string) => boolean): string[] {
  // What LG and Samsung document for every model the player supports.
  if (target !== "web") return ["mp3", "aac", "m4a|aac", "m4b|aac", "flac", "wav", "ogg"];
  const known: Array<[string, string]> = [
    ["mp3", "audio/mpeg"],
    ["aac", "audio/aac"],
    ["m4a|aac", 'audio/mp4; codecs="mp4a.40.2"'],
    ["m4b|aac", 'audio/mp4; codecs="mp4a.40.2"'],
    ["m4a|alac", 'audio/mp4; codecs="alac"'],
    ["flac", "audio/flac"],
    ["wav", "audio/wav"],
    ["ogg", 'audio/ogg; codecs="vorbis"'],
    ["opus", 'audio/ogg; codecs="opus"'],
    ["webma", 'audio/webm; codecs="opus"'],
  ];
  const found = known.filter((k) => canPlay(k[1])).map((k) => k[0]);
  return found.length > 0 ? found : ["mp3"];
}

/** A name for the server's Devices page: the kind of player, nothing personal. */
export function deviceName(target: Target, agent: string): string {
  if (target === "webos") return "LG TV";
  if (target === "tizen") return "Samsung TV";
  const browser = /Edg\//.test(agent)
    ? "Edge"
    : /Firefox\//.test(agent)
      ? "Firefox"
      : /Chrome\//.test(agent)
        ? "Chrome"
        : /Safari\//.test(agent)
          ? "Safari"
          : "browser";
  return "Web player (" + browser + ")";
}
