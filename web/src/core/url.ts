// Server addresses the user types. Old engines have no URL class.

const ADDRESS = /^(https?):\/\/(\[[0-9a-f:.]+\]|[^\s\/?#@:\[\]\\]+)(?::(\d{1,5}))?(\/[^\s?#\\]*)?$/i;

/**
 * What was typed as a server address (`music.local:8096`, `https://example.com/jellyfin/`),
 * in one shape and with no slash at the end; "" when it isn't one. `http` is assumed. An
 * address naming a user, a query or a fragment is refused.
 */
export function normalizeAddress(typed: string): string {
  let text = typed.replace(/^\s+|\s+$/g, "");
  if (text === "") return "";
  if (!/^[a-z][a-z0-9+.-]*:\/\//i.test(text)) text = "http://" + text;
  const m = ADDRESS.exec(text);
  if (!m) return "";
  if (m[3] !== undefined && m[3] !== "" && (Number(m[3]) < 1 || Number(m[3]) > 65535)) return "";
  const port = m[3] ? ":" + m[3] : "";
  const path = (m[4] || "").replace(/\/+$/, "");
  return (m[1] as string).toLowerCase() + "://" + (m[2] as string).toLowerCase() + port + path;
}

/** The same computer's companion server, on its usual port: what to suggest. */
export function companionGuess(mediaServer: string): string {
  const m = ADDRESS.exec(mediaServer);
  return m ? "http://" + m[2] + ":8097" : "";
}
