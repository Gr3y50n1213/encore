// Builds the three players into dist/web, dist/webos and dist/tizen.
//
//   node build.mjs            the players
//   node build.mjs --tests    the unit tests, into dist/tests
//
// esbuild bundles; TypeScript then lowers the bundle to ES5 for old TV engines
// (Chromium 38 on webOS 3, Chromium 47 on Tizen 3).
import { build } from "esbuild";
import { copyFile, mkdir, readdir, readFile, rm, writeFile } from "node:fs/promises";
import { existsSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import ts from "typescript";

const here = dirname(fileURLToPath(import.meta.url));
const root = join(here, "..");
const drawables = join(root, "android", "app", "src", "main", "res", "drawable");
const read = (path) => readFile(path, "utf8");
const pkg = JSON.parse(await read(join(here, "package.json")));

const ICON_NAMES = [
  "album", "auto_awesome", "autoplay", "bedtime", "check", "close", "dns", "edit", "expand_less", "expand_more", "favorite", "favorite_fill",
  "home_fill", "library_music_fill", "lock", "lyrics", "more_vert", "music_note", "pause_fill", "person", "play_arrow_fill",
  "playlist_add", "queue_music", "queue_play_next", "radio", "remove", "repeat", "repeat_one", "search", "settings", "sort",
  "shuffle", "skip_next_fill", "skip_previous_fill", "sync", "volume_up", "download", "share",
];

async function pathsOf(drawable) {
  const xml = await read(join(drawables, drawable + ".xml"));
  const found = [...xml.matchAll(/android:pathData="([^"]+)"/g)].map((m) => m[1]);
  if (found.length === 0) throw new Error(`no path in ${drawable}.xml`);
  return found.join(" ");
}

const icons = {
  name: "icons",
  setup(b) {
    b.onResolve({ filter: /^virtual:icons$/ }, () => ({ path: "icons", namespace: "icons" }));
    b.onLoad({ filter: /.*/, namespace: "icons" }, async () => {
      const all = {};
      for (const name of ICON_NAMES) all[name] = await pathsOf("sym_" + name);
      all.mark = await pathsOf("ic_launcher_foreground");
      // The apps have no muted speaker: volume_up's speaker (its last three outlines) and
      // a cross.
      const speaker = all.volume_up.slice(all.volume_up.indexOf("M280-360"), all.volume_up.indexOf("Zm380") + 1);
      const hollow = all.volume_up.slice(all.volume_up.indexOf("M400-606"));
      if (speaker === "" || !hollow.startsWith("M400")) throw new Error("volume_up changed: volume_off must follow it");
      all.volume_off = speaker + hollow + "M600-600l56-56 224 224-56 56zM824-656l56 56-224 224-56-56z";
      return { contents: `export const ICONS = ${JSON.stringify(all)};`, loader: "js" };
    });
  },
};

async function bundle(target) {
  const result = await build({
    entryPoints: [join(here, "src", "main.ts")],
    bundle: true,
    write: false,
    format: "iife",
    target: "es2017",
    charset: "ascii",
    legalComments: "none",
    define: { __TARGET__: JSON.stringify(target), __VERSION__: JSON.stringify(pkg.version) },
    plugins: [icons],
    logLevel: "warning",
  });
  const lowered = ts.transpileModule(result.outputFiles[0].text, {
    compilerOptions: { target: ts.ScriptTarget.ES5, module: ts.ModuleKind.ESNext, removeComments: true },
    reportDiagnostics: true,
  });
  if (lowered.diagnostics.length > 0) {
    throw new Error(lowered.diagnostics.map((d) => ts.flattenDiagnosticMessageText(d.messageText, "\n")).join("\n"));
  }
  return "/* Encore, MPL-2.0. https://github.com/Gr3y50n1213/encore */\n" + lowered.outputText;
}

// --- Colours. ---

const tokens = JSON.parse(await read(join(root, "design", "tokens.json")));
const iris = tokens.color.accents.iris;
const accent = iris.seed;
const browserColors = (scheme, backdrop) => ({ ...scheme, accent, backdrop, focus: scheme.primary, ringGap: "2px", ringEnd: "5px" });
/** The TV look of mock-up 45, which the Roku channel shares. */
const tvColors = {
  surface: "#121118", surfaceContainer: "#121118", surfaceContainerHigh: "#1c1a24", surfaceContainerHighest: "#262331",
  onSurface: "#ece9f5", onSurfaceVariant: "#a9a5bd", primary: "#b9a7ff", onPrimary: "#2a1a73",
  primaryContainer: "#3b3363", onPrimaryContainer: "#e6deff", secondaryContainer: "#3a3262", onSecondaryContainer: "#e6deff",
  inverseSurface: "#ece9f5", inverseOnSurface: "#1c1a24", error: "#ffb4ab", focus: "#f4f0ff", accent,
  ringGap: "0.25vw", ringEnd: "0.55vw", backdrop: "0.38",
};

function fillIn(text, values) {
  return text.replace(/\{\{(\w+)\}\}/g, (_, name) => {
    if (values[name] === undefined) throw new Error(`nothing to put in {{${name}}}`);
    return values[name];
  });
}

// --- Fonts: the static weights tools/web/fonts.py makes, else the app's variable font. ---

function fonts() {
  const made = join(here, "dist", "fonts-made");
  const weights = { font400: "Regular", font600: "SemiBold", font800: "ExtraBold", font900: "Black" };
  const files = {};
  const copies = [];
  for (const [key, name] of Object.entries(weights)) {
    const file = join(made, `Inter-${name}.ttf`);
    if (existsSync(file)) {
      files[key] = `Inter-${name}.ttf`;
      copies.push([file, files[key]]);
    } else {
      files[key] = "inter.ttf";
    }
  }
  if (Object.values(files).includes("inter.ttf")) {
    copies.push([join(root, "android", "app", "src", "main", "res", "font", "inter_variable.ttf"), "inter.ttf"]);
  }
  return { files, copies };
}

/** The player may load its own files, and music, covers and answers from the servers the
 *  user names, which can be any address. Nothing else. A TV app's own files are file: ones. */
export function policy(target) {
  const own = target === "web" ? "'self'" : "'self' file:";
  return [
    "default-src 'none'",
    `script-src ${own}`,
    `style-src ${own}`,
    `font-src ${own}`,
    `img-src ${own} data: http: https:`,
    "media-src http: https:",
    "connect-src http: https:",
    `manifest-src ${own}`,
    "base-uri 'none'",
    "form-action 'none'",
    "object-src 'none'",
  ].join("; ");
}

async function player(target) {
  const out = join(here, "dist", target);
  await rm(out, { recursive: true, force: true });
  await mkdir(join(out, "fonts"), { recursive: true });
  const tv = target !== "web";
  const layout = await read(join(here, "static", "layout.css"));
  const colors = await read(join(here, "static", "colors.css"));
  const type = fonts();
  for (const [from, name] of type.copies) await copyFile(from, join(out, "fonts", name));
  let css = fillIn(layout, type.files) + (await read(join(here, "static", "recap.css")));
  if (tv) {
    css += fillIn(colors, tvColors) + (await read(join(here, "static", "tv.css")));
  } else {
    css += fillIn(colors, browserColors(iris.light, "0.24"));
    css += "@media (prefers-color-scheme: dark) {\n" + fillIn(colors, browserColors(iris.dark, "0.32")) + "}\n";
  }
  await writeFile(join(out, "app.css"), css);
  await writeFile(join(out, "app.js"), await bundle(target));

  const head =
    (target === "web" ? '<link rel="manifest" href="manifest.webmanifest">\n' : "") + '<link rel="icon" href="icon.png">';
  // Samsung's own library, for the screen saver; the TV provides it.
  const scripts =
    (target === "tizen" ? '<script src="$WEBAPIS/webapis/webapis.js"></script>\n' : "") + '<script src="app.js"></script>';
  const page = fillIn(await read(join(here, "static", "index.html")), {
    csp: policy(target),
    scheme: tv ? "dark" : "light dark",
    head,
    scripts,
  });
  await writeFile(join(out, "index.html"), page);

  const values = { ...(tv ? tvColors : browserColors(iris.dark, "0.32")), version: pkg.version };
  if (target === "web") {
    await writeFile(join(out, "manifest.webmanifest"), fillIn(await read(join(here, "static", "manifest.webmanifest")), values));
  } else {
    const name = target === "webos" ? "appinfo.json" : "config.xml";
    await writeFile(join(out, name), fillIn(await read(join(here, "packaging", target, name)), values));
  }
  // Drawn by tools/web/icons.py; the packages need them, a test build doesn't.
  const drawn = join(here, "dist", "icons", target);
  if (existsSync(drawn)) for (const file of await readdir(drawn)) await copyFile(join(drawn, file), join(out, file));
  await copyFile(join(root, "LICENSE"), join(out, "LICENSE.txt"));
  // The font's and the icons' own licences go with them.
  const licences = join(root, "android", "app", "src", "main", "assets", "licenses");
  for (const file of ["Inter-OFL.txt", "Apache-2.0.txt"]) {
    if (existsSync(join(licences, file))) await copyFile(join(licences, file), join(out, file));
  }
  console.log(`dist/${target} built`);
}

if (process.argv.includes("--tests")) {
  const folder = join(here, "tests");
  const files = (await readdir(folder)).filter((f) => f.endsWith(".test.ts"));
  await rm(join(here, "dist", "tests"), { recursive: true, force: true });
  await build({
    entryPoints: files.map((f) => join(folder, f)),
    bundle: true,
    platform: "node",
    format: "esm",
    target: "node22",
    outdir: join(here, "dist", "tests"),
    outExtension: { ".js": ".mjs" },
    define: { __TARGET__: '"web"', __VERSION__: JSON.stringify(pkg.version) },
    plugins: [icons],
    logLevel: "warning",
  });
  console.log(`${files.length} test files built`);
} else {
  for (const target of ["web", "webos", "tizen"]) await player(target);
}
