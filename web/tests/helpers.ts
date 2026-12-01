import { Call, Http, Reply } from "../src/core/http";
import { Song } from "../src/media/model";
import { Sound } from "../src/player/player";

export function song(id: string, more: Partial<Song> = {}): Song {
  return {
    kind: "song",
    id: id,
    title: "Song " + id,
    artist: "Artist " + id,
    keyArtist: "Artist " + id,
    album: "Album",
    albumId: "al1",
    artistId: "ar1",
    ms: 200000,
    art: "",
    favourite: false,
    number: 1,
    genres: [],
    mbid: "",
    ...more,
  };
}

export interface Fake {
  http: Http;
  calls: Call[];
}

/** Answers each request with what `answer` says: [status, data]. */
export function fakeHttp(answer: (call: Call) => [number, unknown?]): Fake {
  const calls: Call[] = [];
  return {
    calls: calls,
    http: (call) => {
      calls.push(call);
      const [status, data] = answer(call);
      const reply: Reply = { ok: status >= 200 && status < 300, status: status, data: data };
      return Promise.resolve(reply);
    },
  };
}

export class FakeSound implements Sound {
  src = "";
  currentTime = 0;
  duration = NaN;
  paused = true;
  ended = false;
  volume = 1;
  muted = false;
  plays = 0;
  private listeners: { [name: string]: Array<() => void> } = {};

  addEventListener(name: string, listener: () => void): void {
    (this.listeners[name] = this.listeners[name] || []).push(listener);
  }
  fire(name: string): void {
    (this.listeners[name] || []).forEach((l) => l());
  }
  play(): unknown {
    this.plays += 1;
    this.paused = false;
    this.ended = false;
    return undefined;
  }
  pause(): void {
    this.paused = true;
    this.fire("pause");
  }
  load(): void {}
  removeAttribute(): void {
    this.src = "";
  }
  /** The loaded file is `seconds` long and sounding. */
  start(seconds: number): void {
    this.duration = seconds;
    this.currentTime = 0;
    this.fire("loadedmetadata");
    this.fire("playing");
  }
  end(): void {
    this.ended = true;
    this.paused = true;
    this.fire("ended");
  }
}

/** Lets promises that are already answered run. */
export function settle(): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, 5));
}
