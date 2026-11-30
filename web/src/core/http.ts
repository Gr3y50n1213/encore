// Every request the player makes, with XMLHttpRequest (old TVs have no fetch). Only the
// media server's and the companion's code call it, each with its own server's address.
import { parseJson } from "./util";

export interface Call {
  method: "GET" | "POST" | "DELETE";
  url: string;
  headers?: { [name: string]: string };
  /** Sent as JSON. */
  body?: unknown;
  timeoutMs?: number;
}

export interface Reply {
  /** 2xx. */
  ok: boolean;
  /** 0 when nothing answered. */
  status: number;
  /** The JSON in the reply, if any. */
  data: unknown;
}

export type Http = (call: Call) => Promise<Reply>;

export const xhrHttp: Http = (call) =>
  new Promise<Reply>((resolve) => {
    const x = new XMLHttpRequest();
    const done = (status: number) => {
      const ok = status >= 200 && status < 300;
      const text = status > 0 ? x.responseText : "";
      resolve({ ok: ok, status: status, data: text === "" ? undefined : parseJson(text) });
    };
    try {
      x.open(call.method, call.url, true);
      x.timeout = call.timeoutMs || 15000;
      const headers = call.headers || {};
      Object.keys(headers).forEach((name) => x.setRequestHeader(name, headers[name] as string));
      if (call.body !== undefined) x.setRequestHeader("Content-Type", "application/json");
      x.onload = () => done(x.status);
      x.onerror = () => done(0);
      x.ontimeout = () => done(0);
      x.onabort = () => done(0);
      x.send(call.body === undefined ? null : JSON.stringify(call.body));
    } catch (e) {
      resolve({ ok: false, status: 0, data: undefined });
    }
  });
