// What the player keeps on this device: the browser's local storage, or memory where that
// is refused (a private window). Tokens live only here.
import { parseJson } from "./util";

export interface Store {
  get(key: string): string;
  set(key: string, value: string): void;
  remove(key: string): void;
  keys(): string[];
}

export function memoryStore(): Store {
  const kept: { [key: string]: string } = {};
  return {
    get: (key) => (Object.prototype.hasOwnProperty.call(kept, key) ? (kept[key] as string) : ""),
    set: (key, value) => {
      kept[key] = value;
    },
    remove: (key) => {
      delete kept[key];
    },
    keys: () => Object.keys(kept),
  };
}

const PREFIX = "encore.";

export function deviceStore(): Store {
  let storage: Storage;
  try {
    storage = window.localStorage;
    storage.setItem(PREFIX + "probe", "1");
    storage.removeItem(PREFIX + "probe");
  } catch (e) {
    return memoryStore();
  }
  return {
    get: (key) => storage.getItem(PREFIX + key) || "",
    set: (key, value) => {
      try {
        storage.setItem(PREFIX + key, value);
      } catch (e) {
        // A full store: what was kept before stays.
      }
    },
    remove: (key) => storage.removeItem(PREFIX + key),
    keys: () => {
      const out: string[] = [];
      for (let i = 0; i < storage.length; i++) {
        const k = storage.key(i);
        if (k !== null && k.lastIndexOf(PREFIX, 0) === 0) out.push(k.slice(PREFIX.length));
      }
      return out;
    },
  };
}

export function readJson(store: Store, key: string): unknown {
  const text = store.get(key);
  return text === "" ? undefined : parseJson(text);
}

export function writeJson(store: Store, key: string, value: unknown): void {
  store.set(key, JSON.stringify(value));
}
