// The status page. Every value from the server goes into the page as text, never as
// markup. The key stays in this tab only.
"use strict";

const $ = (id) => document.getElementById(id);
const KEY = "encoreAdminKey";

const when = (ms) => (ms ? new Date(ms).toLocaleString() : "-");
const size = (bytes) => {
  const units = ["B", "KB", "MB", "GB"];
  let n = bytes;
  let u = 0;
  while (n >= 1024 && u < units.length - 1) {
    n /= 1024;
    u += 1;
  }
  return `${u ? n.toFixed(1) : n} ${units[u]}`;
};

// Platforms as people know them, in the apps' own words; anything else is shown as sent.
const PLATFORMS = {
  android: "Android",
  "android-tv": "Android TV",
  ios: "iPhone",
  ipados: "iPad",
  macos: "Mac",
  windows: "Windows",
  linux: "Linux",
  roku: "Roku",
  web: "Web",
  webos: "LG TV",
  tizen: "Samsung TV",
};

function row(cells) {
  const tr = document.createElement("tr");
  for (const cell of cells) {
    const td = document.createElement("td");
    if (cell instanceof Node) td.appendChild(cell);
    else td.textContent = String(cell);
    tr.appendChild(td);
  }
  return tr;
}

// One line across a whole table: there is nothing to list.
function across(text, columns) {
  const tr = row([text]);
  tr.firstChild.colSpan = columns;
  tr.firstChild.className = "none";
  return tr;
}

async function ask(method, path) {
  const reply = await fetch(path, {
    method,
    headers: { "X-Encore-Admin-Key": sessionStorage.getItem(KEY) || "" },
    cache: "no-store",
  });
  if (!reply.ok) {
    const body = await reply.json().catch(() => ({}));
    const error = new Error(body.reason || `The server answered ${reply.status}.`);
    error.status = reply.status;
    throw error;
  }
  return reply.status === 204 ? null : reply.json();
}

function action(label, path, question) {
  const button = document.createElement("button");
  button.type = "button";
  button.textContent = label;
  button.addEventListener("click", async () => {
    if (!window.confirm(question)) return;
    try {
      await ask("POST", path);
      await load();
    } catch (e) {
      $("message").textContent = e.message;
    }
  });
  return button;
}

async function load() {
  let data;
  try {
    data = await ask("GET", "/admin/overview");
  } catch (e) {
    if (e.status === 401) lock();
    $("message").textContent = e.message;
    return;
  }
  $("message").textContent = "";
  $("unlock").hidden = true;
  $("status").hidden = false;
  const hours = Math.floor(data.uptime_s / 3600);
  const minutes = Math.floor((data.uptime_s % 3600) / 60);
  $("about").textContent =
    `Server ${data.server_version}, core ${data.core_version}. Running for ${hours} h ${minutes} min.`;
  $("devices").replaceChildren(
    ...data.devices.map((d) => {
      const id = encodeURIComponent(d.device_id);
      const button = d.signed_out
        ? action("Forget", `/admin/devices/${id}/forget`,
            `Let "${d.name}" sign in again?`)
        : action("Sign out", `/admin/devices/${id}/sign-out`,
            `Sign "${d.name}" out? It stays out until you choose Forget.`);
      const platform = Object.prototype.hasOwnProperty.call(PLATFORMS, d.platform)
        ? PLATFORMS[d.platform]
        : d.platform;
      const line = row([d.user_name, d.name, platform, when(d.last_seen_utc_ms),
        d.signed_out ? "Signed out" : "Signed in", button]);
      if (d.signed_out) line.className = "out";
      return line;
    }),
  );
  $("recap").textContent = `Recaps last checked: ${when(data.recap_checked_utc_ms)}.`;
  $("jobs").replaceChildren(
    ...(data.jobs.length
      ? data.jobs.map((j) => row([j.kind, j.user_name, when(j.started_utc_ms),
          j.finished_utc_ms ? when(j.finished_utc_ms) : "Running"]))
      : [across("Nothing has run since the server started.", 4)]),
  );
  const s = data.storage;
  $("storage").textContent =
    `Database ${size(s.database_bytes)}. Sound analyses: ${s.sounds}. Lyrics kept: ${s.cached_lyrics}.`;
  $("profiles").replaceChildren(
    ...s.profiles.map((p) => row([p.user_name, p.events, size(p.event_bytes),
      size(p.song_list_bytes), p.recaps])),
  );
}

function lock() {
  sessionStorage.removeItem(KEY);
  $("status").hidden = true;
  $("unlock").hidden = false;
  $("key").value = "";
}

$("unlock").addEventListener("submit", (event) => {
  event.preventDefault();
  sessionStorage.setItem(KEY, $("key").value.trim());
  load();
});
$("refresh").addEventListener("click", load);
$("lock").addEventListener("click", lock);
if (sessionStorage.getItem(KEY)) load();
