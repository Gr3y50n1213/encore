// Small helpers. Only ES5 library calls: old TV engines have nothing newer.

export function indexWhere<T>(list: T[], test: (item: T) => boolean): number {
  for (let i = 0; i < list.length; i++) if (test(list[i] as T)) return i;
  return -1;
}

export function findWhere<T>(list: T[], test: (item: T) => boolean): T | undefined {
  const i = indexWhere(list, test);
  return i < 0 ? undefined : list[i];
}

export function startsWith(text: string, start: string): boolean {
  return text.lastIndexOf(start, 0) === 0;
}

export type Random = () => number;

/** A new list with the same items in a random order. */
export function shuffled<T>(list: T[], random: Random): T[] {
  const out = list.slice();
  for (let i = out.length - 1; i > 0; i--) {
    const j = Math.floor(random() * (i + 1));
    const t = out[i] as T;
    out[i] = out[j] as T;
    out[j] = t;
  }
  return out;
}

/** "4:05", or "1:02:03" past an hour. */
export function clockText(ms: number): string {
  const s = Math.max(0, Math.floor(ms / 1000));
  const two = (n: number) => (n < 10 ? "0" : "") + n;
  const h = Math.floor(s / 3600);
  const m = Math.floor(s / 60) % 60;
  return (h > 0 ? h + ":" + two(m) : "" + m) + ":" + two(s % 60);
}

/** Random letters and digits, from the browser's secure source. */
export function randomText(length: number): string {
  const bytes = new Uint8Array(length);
  window.crypto.getRandomValues(bytes);
  const letters = "abcdefghijklmnopqrstuvwxyz0123456789";
  let out = "";
  for (let i = 0; i < length; i++) out += letters.charAt((bytes[i] as number) % letters.length);
  return out;
}

export type Params = { [key: string]: string | number | boolean | undefined };

export function query(params: Params): string {
  const parts: string[] = [];
  Object.keys(params).forEach((key) => {
    const value = params[key];
    if (value !== undefined) parts.push(encodeURIComponent(key) + "=" + encodeURIComponent(String(value)));
  });
  return parts.join("&");
}

/** Whatever the server sent, as an object, a list or text: never trusted to be so. */
export function obj(value: unknown): { [key: string]: unknown } {
  return value !== null && typeof value === "object" && !Array.isArray(value) ? (value as { [key: string]: unknown }) : {};
}

export function list(value: unknown): unknown[] {
  return Array.isArray(value) ? value : [];
}

export function str(value: unknown): string {
  return typeof value === "string" ? value : typeof value === "number" ? String(value) : "";
}

export function num(value: unknown): number {
  return typeof value === "number" && isFinite(value) ? value : 0;
}

export function parseJson(text: string): unknown {
  try {
    return JSON.parse(text);
  } catch (e) {
    return undefined;
  }
}
