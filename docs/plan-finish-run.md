# Finish run (owner, 29 November 2026)

The owner asked for every remaining feature to be built, on the server, the app and every platform that isn't Apple's, before the next report. Their answers:

- **Installs:** phones may be updated when idle; ask before touching the TV.
- **Companion server:** may be updated when needed: back up first, when nobody is listening, roll back if its check fails.
- **Release:** publish on GitHub Releases when everything passes. GitHub only: no winget, Flathub or Google Play.
- **New screens:** no waiting for mock-ups in this run; follow the design boards and the Android look.
- **Extras:** equalizer (10-band), online lyrics (LRCLIB, off by default, through the companion), an explicit-song filter for kids' profiles, and crossfade (already planned). Not ListenBrainz or Last.fm.
- **More platforms:** LG webOS, Samsung Tizen and a web browser player. No LG or Samsung TV to test on.
- **Cast:** no Encore receiver page; Google's standard screen stays.
- **Testing:** the Windows app may be run on the owner's PC; the watch is tested in CI only.
- **Order:** finish the phone, TV and server first, then Windows and Linux, then web, LG and Samsung.

Builds and tests run in CI. Work lands on the branch `finish` and is merged into main in steps, each with a restore tag. Tick each step as it lands.

## F1. Phone, TV, watch and server

- [x] Online lyrics through the companion: core, server (CORE-API 15, ADR core-0027) and the Android setting; real LRCLIB answers still to be seen.
- [x] Explicit-song filter: core (ADR core-0026; only OpenSubsonic and tagged device files can mark songs) and the Android setting.
- [x] Equalizer (Android): passes CI (7fc2405, ADR android-0011); still to be heard on a device.
- [x] Crossfade (Android): passes CI (7fc2405, ADR android-0011); still to be heard on a device.
- [x] Recap leftovers: core, server (ADR core-0028) and the Android card position and snippets.
- [x] Profile delete queued while the companion is away: core and the Android screens; not yet tried against a real companion.
- [x] Gaps found by the audit (below).
- [ ] The companion on the owner's PC brought up to date.
- [x] Dependabot alerts in the TV simulator's tools (b09f01b).
- [x] The real Encore logo on the Roku tile, splash screen and waiting screen (3fdba58); on the owner's TV since 29 November.

## Gaps the audit found (29 November)

An audit compared the plans with the code. Each item is checked again before it is fixed.

**Privacy and security first** (helpers `finish-account` and `finish-core`)
- [x] Learning off is lost after a profile switch; leaving Private listening turns recording on; Private listening can record in Guest; the Private badge goes stale.
- [x] No way to remove a lost phone (no Devices list or device sign-out in the app; nothing on the server).

**Android accounts** (`finish-account`)
- [x] Silent playback errors; set or remove a profile PIN; server page, sign out and remove; profile management and quick switch; the Privacy page's missing items (passes CI, bd63de8).
- [x] The core calls those screens needed (CORE-API 16).
- [x] The Android screens for them (ADR android-0013, passes CI, c3bf3db).

**Android library and discovery** (next)
- [x] Liked Songs page; playlist reordering; Genres; "How suggestions are doing"; Smart shuffle; full "Why this song" and Not interested; radio from albums, artists and playlists; the mix page's menu; the artist page; Share; library sorts and fast scroll. (passes CI, 17ee802; the parts below wait for core calls)
- [x] The core calls the library screens needed: rename and refresh one mix, sorts by plays and skips, artist top songs and similar artists, Remove from Library, smart shuffle of Up Next (CORE-API 16).
- [x] The Android screens for them, time capsules, several servers in a profile, finding the companion by itself and household learning (ADR android-0013).
- [x] The recap's household card and monthly recap; a song moving over to its copy on another server when one fails; swipe to remove a server. (ADR android-0016)
- [x] Volume normalisation; the playback and lyrics settings; sharing a lyric and full-screen lyrics; like on the notification and in the car (ADR android-0012, passes CI, 60e317d). The crossfade test that failed now and then is fixed.
- [x] Core and screens (CORE-API 17, ADRs core-0034 and android-0016): turn Made for you mixes off, set when mixes refresh, loudness for music on the device, search for lyrics again.
- [x] Recap: past years, card position, song snippets, square sharing, turning it off on one device; the recap widget. A demo library and "Choose what to include" (ADR android-0015, passes CI, 992a8d5).
- [x] Core and screens (CORE-API 17, ADRs core-0034 and android-0016): delete past recaps, a synced "recap off" the server keeps to, the years the server keeps; tags in WAV files (found by the demo library's test).
- [x] Android TV: Sleep mode after a while untouched (off until chosen, on Playback and quality).

**Core and server** (after the current core work)
- [x] Recaps in the export; several servers in one profile; time capsules; the server's status page for jobs, devices and storage; mix feedback and mid-mix refresh; mix rename and one-mix refresh; recap "since" day, monthly and household facts; finding the companion on the home network; household learning (opt-in); the tests reviews asked for (CORE-API 16, ADRs core-0029 to 0033 and server-0001; passes CI, b66fe8f). Not tried against real servers or devices.

**Roku**
- [x] Plays made on the TV reach Encore's history; Encore's mixes on the TV (ADR android-0014, passes CI, e345b1a). Needs the new companion server and phone app; not yet tried end to end.

**Tablets, foldables, watch** (after the above)
- [x] Drag and drop; fold postures; keyboard, mouse and large-window layout; predictive back; touches just after waking (ADR android-0017, passes CI, 62f1ec9). Partly: no modifier keys while dragging, nothing from a page into Now Playing's queue, sheets don't avoid the hinge.
- [x] Watch: "Play on" and songs kept on the watch (downloaded songs only; plays on the watch aren't recorded). Compiled and tested without a watch.
- [x] The rest of those (ADR android-0018): names that scroll in every player, servers that are away, drag refusals and the docked pane, folds, the wake guard for sheets, and the watch's plays, removed profiles, own player and queued transfers (passes CI; not tried on a foldable or a watch).
- [x] Watch apps, polish (30 November; ADRs android-0008 and 0009, "Refinements"): every Wear OS and Pebble screen is photographed in CI (artifacts `encore-showcase-wear`, `encore-showcase-wear-small` and `encore-pebble-pictures`). The owner approves the pictures before 1.1.0; not tried on a watch.

**Tests and documents** (before the release)
- [x] Section 24 checks that need no hardware: control states, right to left, large text, reduced motion, inset lint, swipes, recap snapshots, licences, reproducible builds (passes CI, 4a43733; most cover the main screens only).
- [x] Recap card layouts the snapshots showed: names broken mid-word, text overlapped or clipped, faint lines in the Glass pack, right-to-left mirroring of the story, snapshot cases for every card kind (passes CI, c18a59e).
- [x] README, CHANGELOG, PRIVACY and SECURITY cover TVs, watches and Roku; `release.yml` builds every download (a dry run built all 18 files and their checksums, run 46563835207, cd0936a).

**Left out unless the owner wants them:** a Postgres option, optional server-side encryption, MusicBrainz lookups (they send song details to an outside service).

## F2. Windows and Linux

Stages D1 to D6 of `plan-desktop.md`.

## F3. Web player, LG webOS and Samsung Tizen

- [x] One web code base: a browser layout and the shared TV look (docs/plan-web.md, ADR web-0001, passes CI, 6ed393c).
- [ ] Not tried on a real LG or Samsung TV (none here); a retail Samsung TV needs a package signed with the owner's Samsung certificate.

## Owner's notes, 30 November (after trying the Windows app)

- [x] The wavy progress bar looks right everywhere, especially at the start: full height while playing from the first moment to the last on Windows, Linux, web and Roku (d2b13a4, b03eae7).
- [x] The player never moves with a song's name; long names scroll (hold, glide, hold), "…" with animations off.
- [x] Windows and Linux: dragged songs open a gap, Sleep mode's words glide, the full-screen play button has the phone's proportions, shuffle cycles to Smart shuffle with its symbol, and Autoplay's switch is always reachable (d2b13a4; not yet tried on the owner's PC).
- [x] Playlist covers mix the albums in them, the same way on every version (b03eae7).
- [x] The year recap redesigned around the music, in Material 3 Expressive everywhere but Apple's platforms (approved mock-up, 30 November): Android (ADR android-0020, 966c9b4), Windows and Linux (ADR windows-0009, 8ad04f5), and the web, LG and Samsung players through the companion server (ADR web-0002, 6995d14). Roku and the watches have none. Seen with real listening on one Android phone; elsewhere with made-up data.
- [x] The Windows app runs nicely on a slow PC: on a two-core Celeron, playing uses about 18% of the processor with motion on, about 3% with it off, 1% paused; the wave and names rest behind another window.
- [x] Everything planned is implemented; what a platform can't do is listed with why (docs/platforms.md; Windows, Linux, the web player, the LG and Samsung builds, Roku, the watches and the status page checked on 1 December).
- [x] Then: a Windows on ARM build (ADR windows-0007, built, tested and packaged on GitHub's ARM runner, 5e09a2b and the runtime fix); not tried on a real ARM PC.
- [x] Android with mouse and keyboard, in resizable desktop windows (asked for later, then now; ADR android-0019, passes CI, c3732b6). Partly: no mouse scrollbars, resizable panes, drop-down menus or pinch zoom; not tried on a Googlebook, DeX or a desktop-mode device, and the tablet emulator shows the title bar buttons white on white on light pages.

## F4. Release

Version, changelog, docs, `release.yml` for every download, the GitHub release, and the owner's devices.

## F5. Handover documents (asked on 29 November; written last)

Store rules are checked on the stores' own pages when each guide is written.

- [x] The GitHub page: easy to understand and use without GitHub experience, and still useful to people who know their way around (README, downloads by device, install steps, docs index, contributing, security, issue forms).
- [x] A guide to publishing on Google Play (docs/publishing/google-play.md, 30 November).
- [x] Guides for the Roku Channel Store, Samsung's and LG's TV stores, the Microsoft Store and winget, Flathub, Pebble and the other places (docs/publishing/).
- [ ] Last: the Apple handover (iPhone, iPad, Mac, Apple TV, Watch): which boards and plans apply, what changed while building for Android that they must follow, what the owner needs, and a prompt to paste into a new session.

## Only the owner can do

- Say when the TV may be updated.
- Approve the Windows app's sign-in (Jellyfin Quick Connect).
- Try on real hardware what CI can't: the watch, the car, headphones, the projector.
