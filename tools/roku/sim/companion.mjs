// A stand-in Encore companion server for the simulator runs (ADR android-0014): the TV's
// sign-in, its plays and the mixes. Each play it is sent is noted among the run's requests
// as "TVPLAY <item> <how it ended> <started from> <context> <chosen by> <mbid>".
import { createServer } from "node:http";

const mixes = [
  { id: "mix-1", title: "Daily Mix", subtitle: "June Avenue and more", items: ["s5x0", "s1x0", "s2x3", "s3x4"] },
  { id: "mix-2", title: "Rediscover", subtitle: "Songs you liked", items: ["s6x2", "s7x1"] },
];

export async function startCompanion(port, requests) {
  const server = createServer((req, res) => {
    let text = "";
    req.on("data", (d) => (text += d));
    req.on("end", () => {
      const path = req.url.split("?")[0];
      requests.push(`${req.method} companion${req.url}`);
      const send = (data, code = 200) => {
        const body = Buffer.from(JSON.stringify(data));
        res.writeHead(code, { "Content-Type": "application/json", "Content-Length": body.length }).end(body);
      };
      const tokens = { device_id: "dev-tv", access_token: "eat_stand-in", access_expires_utc_ms: 4e12, refresh_token: "ert_stand-in" };
      const body = text ? JSON.parse(text) : {};
      if (path === "/health") return send({ status: "ok", server_version: "1.1.0", core_version: "1.1.0" });
      if (path === "/auth/exchange") {
        const right = body.server_id === "fakeserver1" && body.media_token === "stand-in-token" && body.platform === "roku" && body.device_id;
        return right ? send(tokens) : send({}, 401);
      }
      if (path === "/auth/refresh") return body.refresh_token === "ert_stand-in" ? send(tokens) : send({}, 401);
      if (req.headers.authorization !== "Bearer eat_stand-in") return send({}, 401);
      if (path === "/tv/mixes") return send({ state: "ok", mixes });
      if (path === "/tv/plays") {
        for (const p of body.plays) {
          const whole =
            p.id && p.itemId && p.title && p.artist && p.durationMs > 0 && p.startedS > 1e9 &&
            Number.isInteger(p.listenedMs) && p.endReason;
          if (!whole) requests.push(`BAD HEADER play ${JSON.stringify(p)}`);
          requests.push(`TVPLAY ${p.itemId} ${p.endReason} ${p.startedFrom} ${p.contextId || "-"} ${p.chosenBy} ${p.mbid || "-"}`);
        }
        return send({ accepted: body.plays.map((p) => p.id), stored: body.plays.length, state: "ok" });
      }
      if (req.method === "DELETE" && path === "/devices/dev-tv") return res.writeHead(204, { "Content-Length": 0 }).end();
      return send({}, 404);
    });
  });
  await new Promise((resolve) => server.listen(port, "127.0.0.1", resolve));
  return server;
}
