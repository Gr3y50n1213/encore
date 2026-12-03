# Encore core API (the contract)

**Version 17** (the leftover calls, 30 November 2026). Core crate version `1.0.0`.

This file is the only thing the platform tracks may rely on. Every public call, event and type of the core is listed here before a platform uses it. A change that breaks a platform gets a line under "Changes" and a request in `docs/requests/` that says what to change.

## Changes

| API version | Phase | What changed |
| --- | --- | --- |
| 0 | 1 | First version: `hello`, `core_version`, `app_name`; token constants |
| 1 | 2 | `EncoreCore`: connect and sign in to Jellyfin (password or Quick Connect), profiles, library sync, browse, search, the queue, playback reporting with the play log, streams, artwork, raw lyrics, events. Nothing from API 0 changed. Kotlin now also needs kotlinx-coroutines (async calls are suspend functions). |
| 1, revised | 2 | Same day, after CI ran the bindings. Each error case carries its sentence as `reason`, no longer `message`, because the Kotlin exceptions clashed with `Throwable.message`. New calls: `clear_listener` (Swift, Kotlin) and `stopEvents` (Dart), which end the events. A platform that copied the first version renames `message` to `reason` in its error handling; nothing else changes. |
| 2 | 3 | Added, nothing removed. Lyrics (`lyrics`, the word-timing-ready model); album and playlist palettes; the skip signal (`skip_next` / `skip_previous` with an origin, `next_target` / `previous_target`, `playback_interrupted`, `playback_seeked`); playlist writes and likes (`drop_preview`, `add_to`, `like`, `unlike`, `are_liked`, `liked_songs`, `remove_from_playlist`, `move_in_playlist`, `rename_playlist`, `undo`, `pending_edits`, `send_edits`); `backup_profile` / `restore_profile`; the error kind `NotAllowed`. `next()` and `previous()` stay, as the button. A platform that switches over every `ErrorKind` adds `NotAllowed`. |
| 2.1 | 3 | Added, nothing removed. Lyrics search: `SearchResults.lyrics` (`[LyricMatch]`) and `fetch_lyrics_ahead(max_songs)`; `search.limits.lyrics` in tokens. Export: `export_profile(profile_id, dest_path)` returns `ExportSummary`. A platform that builds `SearchResults` itself (tests, previews) adds the `lyrics` field. |
| 3 | 4 | Added, nothing removed. The companion server (`connect_companion`, `disconnect_companion`, `sync_status`, `sync_now`, `companion_devices`, `revoke_device`, `delete_profile_everywhere`); profiles on one device (`switch_profile`, `unlock_profile`, `set_profile_pin`, `remove_profile_pin`, `biometrics_changed`, `rename_profile`, `reorder_profiles`, `remove_profile_from_device`, `last_active_profile`); Guest (`start_guest`, `end_guest`, `guest_session`). `ProfileSummary` gains `initials`, `avatar_url`, `locked`, `active`, `needs_sign_in`; `CoreEvent` gains `sync_status`, `remote_change`, `credential` and three kinds. `open_profile` refuses a locked profile until `unlock_profile`; a `SourceToken` with `source_id` 0 is the companion's. New `profiles` tokens. A platform that switches over every `EventKind` adds the three new kinds; one that builds `ProfileSummary` or `CoreEvent` itself adds the fields. |
| 4 | 5 | Added, nothing removed. Smart picks: autoplay fills itself (`refresh_autoplay`, `set_autoplay`), `start_radio`, `smart_shuffle`, `why_this_song`, `more_like_this` / `fewer_like_this`, Not interested (`not_interested_song`, `not_interested_artist`, `remove_not_interested`, `not_interested_list`, `clear_not_interested`), `set_adventurousness` / `adventurousness`, `reset_suggestions`, `clear_listening_history`, `home`, `regenerate_mixes`, `mix`, `pin_mix`, `hide_mix`, `not_in_this_mix`, `save_mix_as_playlist`, `suggestion_stats`; their types. Private listening ends after 2 hours of silence. Queue entries the app chose (Autoplay, Smart shuffle) have `chosen_by` App. A platform that builds `QueueState` itself is unaffected. |
| 5 | 7 | Added, nothing removed. Handoff and remote control (board 12): `output_devices`, `rename_device`, `hand_off_to`, `handoff_ready`, `handoff_failed`, `pull_from`, `dismiss_continue`, `remote_command`, `remote_queue`, `control_only`, `stop_remote_control`; the player reports `playback_paused`, `playback_resumed`, `set_volume_level`; types `OutputDevices`, `OutputDevice`, `OutputState`, `DeviceState`, `RemoteSong`, `HandoffInfo`, `RemoteCommand` (+ `RemoteCommandKind`), `RemoteQueue`, `RemoteQueueItem`. `CoreEvent` gains `output_devices`, `device`, `handoff`, `remote_command` and seven kinds (`DevicesChanged`, `ContinueAvailable`, `HandoffIncoming`, `HandoffConfirmed`, `HandoffFailed`, `RemoteCommand`, `RemoteState`). A platform that switches over every `EventKind` adds the seven; one that builds `CoreEvent` itself adds the fields. |
| 6 | 8 | Added, nothing removed. Downloads and offline (boards 06, 08, 11, 13, 17, 20; docs/adr/core-0017): `download`, `remove_download`, `remove_all_downloads`, `pause_download`, `retry_failed_downloads`, `download_marks`, `downloads_overview`, `download_settings` / `set_download_settings`, `run_downloads` (async) / `stop_downloads`, `refresh_smart_downloads`, `remove_unplayed_downloads`, `set_connectivity`, `search_downloaded`; types `DownloadKind`, `DownloadTarget`, `DownloadState`, `DownloadedItem`, `DownloadMarks`, `DownloadStop`, `DownloadRun`, `DownloadProgress`, `DownloadSettings`, `DownloadsOverview`. `StreamInfo` gains `local` and `cache_key`; `CoreEvent` gains `download` and two kinds (`DownloadsChanged`, `DownloadProgress`). Offline, `play`, `play_next`, `add_to_up_next`, `smart_shuffle`, `jump_to` and `replay_from_history` refuse a song that can't play with `NotAllowed` ("Not downloaded…"), and the queue passes over such songs. A platform that builds `StreamInfo` or `CoreEvent` itself adds the fields; one that switches over every `EventKind` adds the two. |
| 7 | 9 | Added, nothing removed. The sleep timer (PLAN-UX "Sleep timer"; board 31), one per device: `set_sleep_timer`, `extend_sleep_timer`, `cancel_sleep_timer`, `restore_sleep_timer` (Undo), `sleep_timer`, `sleep_timer_ended`, `sleep_fade_plan`, and `set_sleep_timer_seconds` (testing only); types `SleepTimer`, `SleepTimerSpec`, `SleepTimerMode`, `SleepFadePlan`, `SleepFadeAction`. `CoreEvent` gains `sleep_timer` and the kind `SleepTimerChanged`. The device registry (`device.sqlite`) gains the `sleep_timer` table. A handoff to another device ends this device's timer. A platform that builds `CoreEvent` itself adds the field; one that switches over every `EventKind` adds the kind. |
| 7 | 9 | Also added, nothing removed. Widgets (PLAN-UX section 20; board 34): the core keeps a per-profile snapshot file, `<data_dir>/widgets/<profile_id>/snapshot.json` (schema 1) with cover thumbnails in `art/`, for widgets that never open the database or call the network; `widget_snapshot()` reads the open profile's; `play_mix(mix)` starts a mix or Next up. Each song, mix and album in it carries its album's color `palette` (`WidgetPalette`), made once per cover by the debounced writer (one small PNG, the same work as `album_palette`; the app's own calls reuse it). Types `WidgetSnapshot`, `WidgetSong`, `WidgetMix`, `WidgetAlbum`, `WidgetPalette`, `WidgetPrivacy`, `MixRef`, `MixRefKind`. `CoreEvent` gains `widget_profile_id` and the kind `WidgetSnapshotChanged`. Removing a profile also deletes its widget folder. A platform that builds `CoreEvent` itself adds the field; one that switches over every `EventKind` adds the kind. |
| 8 | 10 | Added, nothing removed. Sound analysis (docs/adr/core-0019 and core-0020): `set_sound_model`, `sound_settings` / `set_sound_settings`, `sound_status`, `run_sound_analysis` (async) / `stop_sound_analysis`, `retry_unreadable_sounds`, `delete_sound_analysis`, `train_ranker_if_due` (async), `moods`; types `MoodTile` and `MixKind::Mood`; types `SoundSettings`, `PowerState`, `SoundStop`, `SoundRun`, `SoundStatus`. `CoreEvent` gains `sound` and the kind `SoundAnalysisChanged`. The profile database gains the `sound_profiles` table (migration 9). `Song` (the engine's, and the catalog the device sends the companion server) gains an optional `sound`; a catalog without it still loads. The smart-picks engine uses what songs sound like when it has it (similarity, candidates, flow, Why this song's "sounds like" songs). `Response` in `encore-sources` gains `content_range_total` (Rust only). A platform that builds `CoreEvent` itself adds the field; one that switches over every `EventKind` adds the kind. The Dart bridge's `frb_generated.rs` and all three bindings were regenerated. |
| 8 | 10 | Also added, nothing removed (24 November 2026). `delete_playlist`. Writes: a 403 means "not yours to change" (no longer an ended sign-in); a playlist the server refuses changes to is made again as the user's own (`docs/core` edits, `fork_playlist`); a pull never removes a playlist the server hasn't made yet. |
| 9 | 12 | Added, nothing removed (24 November 2026, ADR core-0021). Navidrome and other OpenSubsonic servers: `check_address` also recognises them; `ServerCheck` gains `kind` (`ServerKind`: `Jellyfin`, `Subsonic`); `sign_in` signs in to either (Subsonic keeps the user name and a salted token, never the password); Quick Connect stays Jellyfin's. A platform that builds `ServerCheck` itself adds the field; one that switches over every enum adds `ServerKind`. |
| 10 | 12 | Added, nothing removed (26 November 2026, ADRs core-0022 and core-0023). Emby: `check_address` also recognises it (from the same `/System/Info/Public` reply that names Jellyfin, so Jellyfin and Subsonic are found exactly as before); `ServerKind` gains `Emby`; `sign_in` signs in to it with a user name and password like Jellyfin; Quick Connect is Jellyfin's only (`quick_connect_start` on Emby fails with `QuickConnectDisabled`, and the source's `quick_connect` capability is off). `ServerRow.kind` and the stored source kind can be `"emby"`. Two error sentences no longer name Jellyfin only (`NotJellyfin`: "This isn't a Jellyfin, Emby or Subsonic server"; `UnsupportedVersion`: "This server runs version …"); the kinds are unchanged. A platform that switches over every `ServerKind` adds `Emby`. Plex Media Server: `check_address` also recognises it (`ServerKind::Plex`, `server_id` is its `machineIdentifier`), after Jellyfin and Subsonic and also on Plex's port 32400. Signing in is the plex.tv link: `plex_link_start`, `plex_link_wait`, `plex_sign_in`, `plex_link_cancel`; types `PlexLinkStart`, `PlexServerChoice`. `ServerRow.kind` can be "plex". A platform that switches over every `ServerKind` adds `Plex`. |
| 11 | 12 | Added, nothing removed (26 November 2026, ADR core-0024, mock-up 49). Music files on the device as a source in the open profile: `local_folders`, `add_local_folder`, `remove_local_folder`, `set_local_folder_available`, `local_known_files`, `local_add_file`, `local_refresh`, `local_finish_look`, and `create_device_profile` for a profile with no server; types `LocalFolderInfo`, `LocalKnownFile`, `LocalFoundFile`. `ServerRow.kind` can be "local". `AlbumSummary` gains `on_device` (only on this device). `stream_for` returns `local = true` with the file's own address for the device's songs, and for a server's song whose copy is on the device; those count as playable offline in `download_marks`. A platform that builds `AlbumSummary` itself adds the field. |
| 12 | 11 | The year recap: `recap(year, packs, southern, utc_offset_minutes)` (async) gives the recap data document as JSON, and `recap_years()` lists the kept years. Nothing earlier changed. |
| 13 | 12 | Added, nothing removed (28 November 2026, ADR android-0010). `quick_connect_authorize(code)` (async): approve the six-digit Quick Connect code another device shows, so it signs in as the open profile's Jellyfin user. Fails with `NotAllowed` (not six digits), `QuickConnectDisabled` (no Jellyfin source), `QuickConnectExpired` (the server doesn't know the code) or `SessionExpired`. |
| 14 | 12 | Added, nothing removed (29 November 2026, ADR android-0010). `song_origins(song_ids)`: for each song from a Jellyfin source, its server id and item id (`SongOrigin`), so a TV signed in to that server can fetch it itself. `songs_from_server(server_id, item_ids)`: this library's songs for those items, in order, unknown ones left out. `take_over_queue(server_id, item_ids, current, shuffle)`: the queue becomes what that other player is playing (earlier ones in History, unknown items left out, `NotFound` when the current one is unknown); the open play is closed and `undo_queue` works. All synchronous. |
| 15 | 11 | Year recap leftovers (ADR core-0028): `recap` now asks the profile's companion server first (it builds the same recap from every device's plays, on 1 December, from 1 January as late plays arrive, locked on 8 January) and keeps a locked year from it; a device keeps its own lock only without a companion. New `recap_progress(year)` / `set_recap_progress(year, card, finished)` (`RecapProgress`, synced), `recap_songs(song_keys)` (`RecapSong`, a song card's snippet), and the Dart bridge's `recap` / `recap_years`. The engine now gets sound fingerprints (the mood arc) and, for a profile that hides explicit songs, the kid's rules. Server: `PUT /recap/context`, `GET /recap/{year}`, the hourly job. |
| 15 | 12 | Hide explicit songs (ADR core-0026): `explicit_filter()` and `set_hide_explicit(hide, pin)` (`ExplicitFilter`, `ExplicitSource`). While on, songs marked explicit leave every list, search, the queue, smart picks, Home, widgets, downloads and handoff, and `stream_for`, `song`, `play` (the tapped song), `play_next`, `add_to_up_next` (all of them), `download` (a song) and `take_over_queue` refuse them with `NotAllowed`; `lyrics` gives None. Only OpenSubsonic and the device's files can mark songs. Profile database migration 10. |
| 15 | 4 | Online lyrics (ADR core-0027): `online_lyrics()` / `set_online_lyrics(enabled)` (`OnlineLyrics`, `OnlineLyricsState`), LRCLIB through the companion server, off by default. `SongLyrics` gains `provider` ("LRCLIB" when `origin` is Provider). `Response` in `encore-sources` gains `retry_after_s` (Rust only). Server: `POST /lyrics/lookup`, `ENCORE_ONLINE_LYRICS`. |
| 15 | 4 | A delete that waits (board 19): `delete_profile_everywhere_or_queue(profile_id, typed_name)` gives `ProfileDeletion`; `pending_profile_deletes()`, `finish_profile_delete(profile_id, companion_token)`, `cancel_profile_delete(profile_id)`; types `PendingDelete`, `PendingDeleteState`, `ProfileDeletion`. `delete_profile_everywhere` is unchanged (it still refuses while the companion is away) and now also removes the profile from the device registry. Device registry migration 4. |
| 15 | 5 | What is recorded holds by itself: Learn from my listening is kept in the profile and in force on every opening and switch; new `listening_state()`, `set_learning(on)`, `set_private_listening(on)` (`ListeningState`); `CoreEvent` gains `listening` and the kind `ListeningChanged` (every change, Private's end after 2 hours of silence included, from a timer). Private listening survives a restart until it runs out. `set_listening_mode`: `Normal` turns learning on and Private off, `Private` turns Private on, `LearningOff` turns learning off and leaves Private on, and every mode but `Guest` is refused (`NotAllowed`) during Guest. A platform that switches over every `EventKind` adds the kind; one that builds `CoreEvent` or `SongLyrics` itself adds the field. |
| 15 | 4 | A lost phone stays out: `forget_device(device_id)` (async). A device signed out with `revoke_device` can no longer sign itself back in with its media-server token; it can once another device forgets it (or the server's owner runs `encore-server forget-device`). Server: `DELETE /devices/{id}?forget=true`; `encore-server devices`, `revoke-device <id>`, `forget-device <id>`. |

| 16 | 3 | Added, nothing removed (request android-0001). `AlbumSort` and `SongSort` gain `MostPlayed` and `FewestSkips`, from this profile's play log (a play: 30 seconds heard or to the end; a skip: one that reads as "less like this"; ties by title). `media_libraries(source_id)` (async) and `set_included_libraries(source_id, ids)` (`MediaLibrary`): which of a server's music libraries the next sync mirrors, all by default. A platform that switches over every `AlbumSort` or `SongSort` adds the two. |
| 16 | 5 | Added, nothing removed (ADR core-0029). `rename_mix(mix_id, title)` (empty brings the old name back) and `refresh_mix(mix_id)` (other songs for one mix). Mixes answer to what is skipped: three early skips in a row inside a mix quietly swap what is left of it in Up Next (a `QueueChanged`), a song skipped within 30 s inside a mix stays out of mixes for two weeks, a mood played through (over 70%) counts for more, and one skipped through (60% or more) rests for two weeks. |
| 16 | 11 | No call changed. `export_profile` writes the locked year recaps under `recaps` (docs/core/EXPORT-FORMAT.md); it used to write an empty list. |
| 16 | 11 | Added, nothing removed (ADR core-0030). The recap now says "since" in the year a profile began. `recap_month(year, month, packs, southern, utc_offset_minutes)` (async): the monthly recap, the same document with `month`. Household learning, opt-in: `household_learning()` / `set_household_learning(on)` (async, `HouseholdLearning`), a new rotating beat `householdDeepCut` (`song`, `others`, `listeners`) in the server's recap, and co-listen counts in smart picks. `WidgetSnapshot` gains `recap` (`WidgetRecap`; the file's `recap` is no longer always null). A platform that builds `WidgetSnapshot` itself adds the field; one that draws recap beats adds `householdDeepCut`. Server: `GET`/`PUT /household`, `GET /household/co-listens`. |
| 16 | 5 | Added, nothing removed. Time capsules: `time_capsules(southern)` and `MixKind::Capsule`; open one with `mix(mix_id)`. A platform that switches over every `MixKind` adds `Capsule`. |
| 16 | 18 | Added, nothing removed (ADR core-0031): several media servers in one profile. `add_server`, `add_server_quick_connect_wait`, `add_server_plex` sign in into the open profile; the library merges them (a song, album or artist on two servers is listed once, from the server added first); `stream_for` plays the best signed-in copy and `stream_fallbacks` lists the others; `server_problems()` (`ServerProblem`). Changed behavior: `sync_library` fails only when every server failed (one failure otherwise goes to `server_problems`), and `connect_companion` tries each server's sign-in. Profile database migration 11. |
| 16 | 18 | Added, nothing removed (ADR core-0032). `discover_companions(timeout_ms)` (async, `FoundCompanion`): the companion servers answering on the home network. Server: UDP 8097, `ENCORE_DISCOVERY`, `ENCORE_ANNOUNCE_URL`, `ENCORE_SERVER_NAME`. |
| 16 | 4 | Added, nothing removed (boards 14, 18 and 19). `rename_server(source_id, name?)`, `check_server(source_id)` (async, `ServerHealth`), `sync_listening()` / `set_sync_listening(on)`, `connections()` / `record_connection(url)` (`ContactedAddress`), `set_profile_avatar(profile_id, image_path?)`, `sign_out_profile(profile_id, tokens)` (async). A new database for the device, `connections.sqlite`. |
| 16 | 5 | Added, nothing removed (boards 06, 13 and 35; ADR core-0033). Remove from Library: `remove_from_library(song_ids)`, `removed_from_library()`, `restore_to_library(song_keys)` (`RemovedSong`), synced; profile database migration 12. The artist page: `artist_top_songs(artist_id, limit)`, `similar_artists(artist_id, limit)`. `smart_shuffle_up_next()`; turning shuffle off now drops Smart shuffle's suggestions from Up Next. Fixed: a like or unlike made while a sync was running could be undone by that sync. |
| 17 | 4 | No call or type changed (30 November 2026, ADR core-0036). `pin_mix` and `hide_mix` now sync between the profile's devices and to the companion server (a pinned mix with its songs, its name and later changes); `home`'s shelf can then hold pins made elsewhere, more than 10 if two devices pinned while apart. `GET /tv/mixes` gives the pinned mixes first and leaves hidden ones out, also with Made for you off.
| 17 | 4 | Added, nothing removed (30 November 2026, ADR core-0036, extended). `hidden_mixes()` (`HiddenMix`) and `unhide_mix(mix_id)`: what was hidden from today's set, and Show again. No call or type changed for ADR core-0037: a companion server restored from a backup says so, and the core sends this device's changes again. No existing type changed, so no platform has to change code. |
| 17 | 4 | No call or type changed (30 November 2026, ADR core-0035). `Song.track_gain_db` and `album_gain_db` are also filled for a song whose source gives neither, from the loudness the sound analysis measured on this device or, through the companion, on another (the album's once every song of it is analysed), and from an Opus file's `R128_*_GAIN` tags. |
| 17 | 4 | Added, nothing removed (30 November 2026, ADR core-0034). Choices that sync: `recap_enabled()` / `set_recap_enabled(on)` (Recap off, which the companion server keeps to), `delete_past_recaps()`, `mix_settings()` / `set_mix_settings(enabled, refresh_hour)` (`MixSettings`). `recap_kept_years()` (async) adds the years the companion keeps. `recap` and `recap_month` of a deleted year fail with `NotFound`. `refresh_lyrics(song_id)` (async) looks again. Music on the device now carries its ReplayGain tags (`Song.track_gain_db`, `album_gain_db`) and a WAV file's LIST/INFO tags; files are read once more at the next look. The widget file has no `recap` while the recap is off. No existing type changed, so no platform has to change code. Server: `GET /recap`, `again` in `POST /lyrics/lookup`. |
| 17 | 12 | Added, nothing removed (stage D3 of the desktop app, ADR windows-0002). `trusted_certificate(url)` and `fetch_image(url, headers)` (async), for a platform whose own player and image loader must trust a self-signed server. Dart also gains `plex_link_start`, `plex_link_wait`, `plex_sign_in` and `plex_link_cancel` (with `PlexLinkStart` and `PlexServerChoice`), which it lacked. A platform that implements the whole Dart `Encore` interface (test stand-ins) adds nothing it does not call. |

## How every platform gets the core

| | Apple (Swift) | Android (Kotlin) | Windows and Linux (Dart) |
| --- | --- | --- | --- |
| Generated code | `core/bindings/swift/`: `EncoreCore.swift`, `EncoreCoreFFI.h`, `EncoreCoreFFI.modulemap` | `core/bindings/kotlin/uk/gcartee/encore/core/encore_core.kt` | The Dart package at `core/bindings/dart/` (`encore_core`) |
| Generator | UniFFI 0.32.2 | UniFFI 0.32.2 | flutter_rust_bridge 2.13.0 |
| Rust crate to build | `encore-core` (`core/encore-core`) | `encore-core` | `encore-dart` (`core/encore-dart`), which wraps `encore-core` |
| Library to build | static library `libencore_core.a` for each Apple target, packaged as an XCFramework by the Apple track | `libencore_core.so` for each Android ABI, in `jniLibs/<abi>/` | `encore_dart.dll` (Windows), `libencore_dart.so` (Linux) |
| Runtime dependency | none | JNA (`net.java.dev.jna:jna`, the `@aar` build on Android) and kotlinx-coroutines. The Android track chooses and licence-checks the versions; CI tests with JNA 5.17.0 and kotlinx-coroutines 1.11.0 | `flutter_rust_bridge` 2.13.0 (Dart package, exact version) |
| Package or module | Swift module `EncoreCore` (the FFI module is `EncoreCoreFFI`) | `uk.gcartee.encore.core` | `package:encore_core/encore_core.dart` |
| The API object | `EncoreCore` | `EncoreCore` | `Encore` (same calls, errors flattened to `ApiError`) |
| Token constants | `core/bindings/tokens/EncoreTokens.swift` | `core/bindings/tokens/EncoreTokens.kt` (package `uk.gcartee.encore.tokens`) | `package:encore_core/encore_tokens.dart` |

Rules for every platform:

- Build the library from the **same commit** as the generated code you use. UniFFI checks API checksums when the library loads and fails if they differ.
- Never edit generated files. When something is missing, write a request (`docs/requests/`).
- Each platform builds the core for its own targets inside its own folder, with `cargo build --release` from `core/` (`--target <triple>`). The Rust source stays in `core/`.
- Apple: the static library needs the system libraries rustc lists with `--print native-static-libs`. CI's `apple` job prints them for every target (today `-lSystem -lc -lm` plus the Security and CoreFoundation frameworks the certificate check uses).
- Android: link with NDK r28 or later, which aligns to 16 KB by default, or pass `-Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384`. The `android` job in `core.yml` shows a working setup. Certificate checks use the operating system's verifier. On Android, call `EncoreTls.initialize(applicationContext)` once at start, before the first https connection; it's in `core/bindings/kotlin-android/uk/gcartee/encore/core/EncoreTls.kt`. The app build also needs the verifier's Kotlin component (request `core-0001-android-tls-init`). Until the call runs, https fails with a message saying so; nothing crashes, and plain http on the local network still works.
- Regenerate everything with `make bindings tokens` in `core/`. The Dart bindings need flutter_rust_bridge_codegen 2.13.0 and a Dart SDK; without them, run the `core` workflow by hand with "regenerate" ticked and take the files from its artifact.

### Starting Android, Windows and Linux (Phase 6)

Phase 6 builds Phases 2 to 5 on Android (Media3) and on Windows and Linux (Flutter with the Rust audio engine). Everything those phases need is in the calls below; nothing in the core is Apple-only. A checklist per platform:

| | Android | Windows and Linux |
| --- | --- | --- |
| The core | `libencore_core.so` per ABI in `jniLibs/` (CI's `android` job builds all four, 16 KB aligned) plus the Kotlin bindings; JNA's `@aar` build and kotlinx-coroutines | `encore_dart.dll` / `libencore_dart.so` from `encore-dart`, and the `encore_core` Dart package |
| At start | `EncoreTls.initialize(applicationContext)` before the first https connection (request core-0001) | nothing |
| Data folder (`CoreConfig.data_dir`) | the app's files directory | the app's support folder (Windows `%APPDATA%`, Linux `$XDG_DATA_HOME`) |
| Tokens (`SignedIn.token`, `CredentialChanged`) | Android Keystore (an encrypted store keyed by it) | Windows Credential Manager; Linux Secret Service (libsecret) |
| The player | Media3 ExoPlayer: `stream_for` with `headers`, `set_playback_capabilities` once | `core/encore-audio` (the Windows and Linux track's): plays `StreamInfo.url` with its `headers`, and reports exactly as AVPlayer and ExoPlayer do: `playback_started`, `playback_progress`, `playback_ended`, `playback_seeked`, `playback_interrupted`, and from Phase 7 `playback_paused` / `playback_resumed` / `set_volume_level`. It needs nothing else from the core. |
| Media controls | MediaSession from `NowPlaying` and `QueueChanged`; buttons call `skip_next(Headset)` and the rest | SMTC (Windows) and MPRIS (Linux) the same way, origin `Keyboard` or `Headset` |

**On the owner's Android phones** (Phase 6, `tools/android-smoke`): the Kotlin smoke test, library flow included, ran on ART through `app_process` with the real `libencore_core.so` and JNA's Android build. It passed on Android 16, 14 and 13, arm64-v8a and armeabi-v7a, including the https guard before `EncoreTls.initialize`. Results: docs/core/REVIEW-PHASE6.md. **The same answers everywhere**: every smoke test prints a `parity` value (a hash of the library flow's results). Swift, Kotlin and Dart on Linux, Windows, macOS, the iOS Simulator and the phones all print `c5f1d3b2`, and CI fails on any difference.

## Threading, errors and privacy

- **Threads.** Every call may be made from any thread. Calls marked *async* are `async throws` in Swift, `suspend` in Kotlin and `Future` in Dart; they run on the core's own small runtime. Every other call is synchronous, reads the on-device mirror and returns in milliseconds, so it is safe on the main thread. Search stays under 50 ms on 50,000 songs (`search.budgetMs`, measured in CI).
- **Events** go to the listener on a core thread: hop to the UI thread before touching UI.
- **Errors** are one error type with one case per reason, each with a `message` sentence a person can act on (boards 18, 20 and 21): `InvalidAddress`, `InsecureAddress`, `Unreachable`, `CertificateUntrusted { sha256 }`, `NotJellyfin`, `UnsupportedVersion`, `WrongCredentials`, `SessionExpired`, `QuickConnectDisabled`, `QuickConnectExpired`, `QuickConnectCancelled`, `NotFound`, `Server { status, detail }` (show `detail` in a "Details" disclosure), `NoProfile`, `Storage`, `Internal` and `NotAllowed` (Guest saving, a drop on an album, a read-only playlist, an Undo too late: the `reason` says which). Each case carries the sentence as `reason`, because Kotlin exceptions already have a `message`. Swift: `EncoreError.WrongCredentials(reason:)`. Kotlin: `EncoreException.WrongCredentials`; show `e.reason` to the user, because `e.message` reads `reason=<text>`. Dart: `ApiError` with `kind` (an `ErrorKind`), `message`, and `sha256`, `status` and `detail` where they apply.
- **Tokens never live in the core.** Signing in returns `SignedIn.token`. Store it in the keychain or keystore under `SignedIn.credential_key`. When the app starts, read it back and pass it to `open_profile`. The core keeps it in memory only, never writes it to disk or a log, and leaves it out of every `Debug` print. Stream and artwork URLs carry it, so never log those either.
- **Nothing leaves the device** except calls to the user's own media server. No telemetry.

## Starting up

```
EncoreCore(config)                  CoreConfig { data_dir, device_id, device_name, platform }
  set_listener(listener)            events: see below
  profiles()                        the profiles on this device, with their credential keys
  open_profile(id, tokens)          tokens read from the keychain; a play left open by a crash is closed
  sync_library()                    async; first a full sync, then deltas
```

`device_id` is stable per installation; the app stores it. `data_dir` is a folder the app owns; each profile is `profiles/<profile_id>/library.sqlite` inside it.

## Calls

Inputs and outputs use the types under "Types". "async" marks calls that wait on the network.

### Connect and sign in (boards 18 and 21)

| Call | Returns | Notes |
| --- | --- | --- |
| `check_address(address)` async | `ServerCheck` | What the user typed: a bare host, a host and port, or a full URL. `https` is added when missing. Without a port it tries 443, then 8920, then plain http on 8096 for local addresses only. Plain http to a public address fails with `InsecureAddress`. `plain_http_on_local_network` asks for the quiet warning. A self-signed certificate fails with `CertificateUntrusted { sha256 }`. |
| `trust_certificate(address, sha256)` | – | After the user saw the fingerprint and chose to trust it. Then call `check_address` again. The pin is saved with the server on sign-in. |
| `sign_in(base_url, username, password)` async | `SignedIn` | The password is sent once and never kept. `WrongCredentials` on a wrong password. Opens the account's profile. Works for every `ServerKind`: Jellyfin and Emby keep their access token, Subsonic a salted token (ADR core-0021, core-0022). |
| `quick_connect_start(base_url)` async | `QuickConnectStart` | The 6-character code and its expiry (`library.quickConnectExpirySeconds`, 300). `QuickConnectDisabled` when the server has it off, and always on Emby, which has none (show the button for `ServerKind::Jellyfin` only). |
| `quick_connect_wait()` async | `SignedIn` | Returns once the code is approved on another device. Fails with `QuickConnectExpired` or `QuickConnectCancelled`. |
| `quick_connect_cancel()` | – | Cancel on board 21. |
| `quick_connect_authorize(code)` | – | "Sign in a TV" (async): approves the code another device shows. Jellyfin only. |
| `plex_link_start()` async | `PlexLinkStart` | Plex (ADR core-0023). A four-character `code` to enter at `link_url` (plex.tv/link), and `auth_url`, Plex's sign-in page with the code filled in, for an "Open in browser" button. `expires_in_seconds` comes from plex.tv (usually 900). Calling it again starts over. This call and `plex_link_wait` are the only ones that reach plex.tv. |
| `plex_link_wait()` async | `[PlexServerChoice]` | Returns once the code is approved, with the account's Plex Media Servers. When `check_address` found a Plex server, pick the choice with the same `server_id` for the user; otherwise let them choose (`owned` false: a friend's server). Fails with `QuickConnectExpired` (the code expired: start again), `QuickConnectCancelled`, `NotFound` (no server on the account), `Unreachable` (plex.tv not reachable) or `WrongCredentials` (plex.tv refused the approval). Calling it again after it returned gives the same list. |
| `plex_sign_in(server_id)` async | `SignedIn` | Signs in to that server: its addresses are tried local first and https first, and the first that is this server and takes its token is kept, with the others to fall back on. Opens the account's profile as `sign_in` does. `SignedIn.token` (store it in the keychain as for every source) holds only that server's token and addresses, never the account's. Fails with `Unreachable` (no address answered: the server may be off), `CertificateUntrusted { sha256 }` (trust it, then call `plex_sign_in` again), `WrongCredentials`, `NotFound` (not one of the listed servers) or `QuickConnectExpired` (no approved link: start again). The account token is forgotten once this succeeds. |
| `plex_link_cancel()` | – | Cancel on the link screen: the wait ends with `QuickConnectCancelled` and an approved account is forgotten. |

### Profiles

| Call | Returns | Notes |
| --- | --- | --- |
| `profiles()` | `[ProfileSummary]` | The switcher's list (board 14): the open profile first, then the user's order. Each has `credentials` (where each token is kept; `source_id` 0 is the companion server's), `display_name` (the name set here, or the media-server user name), `initials` (the avatar fallback), `avatar_url` (the media server's user image, served without a token; load it like artwork; null shows initials), `locked` (a PIN is set), `active`, and `needs_sign_in` (the media server ended the sign-in: show "Sign in again"; the data stays). |
| `open_profile(profile_id, tokens)` | – | `tokens`: `[SourceToken]` read from the keychain, the companion's included (`source_id` 0: sync starts by itself). A source without a token is browsable offline and reports `signed_in = false`. The profile's last queue loads, paused. A locked profile is `NotAllowed` until `unlock_profile`. Open `last_active_profile()` at launch. |
| `switch_profile(profile_id, tokens, keep_playing)` | `QueueState` | Async. Board 14, item 2: this profile's unsent changes go first (3 s at most), its queue is kept, and the other opens with its own queue, paused. `keep_playing` true ("Keep playing"): the current queue moves over instead; keep the audio going and call `playback_started` again, so the rest of the song counts for the new profile. Then cross-fade, reset to Home. |
| `unlock_profile(profile_id, pin?)` | – | Before switching to or opening a locked profile; each unlock is used by the next opening. `pin` null: your biometric check (Face ID, Touch ID, Windows Hello) passed. Wrong PINs: `NotAllowed` with "Wrong PIN"; after 5, "Too many wrong tries. Try again in 30 s." (then longer); even the right PIN waits. After `biometrics_changed()`, the PIN is needed once. |
| `set_profile_pin(profile_id, pin)` / `remove_profile_pin(profile_id)` | – | The open profile only (Manage profiles). 4 to 6 digits (`profiles` tokens). A screen lock, not encryption. |
| `biometrics_changed()` | – | Call when the device's enrolled biometrics change: every PIN is needed once. |
| `set_profile_avatar(profile_id, image_path?)` | – | API 16, board 14 "change the avatar": the path of a PNG, JPEG or WebP the app already cropped (at most 5 MB), copied; null returns to the server's user image or the initials. This device only. `ProfileSummary.avatar_url` is then a `file:` address. |
| `sign_out_profile(profile_id, tokens)` async | `bool` | API 16, board 14 "Sign out", for any profile, open or not (an open one is closed): hand over its keychain tokens; each server (and the companion, `source_id` 0) is told, the profile stays and reads `needs_sign_in`. False when a server couldn't be reached. Then delete its keychain entries. |
| `rename_profile(profile_id, name?)` / `reorder_profiles(profile_ids)` | – | Manage profiles. Null name: back to the media-server name; at most 40 characters. |
| `remove_profile_from_device(profile_id)` | – | Board 14, item 3, after its confirm sheet: deletes this device's copy only (its companion data stays). Then delete its keychain entries. |
| `last_active_profile()` | `profile_id?` | The profile to open at launch. |
| `start_guest()` / `end_guest()` | `QueueState` | Board 14, item 5, on the open profile: nothing is recorded, recommended or synced; likes and playlists are refused (`NotAllowed`); the queue starts empty and the profile's own queue comes back at the end. Show "Guest, nothing is saved". |
| `guest_session()` | `GuestSession?` | `started_utc_ms`, `ends_if_idle_utc_ms`. Guest ends by itself after `profiles.guestIdleHours` without playing (null then, and the queue is back), and when a profile opens. |
| `close_profile()` | – | Ends the current play as "ended by the system". |
| `current_profile()` | `profile_id?` | |
| `backup_profile(profile_id, dest_path)` | – | A consistent copy of the profile's database, safe while playing: library, history, settings; never tokens. Blocking: call off the main thread. |
| `export_profile(profile_id, dest_path)` | `ExportSummary` | Board 19, item 5: one JSON file with the play log, likes, playlists (songs in order), settings and recent searches, in the open format of [EXPORT-FORMAT.md](EXPORT-FORMAT.md); never tokens. Reads through its own connection, so playback carries on. `ExportSummary`: `plays`, `likes`, `playlists`, `playlist_songs`, `bytes` for the finished row. `NotAllowed` in Guest mode ("Nothing is saved in Guest mode"). Blocking: call off the main thread and show the progress row until it returns, then hand the file to the share sheet. |
| `restore_profile(profile_id, from_path)` | – | Checks the file first (intact, an Encore profile, not from a newer app); if it fails nothing changes. The replaced database is kept as `library.sqlite.before-restore`. Closes the profile if it was open; open it again with its tokens. The core also keeps a copy before every schema upgrade (`library.sqlite.before-v<N>`, the newest two). |

### Companion server and sync (plan section 5; boards 18 and 19)

The companion server is optional: without it everything works on this device and nothing syncs. Design: docs/adr/core-0009 and core-0010; the server's own API is docs/api/openapi.yaml.

| Call | Returns | Notes |
| --- | --- | --- |
| `discover_companions(timeout_ms)` | `[FoundCompanion]` | API 16 (ADR core-0032). Async. Searches the home network for companion servers for up to `timeout_ms` (500 to 10,000; use 3,000): `url`, `name`, `version`. Show them, with the address, and connect only the one the listener picks. Empty when none answers; the typed address still works. Android: hold a Wi-Fi multicast lock meanwhile. |
| `connect_companion(url)` | `SyncStatus` | Async. The address the user typed (`encore:8097`, `https://music.example.com`): https anywhere, plain http only on the home network (`InvalidAddress` otherwise). Needs the open profile signed in to its media server (`SessionExpired` otherwise); `NotAllowed` in Guest. Sends that token once so the companion can check it. A `CredentialChanged` event follows: store the token in the keychain under the profile's `source_id` 0 key. Sync then runs by itself. |
| `disconnect_companion()` | – | Async. Stops syncing; this device is signed out there when reachable; everything stays here. `CredentialChanged` with an empty token: delete the keychain entry. |
| `sync_status()` | `SyncStatus` | The sync row: `state` (NotConnected, Idle, Syncing, Offline, SignedOut), `pending` ("Waiting to sync"), `last_synced_utc_ms`, `server_url`, `reason` (for Offline and SignedOut). Changes arrive as `SyncStatusChanged`. SignedOut: the server no longer accepts this device (signed out elsewhere, or the profile deleted there), or its saved sign-in is gone; it reads the same after a restart: offer "Connect again"; nothing local was lost. Offline while either sending or receiving fails; `reason` says what to check (Tailscale, the home network), and `last_synced_utc_ms` moves only while both work. |
| `sync_now()` | `SyncStatus` | Async. Send and receive at once (pull to refresh). |
| `companion_devices()` | `[CompanionDevice]` | Async. The Devices list: `device_id`, `name`, `platform`, `added_utc_ms`, `last_seen_utc_ms`, `signed_out`, `this_device`. |
| `revoke_device(device_id)` | – | Async. Sign a device out everywhere (a lost phone): its requests stop at once and its live link closes. From API 15 it can't sign itself back in, even with its media-server sign-in, until it is forgotten. |
| `forget_device(device_id)` | – | Async (API 15). A signed-out device (`signed_out`) may sign in again (it was found); its row leaves the list. `NotFound` for a device still signed in. The server's owner can do the same on the server: `encore-server devices`, `revoke-device <id>`, `forget-device <id>`. |
| `delete_profile_everywhere(profile_id, typed_name)` | – | Async. Board 19's delete, for the open profile, after its confirm sheet: `typed_name` must be the profile's `display_name` (`NotAllowed` otherwise). Deletes it on the companion server (every device stops syncing), then this device's copy; the media-server account and music are never touched. If the companion can't be reached nothing is deleted (`Unreachable`): say so and offer to try again. Then delete every keychain entry of the profile. Prefer the next call. |
| `delete_profile_everywhere_or_queue(profile_id, typed_name)` | `ProfileDeletion` | Async (API 15). The same, but a companion that can't be reached doesn't stop it: the profile goes from this device at once and `waiting` is the "Waiting to finish on server" row. `finished`: delete every keychain entry of the profile. Not finished: delete them all except `waiting.credential_key` (the companion token, needed to finish). |
| `pending_profile_deletes()` | `[PendingDelete]` | The waiting rows, oldest first: `display_name`, `server_url`, `credential_key`, `queued_utc_ms`, `last_try_utc_ms?`, `reason?`, `state` (`Waiting`: "Waiting to finish on server" with Try again; `SignInNeeded`: the server no longer takes this device: connect the account to it again, which finishes it, or delete it from another device). Show them on Privacy and data even with no profile open. |
| `finish_profile_delete(profile_id, companion_token)` | `ProfileDeletion` | Async. Call at launch, when the network comes back and on Try again, with the token kept under `credential_key`. `finished`: delete that keychain entry. Otherwise `waiting` says why; when `token` is set, store it under the key first (the old one no longer works). Connecting the same account to that companion again (`connect_companion`) also finishes it, before the profile starts afresh there. |
| `cancel_profile_delete(profile_id)` | – | Stop waiting (its data stays on the server: say so). Then delete the companion keychain entry. |

**What syncs.** Plays (from start, and again once ended), lyric-line taps, likes and playlist edits. Likes merge by the latest change, Jellyfin included; playlists are re-read from the media server. Another device's like arrives in about a tenth of a second while both are online (`RemoteChange`): refresh hearts, Liked Songs, the playlists named, and the history. When `library_sync_suggested` is set, call `sync_library` when convenient.

### Servers and library sync

| Call | Returns | Notes |
| --- | --- | --- |
| `servers()` | `[ServerRow]` | Board 18 rows: name, type, version, user, song count, last sync, signed in. |
| `sync_library()` async | `[SyncResult]` | Every signed-in source. The first time it is a full sync, then deltas from the server's own clock (only changed items plus a removal check). Progress arrives as `SyncProgress` events ("Indexing 3,200 of 12,480"). `SessionExpired` means sign in again. From API 16 a source that fails doesn't stop the others: the call returns the ones that synced (see `server_problems`) and fails only when none did. |
| `add_server(base_url, username, password)` async | `SignedIn` | API 16, board 18's Add: another Jellyfin, Emby or Subsonic server in the open profile. Same checks and errors as `sign_in` (`check_address` first); `profile_id` is the open one. Store the token under `credential_key` and call `sync_library`. A server the profile already has gets a new sign-in. `NotAllowed` in Guest, `NotFound` with no profile open. |
| `add_server_quick_connect_wait()` async | `SignedIn` | API 16. After `quick_connect_start`, in place of `quick_connect_wait`. |
| `add_server_plex(server_id)` async | `SignedIn` | API 16. After `plex_link_start` and `plex_link_wait`, in place of `plex_sign_in`. |
| `songs_out_of_reach()` | `[i64]` | The listed songs no server can stream now (each server that has one is unreachable, untrusted or signed out): lists dim them. Downloaded ones still play (`download_marks`). Empty when all servers are fine; the device's own files are never in it. |
| `server_problems()` | `[ServerProblem]` | API 16. The servers whose last sync failed: `source_id`, `kind`, `reason`, `at_utc_ms`. Cleared by a good sync, a new sign-in, sign out and removal. With one server `SessionExpired` still marks the profile "Sign in again"; with several, that server alone reads signed out until all are. |
| `stream_fallbacks(song_id, network)` | `[StreamInfo]` | API 16. When the song is on other servers too: their streams, best first, for a player whose `stream_for` stream failed. Empty otherwise. |
| `sign_out(source_id)` async | – | Revokes the token on the server and drops it here. The mirror stays. Delete the keychain entry. |
| `rename_server(source_id, name?)` | – | API 16, board 18's Rename: the listener's own name (at most 60 characters), shown in `servers()`; null or empty brings the server's back. A server's address is changed by signing in to it again (`add_server` with the new address). |
| `check_server(source_id)` async | `ServerHealth` | API 16, board 18's health dot and "TAP retries": asks that server now. `ok`, else `kind` and `reason` (unreachable, certificate not trusted, `SessionExpired`...); `checked_utc_ms`. Updates `server_problems`. |
| `sync_listening()` / `set_sync_listening(on)` | `bool` / – | API 16, board 19's "Sync listening to my server", per profile, on by default. Off: plays, lyric taps, More or Fewer like this, Not interested and Reset made from then on stay on this device for good, and mixes, the ranker and the recap are made here. Likes, playlists, the queue's handoff and Clear listening history still sync. `NotAllowed` in Guest. |
| `connections()` | `[ContactedAddress]` | API 16, board 19's "What this app connects to": `address` (scheme, host, port), `count`, `last_utc_ms` over the last 7 days, most contacted first: the open profile's and those made with no profile open. Contacts made while another profile was open (signing a new one in) count under that one. |
| `record_connection(url)` | – | API 16. Call it for each request the platform makes itself (audio streams, artwork, TVs, update checks), so the list is whole. Only scheme, host and port are kept. |
| `remove_server(source_id)` | – | Deletes the local index of that server; nothing on the server is touched; history stays. |
| `media_libraries(source_id)` async | `[MediaLibrary]` | API 16, board 21's "Choose what to include": the server's music libraries (Jellyfin and Emby views, Subsonic music folders, Plex music sections): `id`, `name`, `song_count?` (None on Subsonic), `included`. Empty for the device's own music. |
| `set_included_libraries(source_id, ids)` | – | API 16. Include exactly these, from the list `media_libraries` gave last (`NotFound` before it, or for an unknown ID; `NotAllowed` for none). Call `sync_library` next: it mirrors only these and removes the rest from this device; history stays. A library added on the server later is included. |

### Music on the device (ADR core-0024, mock-up 49)

The platform finds the files in folders the listener chose and hands each one over; the core reads its tags, cover and lyrics (MP3, FLAC, M4A, Ogg Vorbis, WAV) and never changes a file. Folder and file addresses stay on the device: library IDs are hashes of them. A song both on a server and on the device is listed once, as the server's, and plays from the device.

| Call | Returns | Notes |
| --- | --- | --- |
| `local_folders()` | `[LocalFolderInfo]` | The chosen folders with their song counts; empty when there are none. |
| `add_local_folder(uri, name)` | `LocalFolderInfo` | `uri` is the platform's address for the folder (Android: the tree's `content://` address, with read access kept). The first folder adds the profile's device source ("local" in `servers()`). Then look through it. |
| `remove_local_folder(folder_id)` async | – | Its songs leave the library; the files stay. The last folder removes the device source. |
| `set_local_folder_available(folder_id, available)` | – | False while the folder can't be reached (an SD card taken out): show "Not available right now". |
| `local_known_files(folder_id)` | `[LocalKnownFile]` | Address, size and time of each file already read, so a look hands over only new or changed ones. |
| `local_add_file(LocalFoundFile)` | `bool` | Reads one file (call off the main thread). Give either `read_path` (a path the core can open, on desktops) or `read_fd`, an open descriptor the core takes over and closes (Android: `ParcelFileDescriptor.detachFd()`; a reopened `/proc/self/fd/<n>` path is refused there without a storage permission). `lrc` is a matching `.lrc` file's text; `folder_cover_path` or `folder_cover_fd` a `cover.jpg` or the like beside it. False: not music Encore reads. |
| `local_refresh()` async | `u32` | During a long look, so songs appear as they are found. Returns the device's song count. |
| `local_finish_look(folder_id, seen)` async | `u32` | `seen`: every file address found this time; others are gone. Brings the library up to date. Returns the device's song count. |
| `create_device_profile(name)` | `SignedIn` | A profile with only the device's music (no server), open at once; `token` is empty. Add a folder next. |

**On each platform.** The core needs only three things from the platform: a folder address it keeps as text, each file's address, size and time, and an open file or a path for each file. Playing a device song gives back its file address with `local = true`, and the platform opens that address itself.

- **Android:** the folder picker's tree address (`ACTION_OPEN_DOCUMENT_TREE`, with the read grant kept), files walked through `DocumentsContract`, and each file handed over as a detached descriptor (`read_fd`). Built in `core/LocalMusic.kt`.
- **iPhone, iPad and Mac (for the Apple app):** the folder comes from the Files folder picker (`UIDocumentPickerViewController` for folders, or `fileImporter` with `.folder`). Keep its security-scoped bookmark in the app's own storage, keyed by the folder address passed to `add_local_folder` (the folder's `file://` URL). On each look, resolve the bookmark and call `startAccessingSecurityScopedResource()`. Walk the folder with `FileManager`, and hand each file over as an open descriptor (`read_fd`, taken from `FileHandle(forReadingFrom:)` and duplicated with `dup()`, so that the core can close its own copy). Call `stopAccessingSecurityScopedResource()` when the look is done. To play, open the file URL inside the same bookmark's access. The descriptor hand-off is the same code on every Unix platform: CI tests it on Linux and compiles it for each Apple target. The Music app's own library (`MPMediaLibrary`) is not a folder, and Encore doesn't read it: its songs are DRM-protected or in iCloud.
- **Windows and Linux:** plain paths (`read_path`, `folder_cover_path`), since a desktop app may read the folders the person picks.

### Year recap (Phase 11, ADR core-0025, boards 39 to 41)

The engine is the crate `encore-recap`: the same plays, year and packs give the same bytes on every platform and on the server (CI checks the golden files on Linux x64 and arm64, Windows and macOS). Each app draws the document natively. The document, field by field, is in `docs/core/recap-engine.md`.

| Call | Returns | Notes |
| --- | --- | --- |
| `recap(year, packs, southern, utc_offset_minutes)` async | `String` (JSON) | The open profile's recap of `year`, counted through now. `packs` are the design packs the app draws (`editorial`, `tide`, `bloom`, `glass`). `southern` turns the seasons round. `utc_offset_minutes` is the device's offset now, which dates a Clear listening history ("Since 3 Aug"). Kind `none` for Guest and under 10 plays. A year built on or after 8 January is locked: it is kept and given back unchanged from then on. |
| `recap_month(year, month, packs, southern, utc_offset_minutes)` async | JSON | API 16. The monthly recap (month 1 to 12): the same document with `month`, `kind` `short` (minutes, top song, top artist, top album) or `none` under 10 plays; `soFar` while the month runs. Built on the device, never kept. `NotAllowed` for another month number. |
| `household_learning()` async | `HouseholdLearning` | API 16, opt-in household learning (ADR core-0030): `available` (a companion server is connected), `enabled`, `others` (profiles on the same media server that turned it on; 0 while off), `privacy` (the text to show beside the switch). |
| `set_household_learning(on)` async | `HouseholdLearning` | API 16. For the profile, on every device. `NotAllowed` without a companion and in Guest; `Unreachable` when it doesn't answer. While on, the server's recap may hold the `householdDeepCut` beat and smart picks learn from the shared counts. |
| `recap_years()` | `[i32]` | The years with a kept recap on this device, newest first. |
| `recap_kept_years()` async | `[i32]` | API 17. `recap_years()` and, when the companion server answers (not in Guest, nor with "Sync listening" off), the years it keeps; newest first. Open one with `recap(year, ...)`. Empty while the recap is off. |
| `recap_enabled()` / `set_recap_enabled(on)` | `bool` / – | API 17. Recap off, synced; the companion server builds and gives none while off. While off, `recap` and `recap_month` give kind `none` (`noneReason` `off`) and the widget file has no `recap`. Kept recaps stay. `NotAllowed` in Guest. |
| `delete_past_recaps()` | – | API 17. Every year before this one goes, on every device and the server, and is never built again. The "Delete past recaps" tick of Clear listening history: call it after `clear_listening_history`. `NotAllowed` in Guest. |
| `recap_progress(year)` | `RecapProgress?` | API 15. Where the profile stopped: `card`, `finished`, `updated_utc_ms` (resume only within `recap.taps.resumeWithinDays`). Synced, so the Mac resumes where the phone stopped. |
| `set_recap_progress(year, card, finished)` | `RecapProgress` | On every card change and at the end. The latest change wins; `finished` stays (the "new" dot clears on every device). `NotAllowed` in Guest. |
| `recap_songs(song_keys)` | `[RecapSong]` | For the song cards: each document song key's library `song?` (None when gone or hidden), `fallback_start_ms` (30% in; use the beat's `snippetStartMs` when it has one), `snippet_ms` (12 s), `crossfade_ms` (400), `playable_now` (offline: silent with the note when false). |

Every device's plays arrive in the profile's store through sync, so any device can build the recap with the server off. With a companion server, `recap` is the server's document (ADR core-0028): built from the same input (`encore_core::recap_input`) on 1 December, from 1 January as late plays arrive, and locked on 8 January; every year is kept there. Sound fingerprints (from sound analysis) feed the mood arc and two year-line traits; a profile that hides explicit songs gets the kid's recap.

### Hide explicit songs (API 15, ADR core-0026)

| Call | Returns | Notes |
| --- | --- | --- |
| `explicit_filter()` | `ExplicitFilter` | Settings, "Hide explicit songs": `hide_explicit`, `pin_needed_to_turn_off`, `marked_songs`, `sources` (each `ExplicitSource`: `name`, `kind`, `can_mark`, `marked_songs`, `note?`, a sentence to show when the source can't mark songs). Only OpenSubsonic servers (Navidrome and others) and the device's own files (iTunes advisory tags) can mark a song; Jellyfin, Emby and Plex can't, so nothing of theirs is hidden unless the same song is marked elsewhere. |
| `set_hide_explicit(hide, pin)` | `ExplicitFilter` | Per profile, on this device (in the device registry). On takes effect at once: songs marked explicit leave every list (browse, search and its lyrics, playlists, liked songs, genres, Home, mixes, moods, widgets, the car), the queue (a playing one gives way: `QueueChanged`, `NowPlaying`), Autoplay, radio, Smart shuffle, downloads, handoff and remote play; `stream_for`, `song`, a tap in `play`, `play_next`, `add_to_up_next`, a song `download` and `take_over_queue` refuse them (`NotAllowed`, "Hidden: this profile hides explicit songs"); `lyrics` gives None. Off needs the profile's PIN when it has one (`NotAllowed` without it or with a wrong one, which counts towards the lock-out). `NotAllowed` in Guest. |

### Browse (offline, synchronous)

| Call | Returns |
| --- | --- |
| `albums(sort, offset, limit)` | `[AlbumSummary]`; `AlbumSort`: Title, Artist, Year, RecentlyAdded |
| `album(album_id)` | `AlbumDetail` (songs in disc and track order) |
| `songs(sort, offset, limit)` | `[Song]`; `SongSort`: Title, Artist, Album, RecentlyAdded |
| `artists(offset, limit)` | `[ArtistSummary]` |
| `artist(artist_id)` | `ArtistDetail` (albums newest first) |
| `artist_songs(artist_id, offset, limit)` | `[Song]` |
| `playlists(offset, limit)` | `[PlaylistSummary]` |
| `playlist(playlist_id)` | `PlaylistDetail`; an entry whose song left the library has `song = null` and stays listed (board 20) |
| `playlist_cover(playlist_id)` | `[song_id]`: a playlist's cover on every platform. Empty (show the icon), one (a single album: show it whole) or four, the cells of a 2x2 mix, left to right then top to bottom: the first songs of up to four different albums in playlist order; two albums give a b / b a, three a b / c a. The server's playlist picture is not used. |
| `genres()` | `[GenreSummary]` |
| `genre_songs(genre, offset, limit)` | `[Song]` |
| `song(song_id)` | `Song` |

### Search (board 07, synchronous)

| Call | Returns | Notes |
| --- | --- | --- |
| `search(query)` | `SearchResults` | As the user types. Matches any part of a name, ignores accents and case, and tolerates typos. Sections: `top` (exactly one of its fields is set, as `kind` says), then songs, albums, artists and playlists (limits in `search.limits`). From three characters, `lyrics` adds songs found by a line of their lyrics (not already in `songs`): each `LyricMatch` has the `song`, the `line` that matched, its `line_index` and `start_ms`. Show them in Songs after the title matches with the line under the title; a tap opens the lyrics view at that line. Lyrics match by whole words in order, the last one possibly unfinished ("paper lant" finds "paper lanterns"), ignoring accents and case; no typo tolerance and no mid-word matches. Only kept lyrics are searched: see `fetch_lyrics_ahead`. |
| `fetch_lyrics_ahead(max_songs)` | `u32` | Async. Fetches and keeps lyrics for up to `max_songs` songs that have them and aren't kept yet, so search finds songs never opened. Call after a library sync (on Wi-Fi, in the background) with a batch such as 25, again while it returns more than 0. Returns how many songs it tried; a song that fails is skipped for the session. Throws `Unreachable` only if the first song couldn't be fetched. |
| `add_recent_search(query)` | – | The return key. Saved per profile, newest first, at most `search.recentSearchesMax`. |
| `recent_searches()` / `remove_recent_search(query)` / `clear_recent_searches()` | | |

### Queue (boards 11 and 42, synchronous)

Every change returns the new `QueueState` and also sends `QueueChanged` (and `NowPlaying` when the current song changed).

| Call | Notes |
| --- | --- |
| `queue()` | The current state. |
| `song_origins(song_ids)` | Jellyfin songs only: each one's server id and item id (`SongOrigin`), for a TV that plays from its own sign-in. |
| `songs_from_server(server_id, item_ids)` | This library's songs for a server's items (what a TV adds to the queue). |
| `take_over_queue(server_id, item_ids, current, shuffle)` | Takes over another player's queue on the same server (controlling what a TV is playing). |
| `play(song_ids, start_index, started_from, context_id)` | Play a list (an album, a playlist, search results) from `start_index`. `context_id` is the album's or playlist's ID, kept in the play log. |
| `play_next(song_ids)` / `add_to_up_next(song_ids)` | Top or end of Up Next. |
| `next()` | The button: the same as `skip_next(Button)`. |
| `skip_next(origin)` | From anywhere: `SkipOrigin` Button, Swipe, Headset, Car, LockScreen, Keyboard. Every origin runs the same code and teaches the same lesson (board 42, rule 15); the origin is stored on the play it ends. At the end of the queue the current song stays. |
| `skip_previous(origin, position_ms)` → `PreviousResult` | A swipe always goes back (`Moved`); every other origin restarts the song after 3 s, as the button does. With Repeat All, back from the first song wraps to the last. |
| `next_target()` / `previous_target()` → `SkipTarget` | Where a swipe would land (draw the neighbour), or `end_of_queue`: the rubber band and "End of queue" (board 42, rule 8). |
| `previous(position_ms, from_swipe)` → `PreviousResult` | `Restarted`: seek to 0:00 (the button after `previousButtonRestartAfterSeconds`, 3 s). `Moved`: play the new current song. The swipe (`from_swipe`) always moves back. |
| `jump_to(uid)` | The songs passed over move to History. |
| `replay_from_history(uid)` | |
| `remove_from_queue(uid)` / `move_in_queue(uid, to_index)` | Moving an Autoplay song puts it in Up Next. |
| `clear_up_next()` | Autoplay stays. |
| `undo_queue()` | Undo the last change (the Undo toasts); `QueueState.can_undo` says whether there is one. |
| `set_shuffle(on)` | Shuffles Up Next only; off restores the order the songs were added in. |
| `set_repeat(mode)` | Off, All (the session starts again), One (replays on finish; Next moves on). |

Autoplay is empty until Phase 5 fills it.

### Playback reporting (plan sections 5 and 8)

The platform's own player plays the audio; the core owns the queue and the play log. The sequence for every song:

1. `stream_for(song_id, network)` → `StreamInfo`: load `url` with `headers` (ExoPlayer, the desktop engine) or `url_with_api_key` (players that cannot send headers, such as AVPlayer).
2. `playback_started(uid, utc_offset_minutes)` when sound starts. This writes the play event at once. `utc_offset_minutes` is the device's current offset (east positive).
3. `playback_progress(position_ms, listened_ms)` about once a second. `listened_ms` counts time actually played, not seeks. The core checkpoints every `playLog.checkpointSeconds` (10 s) and sends `Preload` with the next song 20 s before the end (`playback.preloadBeforeEndSeconds`): call `stream_for` for it and load it for gapless playback.
4. `playback_ended(reason, listened_ms)` → the new current `QueueEntry?`. `Finished` and `Error` move the queue on (Repeat One replays a finished song); `PausedAbandoned`, `Interrupted` and `EndedBySystem` leave it. A song interrupted by Next or Previous needs no call: the next `playback_started` closes it as skipped with the last reported `listened_ms`.

| Call | Notes |
| --- | --- |
| `record_offline_play(song_id, started_utc_ms, utc_offset_minutes, listened_ms, end)` | bool. `end` is `OfflineEnd`: Finished, Skipped or Stopped. A play delivered afterwards (a song kept on a watch): written once and synced like any other. False in Private listening, Guest and Learning off, or when already there; `NotFound` for a song that has left the library. |
| `lyric_line_tapped(line_index, line_start_ms)` | Logged with the current play (a section 5 field). |
| `playback_interrupted(kind)` | `InterruptionKind`: HeadphonesUnplugged, OutputChanged, Call, Assistant. A skip in the next 3 s (`smartPicks.interruptionWindowSeconds`) reads as an interruption, never a skip. |
| `playback_seeked(from_ms, to_ms)` | Dragging the progress bar: counted, never a skip. Seeking back before the preload point lets `Preload` come again. |
| `set_listening_mode(mode)` | `Private`, `Guest` and `LearningOff` record nothing at all (checked at the database level); `Normal` records. Switching away from Normal closes the current play. From API 15: `Normal` turns learning on and Private off; `Private` turns Private on; `LearningOff` turns learning off (Private stays); during a Guest session every mode but `Guest` is refused. Prefer the next three. |
| `listening_state()` | `ListeningState`: `mode` (in force), `learning` (the profile's choice), `private_listening`, `private_ends_if_idle_utc_ms?`, `guest`. `ListeningChanged` brings every change. |
| (companion) | From this version the sync loop writes a `listeningChoices` event (`learning`, `private`, `sync`, `hideExplicit`) when any of them changes, and the catalog gives each song `items` (media server ID to item ID, Jellyfin). The server's `/tv/plays` and `/tv/mixes` read them (ADR android-0014). Devices of platform `roku` are left out of handoff. No call changes. |
| `set_learning(on)` | `ListeningState`. Learn from my listening, kept in the profile and in force on every opening and switch (the app need not re-apply it). Private listening stays as it is. `NotAllowed` in Guest. |
| `set_private_listening(on)` | `ListeningState`. Off goes back to the profile's choice (learning on or off). It ends by itself after 2 hours without a song starting (`ListeningChanged`), and survives a restart until then. `NotAllowed` in Guest. |

**The skip signal (plan section 21).** When a play closes, the core decides how it reads and stores that with the play: finished; skipped late (past 80%), mid, early (an app-chosen song under 30 s) or a user pick; or, never a negative, interruption, error, accident (under 2 s), too soon (a negative within 2 hours of hearing it), system, paused and abandoned. A song reached by a skip and skipped again within 600 ms (`gestures.playerSwipe.coalesceMs`) was only passed over: it leaves no play at all, so load audio only after the finger settles. Phase 5 weighs these signals.

Each play event stores the song key, the source and its item ID, the title, artist and album (so history survives the song leaving the library), the duration, the UTC start and offset, the local hour and weekday, listened milliseconds, the end reason, what started it, the context ID, who chose it (user or app), the device ID, a ULID and a hybrid logical clock value. No location is ever stored.

### Streams, artwork, lyrics

| Call | Returns | Notes |
| --- | --- | --- |
| `stream_for(song_id, network)` | `StreamInfo` | Quality from the setting for that network: Wi-Fi defaults to original (gapless info intact), cellular to high (320 kbps). `SessionExpired` when the server has no token. |
| `stream_quality(network)` / `set_stream_quality(network, quality)` | `StreamQuality` | Original, High (320), Normal (160), DataSaver (96) kbps (`playback.quality`). |
| `set_playback_capabilities(direct_play_containers, transcode_codec)` | – | Kept per profile: call it after each `open_profile`, `switch_profile` or sign-in (before one, it fails with `NoProfile`, which the Android emulators found). The containers the player plays as they are (default flac, mp3, m4a, aac, alac, ogg, opus and wav), and the codec for transcodes (`Aac` or `Opus`; default AAC). |
| `artwork(of, id, size_px)` | `ArtworkRequest` | The image at exactly `size_px` square. `ArtworkOf`: Album, Song (its album's art when there is one), Artist, Playlist. Load it with `headers`. The platform's image loader caches it; the core keeps no image cache (offline artwork comes with downloads in Phase 8). |
| `album_palette(album_id)` / `playlist_palette(playlist_id)` async | `ArtworkPalette?` | Board 04's colours for the moving field: `scheme` (Dark: white text; Light: dark text), `base`, four `stops` (leading first: the mini player and album page tint), `text`, `lowest_contrast` (4.5:1 or better on dark, 7:1 on light), `sampled`. Made once per cover, the same bytes on every device; offline once made. None: no cover, so use the profile accent. |
| `trusted_certificate(url)` | `string?` | API 17. The certificate (SHA-256) the user chose to trust for the server this address is on: the one kept with the signed-in server, or else the one just given to `trust_certificate`. Give it to a player that checks certificates itself (the desktop engine's `load` and `set_next`). Null: the system's own checks. |
| `fetch_image(url, headers)` async | bytes | API 17. A picture from one of the open profile's servers (`artwork`'s address and headers), asked with its trusted certificate and counted in `connections()`, for a platform whose image loader can't (the desktop app). `NotAllowed` for any other address; `file:` addresses are the platform's to read. |
| `lyrics(song_id)` async | `SongLyrics?` | Ready to draw (board 10): see "Lyrics" below. None: "No lyrics for this song". Kept per song, so offline once fetched. Call it when the `Preload` event names the next song, so its lyrics are ready before the view opens (a first read of a long word-timed song took 1.8 ms in CI and up to 9 ms on a busy desktop; a kept copy under 2 ms). |
| `lyrics_raw(song_id)` async | `string?` | Jellyfin's lyrics JSON as sent, for diagnostics. Draw `lyrics` instead. |
| `refresh_lyrics(song_id)` async | `SongLyrics?` | API 17, "Search again" on "No lyrics". Asks now: the media server even if it said it had none, then LRCLIB when it is ready, even if the companion server remembers finding nothing. Lyrics kept before stay when nothing new is found. |
| `online_lyrics()` | `OnlineLyrics` | API 15, ADR core-0027. Settings > Lyrics, "Find lyrics online": `enabled` (off by default), `provider` ("LRCLIB"), `state` (`Off`; `NeedsCompanion`: "Needs a companion server", with Connect; `Ready`), `privacy` (the sentence to show under the switch and in Settings > Privacy, listed by name). |
| `set_online_lyrics(enabled)` | `OnlineLyrics` | Per profile. When on, a song with no lyrics on its media server or in its file is looked up by the companion server on LRCLIB with only its title, artist, album and length; the lyrics come with `origin` Provider and `provider` "LRCLIB" (show "Lyrics from LRCLIB"). `NotAllowed` in Guest. |

### Lyrics (board 10)

`SongLyrics`: `sync_level` (Word, Line, Unsynced), `origin` (MediaServer, EmbeddedTag, Sidecar, Provider, Generated), `format`, `lines`, `singers`, `gaps`, `instrumental`, `language?`.

- **Lines** come in the order they are sung. Synced lines always have `start_ms` and `end_ms`: the core fills the ends (the next line, the last word, never past the song).
- **Words.** A line with `words` fills word by word across each word's `start_ms` to `end_ms`; a line without words lights up whole. A line's text is its words' texts with a space after each word whose `space_after` is set, and syllables of one word have none. Render each word as its own run; never index into the string.
- **Singers.** `side` Opposite is a second singer, aligned to the other side. `singer` indexes `singers` (each with a `name` and a `kind`: Person, Group, Other).
- **Background vocals.** `background`: smaller and dimmer, shown under the line while sung, with their own words.
- **Gaps.** `gaps` are silences of `lyrics.instrumentalGapSeconds` (5 s) or more, for the breathing dots; `after_line` null is before the first line.
- **Instrumental.** Show the dots and the title only.
- `translation` and `pronunciation` when the source has them (TTML). `confidence` is 1 for anything from a file or a server.
- Today Jellyfin's lyrics are line-synced (the owner's library has no word timing). Word-timed TTML and enhanced LRC already come through with words, and nothing in the UI may assume where word timing comes from.

### Playlists and likes (section 26, board 43, synchronous)

Every edit is **one call** with the whole list in the order shown, one event and one undo entry, however many songs. It works offline: the library shows the change at once, and the core sends it when the server can be reached, in order, even after the app was closed.

| Call | Returns | Notes |
| --- | --- | --- |
| `drop_preview(target, song_ids)` | `DropPreview` | Before the drop: `count`, `already_there` (by song, so a song on two albums counts once), `needs_confirm` (over `gestures.dragAndDrop.confirmOverSongs`, 100), `suggested_name` (for a new playlist: the album's name, or the first artist's), or a `refusal` with `refusal_reason` to show (GuestCannotSave, AlbumsTakeNoSongs, PlaylistReadOnly, NothingToAdd). |
| `add_to(target, song_ids, position, allow_duplicates)` | `EditResult` | `DropTarget { kind, id }`: Playlist (`id`; at `position`, or the end), NewPlaylist, LikedSongs, UpNext (at `position`, the line), PlayNext. Duplicates are skipped unless `allow_duplicates` ("Add anyway"); the toast reads "Added {added} · {already_there} already there". `edit_id` null: nothing changed. Refusals throw `NotAllowed`. |
| `like(song_ids)` / `unlike(song_ids)` | `EditResult` | Liked Songs, by song. A like is also a favourite on the song's server; unlike clears every copy. Favourites set elsewhere arrive as likes with the next sync. |
| `are_liked(song_ids)` | `[bool]` | The heart, in order. |
| `liked_songs(offset, limit)` | `[Song]` | Newest like first; each song once. |
| `remove_from_playlist(playlist_id, positions)` | `EditResult` | A row swipe's Remove. |
| `move_in_playlist(playlist_id, from_position, to_position)` | `EditResult` | Reordering is always a move. |
| `rename_playlist(playlist_id, name)` | `EditResult` | The name field a new playlist opens with; an empty name keeps the old one. |
| `delete_playlist(playlist_id)` | `EditResult` | Gone here at once, from the server when it can be reached; its waiting writes go with it. No Undo: ask first. |
| `undo(edit_id)` | – | Until `undo_until_utc_ms` (`gestures.dragAndDrop.shortcutUndoMs`, 10 s; the toast may close sooner). Too late, or twice: `NotAllowed`. |
| `pending_edits()` | `u32` | Edits not yet accepted by their server. |
| `send_edits()` async | `SentEdits` | Send now, when the network returns. Also done after every edit and before every sync. `refused`: the server said no, and the next sync brings back its version. |

Albums refuse drops: their songs come from the server's tags and folders. Guest can queue but not save. Copy versus move is the platform's choice: a move is `add_to`, then `remove_from_playlist`.

### Smart picks (plan section 21; boards 15, 23, 37, 38)

One engine chooses every song the app chooses, so a skip teaches every surface. Version 1 learns from how the user listens: what they finish and skip, what they play together, when they play it, likes and playlist adds. Audio features come in Phase 10. Design: docs/adr/core-0012 to 0014.

| Call | Returns | Notes |
| --- | --- | --- |
| (automatic) | | When a song starts and fewer than 5 are upcoming, the core fills the queue's Autoplay section with 10 songs in the background and sends `QueueChanged`. Those entries have `chosen_by` App: show them under "Autoplay". Songs the user queued are never touched. |
| `refresh_autoplay()` | `QueueState` | Fill Autoplay now (after Not interested, say). |
| `set_autoplay(enabled)` | `QueueState` | The Queue's Autoplay switch (board 11). Off: the queue ends with its last song. |
| `start_radio(seed, id)` | `QueueState` | `RadioSeed` Song, Album, Artist or Playlist with its ID. It plays the seed, then Autoplay keeps that seed for the session; playing anything by hand ends the radio. |
| `smart_shuffle(song_ids, started_from, context_id)` | `QueueState` | The list shuffled with one suggestion after every 4 songs. Suggestions have `chosen_by` App: show the spark mark, and a swipe removes one (`remove_from_queue`). |
| `why_this_song(song_id)` | `WhyThisSong` | Board 38: `reasons` (one or two `PickReason`s) and `sounds_like` (up to two songs that open on tap). Word each reason from its `kind` and fields; examples are in the types. |
| `more_like_this(song_id)` / `fewer_like_this(song_id)` | – | A light haptic and a one-line confirmation. `NotAllowed` in Guest and with learning off. |
| `not_interested_song(song_id, reason)` / `not_interested_artist(artist, reason)` | `NotInterestedItem` | The song or artist leaves every smart surface at once; a song still plays when picked. Show Undo for 5 s: `remove_not_interested(item)`. `NotInterestedReason`: NotMyTaste, HeardTooMuch (rests it 30 days), WrongMoment (this time of day only). |
| `not_interested_list()` / `clear_not_interested()` | `[NotInterestedItem]` / – | Settings, Not interested. |
| `set_adventurousness(level)` / `adventurousness()` | – / `Adventurousness` | Familiar 5%, Balanced 10%, Adventurous 20% of picks new to the user ("About 1 in 10 picks will be new to you"); fixed at Balanced under 50 plays. Applies from the next refill. |
| `reset_suggestions()` | – | Board 38, note 5: forgets what was learned. Likes, playlists, history and Not interested stay. Synced; no device can undo it. |
| `clear_listening_history()` | `u32` | Board 38, note 6: deletes every play and lyric tap so far, here, on the companion server and on every device; returns how many plays went. |
| `home()` / `regenerate_mixes()` | `Home` | Async. `made_for_you` (a `MixShelf`: `state`, `mixes` (pinned first), `plays_so_far` of `plays_needed`, `made_utc_ms`, `from_companion`), `rediscover`, `recently_played`, `deep_cuts`, `recently_added`, `most_played`. The set is the companion server's when the profile has one that answers, else built on this device. A new set comes at the first request after the refresh hour (06:00 unless chosen; `set_mix_settings`), after 25 new plays or on Regenerate, never while one of its mixes plays. A build can take up to 20 s on a big library: show yesterday's tiles meanwhile. |
| `mix(mix_id)` | `MixPage` | Board 15: the summary and its songs, each with one reason (`MixSong.reason`) and `new_to_you`. Play it with `play(ids, i, StartedFrom::Mix, Some(mix_id))`. |
| `mix_settings()` / `set_mix_settings(enabled, refresh_hour)` | `MixSettings` | API 17, Settings > Mixes and suggestions, synced. Off: the shelf holds only pinned mixes (hide or label it from `enabled`), nothing is built, no Next up from a set, and a TV gets only the pinned ones. `refresh_hour` 0 to 23, local. `NotAllowed` for another hour and in Guest. |
| `pin_mix(mix_id, pinned)` / `hide_mix(mix_id)` | – | Up to 10 pinned (`NotAllowed` past that). Hide takes it out of today's set. |
| `hidden_mixes()` / `unhide_mix(mix_id)` | `[HiddenMix]` / – | API 17. The mixes hidden from today's set, the latest first (`mix_id`, `title`, `subtitle`, `song_count`). Show again puts one back where it was and syncs; an ID that isn't hidden changes nothing. Empty once a new day's set is made. |
| `not_in_this_mix(mix_id, song_id)` | – | Board 15, item 5: removes it, and the mix's mood learns it doesn't fit. |
| `save_mix_as_playlist(mix_id)` | `EditResult` | A normal playlist named after the mix, written to the media server. |
| `time_capsules(southern)` | `[MixSummary]` | API 16 (plan section 7). The last completed instance of each season ("Summer 2026 Favorites", `capsule-summer-2026`; at least 30 finished plays), newest first, then each past year ("Your 2025", `capsule-year-2025`; at least 50), each 10 to 40 songs, at most 3 per artist, most played first. `kind` `Capsule`. Open with `mix(mix_id)`; pin, rename, save and download work; `refresh_mix` refuses (`NotAllowed`). Empty with learning off, in Guest and while the history is short; Reset suggestions starts them again. |
| `remove_from_library(song_ids)` | `u32` | API 16, Remove from Library after its confirm sheet (ADR core-0033): the songs leave this profile's lists, search, smart picks, Home, widgets, Liked Songs and downloaded collections, on every device of the profile. The media server and its files are never changed. Server playlists keep showing them. For an album, pass its songs. `NotAllowed` in Guest. |
| `removed_from_library()` / `restore_to_library(song_keys)` | `[RemovedSong]` / `u32` | API 16. What was removed, latest first, and putting songs back. |
| `artist_top_songs(artist_id, limit)` | `[Song]` | API 16, the artist page: most played here, then in other apps, then newest. |
| `similar_artists(artist_id, limit)` | `[ArtistSummary]` | API 16, the artist page: artists in the library with shared genres or heard in the same sessions, closest first. May be empty. |
| `smart_shuffle_up_next()` | `QueueState` | API 16, board 35: reorders only Up Next and adds one suggestion per 4 songs (`chosen_by` App). The current song and History stay; shuffle reads on; `set_shuffle(false)` restores the order and drops the suggestions. `NotAllowed` with nothing up next. (`smart_shuffle(ids, ...)` still starts a list afresh.) |
| `rename_mix(mix_id, title)` | – | API 16. The listener's own name (spaces tidied, 60 characters at most: `NotAllowed` past that); empty brings back the name it had. Kept while pinned and when saved as a playlist; Regenerate (the whole set) forgets it on unpinned mixes. This device's, except on a pinned mix. `NotFound` for a mix that is gone. |
| `refresh_mix(mix_id)` | `MixPage` | API 16, Regenerate on one mix: other songs in the same mood, same ID and name; the rest of the set stays. A small library tops it up with songs it had; `NotAllowed` when there are no others at all. This device's, like pins. |
| `suggestion_stats()` | `SuggestionStats` | How suggestions are doing (board 38, note 7), the last 4 weeks per shelf. Numbers are per 1,000 (show 123 as 12.3%). Local only. |

**Mix states** (`MixState`): Fresh; OutOfDate (48 h without a good build: show the age and Refresh, never an empty tile); NotEnoughPlays ("Encore is still learning", with 12 of 50); LearningOff (Recently added and Most played instead); Private (Private listening or Guest). Under 50 plays the shelf may hold a Starter mix or up to three family mixes. Every state has a text label.

**What doesn't count** (unchanged from Phase 3): interruptions, errors, seeks, accidents under 2 s, too soon, ended by the system. Private listening, Guest and Learn-from-my-listening-off store nothing.

### Handoff and remote control (plan section 11; board 12)

Any device signed in to the same profile takes over playback at the exact second with the same queue, through the companion server's live link (docs/adr/core-0015, core-0016). Without a companion, handoff is unavailable: `output_devices().state` is `NoCompanion`, so hide the devices section.

| Call | Returns | Notes |
| --- | --- | --- |
| `output_devices()` | `OutputDevices` | The picker (board 12, item 5): `state` (`Ready`, `NoOtherDevices` "Sign in on another device to hand off music.", `Unreachable` with `reason` and a retry, `NoCompanion`, `NotAvailable` in Guest), `devices`: this device first, then the others; `Offline` ones dimmed, gone after 30 days. Each has `name`, `platform`, `state`, `song` (None when idle, offline or Private there), `position_ms`, `volume`, `private_listening`. `DevicesChanged` follows every change. |
| `hand_off_to(device_id)` async | – | Tap a device: the snapshot (queue, position, shuffle, repeat, Autoplay, radio, volume) goes there. Returns once it started there: fade out and pause (`HandoffConfirmed` says so too; the success haptic). Fails with the reason after at most 5 s, and this device keeps playing (`HandoffFailed`: a toast and the error haptic). |
| `handoff_ready(transfer_id)` | `i64` | The receiving side, after `HandoffIncoming`: the queue is in place and `handoff.entry` is the song. Load it (`stream_for`), call this, and start at the position it returns (the sender's position plus the time since); then `playback_started` as usual. The play carries the sender's listening time, so it counts once. |
| `handoff_failed(transfer_id, reason)` | – | The song couldn't be loaded here: the sender keeps playing and shows `reason`. |
| `pull_from(device_id)` async | – | Continue on the banner, or This device while another plays (board 12, items 1 and 3): the playing device sends its playback here; `HandoffIncoming` follows. |
| `dismiss_continue(device_id)` | – | The banner was swiped away or faded (8 s): not again this session for that device. |
| `remote_command(device_id, command)` async | – | Control without moving the music. `RemoteCommand` has a `kind` and the field it needs: Play, Pause, Next, Previous (`swipe`: it came from a swipe, so go back and never restart), SeekTo (`position_ms`), SetVolume (`level` 0 to 1), PlayNext / AddToUpNext (`song_ids`, this device's), Remove / Move (`uid`, `to_index`) / JumpTo (`uid`, the playing device's, from `remote_queue`). |
| `remote_queue(device_id)` async | `RemoteQueue` | The playing device's queue for the queue sheet (empty under Private listening there). |
| `control_only(device_id)` / `stop_remote_control()` | `OutputDevice?` / – | "Control only" (Hold menu) and the "Playing on Living Room Mac" capsule: `RemoteState` keeps it current. |
| `rename_device(device_id, name)` async | – | Hold menu, Rename (1 to 100 characters). Sign out this device is `revoke_device`. |
| `playback_paused(position_ms)` / `playback_resumed(position_ms)` / `set_volume_level(level)` | – | The player reports these too, so presence, remote control and handoff know the state. Nothing is logged. |

**On the receiving device**, `RemoteCommand` events ask the player to do Play, Pause, Next, Previous, seek or volume, as if its own button was pressed (call the same core calls it always does). Queue edits from a controller are done by the core; `QueueChanged` follows.

**Privacy.** Devices of another profile never appear. Under Private listening, presence says a device plays but not what, and its queue isn't shared. Guest has no handoff.

### Downloads and offline (plan section 8; boards 06, 08, 11, 13, 17, 20; Phase 8)

The core decides what to keep and fetches it itself, over its own client (pinned self-signed servers work). The platform runs `run_downloads` from its background mechanism and reports the network with `set_connectivity` (docs/adr/core-0017). Files live in `<data_dir>/downloads`: two profiles that download the same song from the same server share one file, but each keeps its own list (board 14).

| Call | Returns | Notes |
| --- | --- | --- |
| `download(target)` | `DownloadedItem` | Keep a song, album, playlist or mix (`DownloadTarget { kind, id, mix_id? }`). A downloaded mix is pinned so it keeps its songs. Songs wait for `run_downloads`. Refused for Guest. Records the "downloaded" signal (+1.5, section 21) unless Private, Guest or learning is off. |
| `remove_download(target)` | – | Board 13: Remove download. A song also kept as part of an album or playlist stays, and `NotAllowed` says which ("It's saved as part of …"). |
| `remove_all_downloads()` | `u32` | After the confirm sheet (board 03). Every file this profile alone held is deleted. |
| `pause_download(target, paused)` / `retry_failed_downloads()` | – / `u32` | Board 06, item 5: tap the ring to pause, the warning dot to retry. |
| `download_marks()` | `DownloadMarks` | Cheap; read on every `DownloadsChanged`. `saved_song_ids`, `pending_song_ids`, `failed_song_ids`, `playable_offline_song_ids` (saved plus fully cached), `items` (every downloaded thing with its `state`: Waiting, Downloading (the ring), Saved (the badge), Paused, Failed (the warning dot); `saved` of `total` for "7 of 12 saved"), `online`, `active_song_id`. |
| `downloads_overview()` | `DownloadsOverview` | The Downloads page (board 17, item 3): `used_bytes`, `song_count`, `items`, `queued`, `failed`, `active` (the transfer), `stop` (why it waits, while songs wait), `settings`. |
| `download_settings()` / `set_download_settings(settings)` | `DownloadSettings` / – | `quality` (Original by default, High, Normal), `wifi_only` (on), `limit_bytes` (none; at the limit songs wait, nothing is deleted), `remove_unplayed` (off; per collection), `liked_songs` (off: follows Liked songs), `smart_downloads` (off: pinned mixes inside 2 GB), `cache_limit_bytes` (the player's rolling cache, 1 GB; 0 turns it off). Values in `downloads` tokens. |
| `run_downloads(network, free_bytes)` async | `DownloadRun` | One song at a time until done or blocked; `stop` says why: Done, Stopped, AlreadyRunning, WaitingForWifi, Offline, ServerUnreachable, SignInNeeded, StorageLimit, LowSpace (it keeps `downloads.keepFreeMB` free; pass the free space, or 0 if unknown), NoProfile. A failing song is tried once per run, three runs in all, then marked failed with the reason. A cut transfer resumes where it stopped. `DownloadProgress` events come at most every 500 ms. |
| `stop_downloads()` | – | The platform's job was stopped: the run ends after the chunk it is writing; the part is kept and resumed. |
| `refresh_smart_downloads()` | `u32` | The nightly pick (on Wi-Fi while charging), before `run_downloads`. |
| `remove_unplayed_downloads()` | `u32` | At launch and from the jobs; nothing when the setting is off. |
| `set_connectivity(online, network, cached_keys)` | – | On every network change, at start and when the app comes to the front, with no profile needed. Online, it also makes sync that is waiting to retry try now, and back online (or on a different kind of network) sends waiting likes and playlist edits. `cached_keys`: the `StreamInfo.cache_key`s the player's cache holds whole. Offline, only saved and cached songs play: lists keep only those, a tap on another song is refused with `NotAllowed` ("Not downloaded. It plays when you're back online": shake and REJECT, board 35), the queue passes over the rest (board 11), and Autoplay and radio pick only from them. |
| `search_downloaded(query)` | `SearchResults` | Board 07's Downloaded scope. |

`stream_for` returns the saved file (`local` true, a `file://` URL, no headers) for a downloaded song, online or not; `cache_key` names the song for the player's rolling cache without any token. `artwork` returns the kept cover (a `file://` URL) for a downloaded album and its songs, so covers show offline, on the lock screen and in the car.

### Sleep timer (PLAN-UX "Sleep timer"; board 31; Phase 9)

The core owns the timer: its end, where a song or album timer stops in the queue, the fade rule, and how the play log reads the end (ended by the system, never a skip). The platform runs the clock, the fade (`motion.timing.sleepTimerFadeOutMs`, 10 s) and the card. There is one timer per device, kept in the device registry (`device.sqlite`), not in a profile: it names no profile and nothing played, carries on through a profile switch and with no profile open, and survives the app being closed. A handoff to another device ends it (`SleepTimerChanged` with no timer comes just before `HandoffConfirmed`). Every call is synchronous; none needs the network.

| Call | Returns | Notes |
| --- | --- | --- |
| `set_sleep_timer(spec)` | `SleepTimer` | Start one, replacing any other. `SleepTimerSpec { mode, minutes }`: Minutes (5, 10, 15, 30, 45 or 60 on the sheet; 1 to 1,440 accepted, else `NotAllowed`) ends `minutes` from now and fades; EndOfSong and EndOfAlbum play to the end and pause with no fade, and need an open profile (`NoProfile`) with something in the queue (`NotAllowed`, "Play something first"). The sheet's "Music pauses at …" is `ends_at_utc_ms`. |
| `extend_sleep_timer(minutes)` | `SleepTimer` | Add 15 min: the end moves on `minutes`; `set_utc_ms` stays, so the bar shows it at once. A song or album timer becomes Minutes, ending that long after the song or album would have ended. `NotFound` with no timer; `NotAllowed` past 24 hours from now. |
| `cancel_sleep_timer()` | `SleepTimer?` | Cancel timer, no confirmation. Returns the cancelled timer for "Timer cancelled" with Undo for 5 s (`undoToastMs`, the app's window); null when none ran. |
| `restore_sleep_timer(timer)` | `SleepTimer` | Undo: the cancelled timer comes back as it was. A timer whose end has passed is refused (`NotAllowed`). |
| `sleep_timer()` | `SleepTimer?` | The running timer. A Minutes timer that ended over a minute ago is cleared here (it ran out while the app was closed); a paused play it left open is closed as ended by the system. |
| `sleep_fade_plan(position_ms, duration_ms)` | `SleepFadePlan` | The fade rule, the same on every platform. Call it from the player's tick (about once a second) with the current song's position and length (0: unknown). `action`: **KeepPlaying** (no timer, a song or album timer, or the end isn't near); **FadeNow**: fade to silence over `fade_ms` from now (10 s, or what is left; 0 once the end has passed: stop now), pause, then `sleep_timer_ended(listened_ms)`; **StopAtSongEnd**: the song ends inside the last 10 s, so keep full volume until `fade_from_ms` into the song, fade over `fade_ms` to its end, don't start the next song (report this one `Finished` as usual, keep the next loaded and paused), then `sleep_timer_ended(0)`. |
| `sleep_timer_ended(listened_ms)` | – | The music faded out and paused at the end (or a song or album timer's last song finished: pass 0 after reporting it `Finished`). The open play is closed as ended by the system (signal `system`), never a skip, with `listened_ms`; the queue stays where it is; the timer is cleared (`SleepTimerChanged`). When the person presses Play again, report `playback_started` for the song (a new play), not `playback_resumed`. |
| `set_sleep_timer_seconds(seconds)` | `SleepTimer` | **Testing only**, for emulator and device tests (a 15 s timer). A Minutes timer of `seconds`. Apps never offer it. |

**End of song and End of album.** `stop_after_uid` names the queue entry after which playback pauses: don't preload past it (ignore `Preload` for the entry after it), and when it ends, pause with the next song loaded, report the song `Finished`, then call `sleep_timer_ended(0)`. Act on the uid you held when the song ended: the stop point follows the queue, so it moves once `playback_ended` advances it. End of song is the current entry. End of album is the last of the current album's songs that follow it in a row in the order they will play: Up Next (in the shuffled order when shuffle is on), then Autoplay; with Repeat All it stops at the end of Up Next; with Repeat One, or for a song on no album, it is the current entry; songs that can't play offline are passed over. It is worked out again after every queue change (a skip, an edit, shuffle, repeat, an Autoplay refill, a profile's queue loading, an incoming handoff), and `SleepTimerChanged` says so. Their `ends_at_utc_ms` is an estimate: what is left of the current song from the player's last reported position, plus the songs up to the stop point; read `sleep_timer()` again when you need it fresh.

**When the end comes while paused** (the player's tick doesn't run), call `sleep_timer_ended` with the paused song's listened time, or the next `playback_started` does the same for you: a Minutes timer whose end has passed while the player was paused closes that play as ended by the system before the new one starts.

### Widgets (PLAN-UX section 20; board 34; Phase 9)

A widget never opens the database, never calls the network and never starts the core. It reads one small file per profile that the core keeps up to date while the app runs: `<data_dir>/widgets/<profile_id>/snapshot.json`, with cover thumbnails beside it in `art/`. On Android, Glance reads it from the app's files folder; on Windows the widget provider reads the same file (board 34, item 10). Nothing else in `<data_dir>` is for widgets.

| Call | Returns | Notes |
| --- | --- | --- |
| `widget_snapshot()` | `WidgetSnapshot` | The open profile's snapshot, built now from local state (the file may lag by about a second, and names only covers already saved). There is no call for another profile's: the core never reads a profile that isn't open, so a widget set to another profile reads that profile's file. Synchronous. |
| `play_mix(mix)` | `QueueState` | A widget's or the Quick Settings tile's tap. `MixRef { kind, mix_id? }`: `Id` plays that mix (pinned or in today's set) and falls back to Next up when it is gone (the set rotated, it was hidden or unpinned); `NextUp` plays Next up. With no Next up, the first pinned mix plays; with none either, `NotFound` ("No mix yet: mixes build as you listen"). The same as Play on a mix card: the mix's songs from the first, `StartedFrom::Mix` with the mix ID as context, shuffle off; offline, only songs that can play. Never builds a set, never calls the network. Synchronous. |

**Next up** is the first mix of today's set, in the set's order, that no play was started from since the set was made and that isn't the one playing now; when every mix was played, the set's first. "Today's set" is the one Home last built or fetched (`home`, `regenerate_mixes`). Under Learning off there is no set, as on Home, so no Next up.

**When the file is written.** Within about a second of a change, a burst of changes being one write: the player's reports (`playback_started`, `playback_paused`, `playback_resumed`, `playback_seeked`, `playback_ended`; never `playback_progress`), a queue change that changes the current song, a handoff away, `pin_mix`, `hide_mix`, `not_in_this_mix`, `home` and `regenerate_mixes` (today's set), `reset_suggestions`, `remove_profile_pin`, `end_guest`, `set_listening_mode`, `set_connectivity`, `sign_out` and `remove_server` (reachability), `sync_library`, and a profile opening. **At once**, before the call returns: `set_profile_pin`, `start_guest` (and `set_listening_mode(Guest)`) and `clear_listening_history`, so the history is gone from the file before anything can read it; and a profile closing (a switch, a removal, a restore), written as not playing. Every write is atomic (a temporary file, then a rename) and followed by `WidgetSnapshotChanged` with the profile's ID: redraw that profile's widgets. `remove_profile_from_device` and `delete_profile_everywhere` delete the profile's widget folder and send the same event; the widget then finds no file and says "Profile removed / Choose a profile".

**Covers.** About 256 px, fetched by the core through its own client while the app runs (pinned self-signed servers work), stored as the server sends them (JPEG or PNG; decode by content, not by name), and named by a hash of the album, its artwork tag and the size, so the name says nothing about the album and a changed cover gets a new file. Offline, a downloaded album's kept cover is copied instead. A cover the snapshot no longer names is deleted at the next write. A cover not saved yet is null; the snapshot is written again once it is.

**Colors.** Each song, mix and album carries `palette`: the colors the app draws that album's gradient from (`album_palette`, board 04) as `scheme` (`dark` or `light`), `base`, four `stops` (leading color first) and `text`, all `RRGGBB` hex, without the app-only `lowestContrast` and `sampled`. A mix takes the palette of the album its cover comes from, so the tint always matches the cover. A widget can draw one still frame of the Now Playing field from `base` and `stops`. Building a snapshot only reads palettes the database already has. The debounced writer makes the missing ones with the same work as `album_palette` (one small PNG per cover, once, through the core's own client, kept in the database, so the app's `album_palette` is free afterwards), only while the server is reachable and at most 20 per write; an album that fails is not asked for again for ten minutes. Until a palette exists it is null, and the snapshot is written again when it does. A palette made for an older cover is shown until the new one is made. Offline, only palettes already made appear. Palettes are never written to the widget folder except inside the snapshot file, and are absent under `locked` and `guest`.

**Privacy.** The file holds nothing a widget may not show:

- **A profile with a PIN**: `privacy` is `locked` from the moment `set_profile_pin` returns, with no song, no mixes, no albums and no covers (the `art/` folder is emptied). Show "Profile is locked" with Open Encore.
- **Guest**: `privacy` is `guest`, with the same emptiness. Show the neutral Open Encore card.
- **Private listening and Learning off** record no plays, so the song stays the last one played before them and the recent albums don't change; nothing shows as playing now.
- **Clear listening history** empties the song and the recent albums at once.
- The file is the profile's own: another profile's listening is never in it. The lock-screen rules (history never on a locked screen, "Hide listening history while locked") are the platform's, from `privacy`, `song.now_playing` and its own setting.

**Format (schema 1).** UTF-8 JSON, camelCase keys. Covers are file names in `art/` beside the file. `recap` (API 16) is the Recap widget's data, null under `locked` and `guest`: `{"year", "ready", "topArtist", "minutes", "plays", "pack", "colors"}`. Under 10 plays this year `ready` is false ("Your recap builds as you listen"); `pack` and `colors` are those of the recap the app last opened this year, null and empty before that. A widget that finds a `schema` above 1 shows Open Encore. Made-up example:

```json
{
  "schema": 1,
  "profileId": "jf-0123456789abcdef",
  "privacy": "normal",
  "song": {
    "songId": 412, "title": "Slow Tide", "artist": "Ember Cove",
    "albumId": 37, "albumTitle": "Golden Hour Static",
    "cover": "5d41402abc4b2a76b9719d911017c592.img",
    "palette": { "scheme": "dark", "base": "3D0000", "stops": ["CF4630", "1B1030", "C02D56", "986E00"], "text": "FFFFFF" },
    "durationMs": 222000, "nowPlaying": true
  },
  "isPlaying": true,
  "positionMs": 84000,
  "positionAtUtcMs": 1794470400000,
  "pinnedMixes": [
    { "mixId": "mix-20403-strongest", "title": "Evening Drive", "cover": "7d793037a0760186574b0282f2f435e7.img",
      "palette": { "scheme": "dark", "base": "0B1B33", "stops": ["3B82C4", "1D4E89", "0B1B33", "4FA8C7"], "text": "FFFFFF" }, "pinned": true }
  ],
  "nextUp": { "mixId": "mix-20403-timeOfDay", "title": "Rainy Focus", "cover": null, "palette": null, "pinned": false },
  "recentAlbums": [
    { "albumId": 37, "title": "Golden Hour Static", "artist": "Ember Cove", "cover": "5d41402abc4b2a76b9719d911017c592.img",
      "palette": { "scheme": "dark", "base": "3D0000", "stops": ["CF4630", "1B1030", "C02D56", "986E00"], "text": "FFFFFF" } }
  ],
  "reachable": true,
  "writtenAtUtcMs": 1794470400120,
  "recap": null
}
```

Under `locked` and `guest`, `song` and `nextUp` are null and the lists empty. `isPlaying`, `positionMs` and `positionAtUtcMs` are written on start, pause, resume, seek and song change only: while playing, the position now is `positionMs + (now - positionAtUtcMs)`, an indicator for the bar, not a clock. `song.nowPlaying` false means the last song played: show it with Play (the position fields are then 0). A snapshot that changed only in its time isn't written again. `pinnedMixes` is newest pin first, up to 10; `recentAlbums` up to 8, newest first, from the profile's play log. `reachable` false (offline, signed out, or the server ended the sign-in) shows "Saved mixes / Server not reachable". A file whose `writtenAtUtcMs` is over 24 hours old dims and says Open Encore to refresh. No song, no mixes and no albums is "Nothing yet / Mixes build as you listen".

### Sound analysis (docs/adr/core-0019 and core-0020; Phase 10)

The core works out what each song sounds like once, from about 30 seconds of its audio, and keeps it in the profile's database. It is off until the person turns it on, and it never touches the server's CPU: the device reads the song with small range requests on the original file (about 1 MB a song, no transcoding). The platform ships the model file (`yamnet-v1.bin`, 3.9 MB, Apache-2.0, with its NOTICE) and schedules the job (Android: WorkManager, unmetered network and charging); the core decides what to do next and when to stop.

| Call | Returns | Notes |
| --- | --- | --- |
| `set_sound_model(path)` | – | Give the core the model file, once at start. Refused with words if the file is missing, cut short or from a version this build does not know. Analysis does nothing without it (`NoModel`). |
| `sound_settings()` / `set_sound_settings(settings)` | `SoundSettings` | `enabled` (off until asked), `wifi_only` and `charging_only` (both on by default). Per profile. |
| `sound_status()` | `SoundStatus` | `songs`, `analysed`, `unavailable` (the audio couldn't be read), `running`, `model_loaded`, `bytes_estimate` and `minutes_estimate` for the rest (from what this device has measured, or about 1.2 MB and 3 s a song before that), `last_stop` while songs wait. For Settings > Sound analysis and Home's card. |
| `run_sound_analysis(network, power)` | `SoundRun` (async) | Analyse what waits, one song at a time, most useful first (liked, then played, then downloaded, then newest), until done or blocked. `power`: `charging`, `battery_saver`, `hot`. Ends with `SoundStop`: Done, Stopped, AlreadyRunning, NotEnabled, NoModel, WaitingForWifi, WaitingForPower, Paused (battery saver or heat), Offline, ServerBusy (three songs in a row the server failed to serve: try later), SignInNeeded, NoProfile. A song the server failed to serve is never marked; one whose audio can't be read (a format with no decoder such as Opus, a damaged file) is saved as unavailable with the reason and left alone. |
| `stop_sound_analysis()` | – | End the run after the song it is on. |
| `retry_unreadable_sounds()` | `u32` | Put the unreadable songs back in the queue. |
| `delete_sound_analysis()` | `u32` | Forget every analysis (Settings > Sound analysis > Delete): here, on every device of the profile (a `soundDelete` event, a tombstone like Clear history) and the companion's shared copy for that media server (rows stored before it). Analysis on again starts over. |
| `moods()` | `Vec<MoodTile>` | Browse by mood (board 07): the moods this library has from what its songs sound like, each with at least 25 songs, in a fixed order; empty until 60 songs are analysed. Energy, brightness and dynamics are placed in thirds of this library (so every library has its own calm and lively songs), tempo is absolute (slow under 95 BPM, fast from 120). Titles are only words tied to what is measured: Calm and Warm, Quiet and Bright, Slow and Easy, Steady Groove, Bright and Lively, Upbeat and Fast, Heavy and Dark, Big Swings. `MoodTile`: `mix_id` (`mood-<id>`, the same every day), `title`, `song_count`. Open one with `mix(mix_id)`: the mix is made fresh each time it opens (the mood's songs this person is likely to enjoy, with the daily mixes' caps), `MixKind::Mood`, and kept so a pin, a download or a widget finds it. Reset suggestions and Clear listening history drop the kept ones. |
| `train_ranker_if_due()` | `bool` (async) | Train the profile's learned ranker when it is due (docs/adr/core-0020): 300 or more plays in this learning epoch and none trained yet, 200 new plays since, a week with new plays, or the history was cleared. With a companion server the server trains it from every device's plays (`POST /recs/model`) and the device keeps a copy; without one the device trains it. Call it from the same background job (while charging). Nothing for Guest or Learning off. `true` when a new one was saved. Reset suggestions and Clear listening history drop the ranker at once. |

**Shared with a companion server (23 November 2026).** When the profile has a companion server, the devices of the same media server share the work: before analysing a batch of 16 songs, a device takes what another device already worked out (`POST /sound/lookup`) and claims the rest (`POST /sound/claim`; a claim keeps other devices off a song for an hour), and it sends what it made back every 20 songs and at the end of a run (`PUT /sound`). Only rows of this build's version, made with the same model (or marked unreadable), are taken; anything else is analysed here. Without an answer from the server a device works alone. `analysed` and `unreadable` in `SoundRun` count only this device's own work; a run can end `Done` with songs still waiting when another device holds them, and the next run looks again.

`SoundAnalysisChanged` carries `sound` (a `SoundStatus`) when a run starts, ends or makes progress (at most every 2 s), when settings change, and when the model is set. The analysis is about songs, not the person: it is kept (and used) in Guest and Private listening; only what is learned from plays follows those switches. Offline, nothing runs.

## Events

`set_listener(listener)` in Swift and Kotlin (implement `CoreListener.on_event`), `events()` in Dart (a `Stream<CoreEvent>`). One listener at a time: setting a new one replaces the old. `clear_listener()` (Swift, Kotlin) and `stopEvents()` (Dart) stop events. In Dart, `stopEvents()` is what ends the stream: cancelling a subscription alone does not, because the core still holds the stream. One `CoreEvent` record; only the fields its `kind` names are set.

| `kind` | Set fields | When |
| --- | --- | --- |
| `QueueChanged` | `queue` | After every queue change |
| `NowPlaying` | `now_playing` (null when the queue ended) | The current song changed |
| `Preload` | `preload` | 20 s before the end: load this song now |
| `SyncProgress` | `sync_source_id`, `sync_done`, `sync_total` | During `sync_library` |
| `SyncStatusChanged` | `sync_status` | The companion sync's state or pending count changed |
| `RemoteChange` | `remote_change`: `liked_song_ids`, `unliked_song_ids`, `playlist_ids`, `history`, `library_sync_suggested` | Another device's changes arrived |
| `CredentialChanged` | `credential` (`source_id` 0, `token`; empty means delete) | The companion token rotated: store it before anything else, the old one no longer works |
| `DevicesChanged` | `output_devices` | The picker's devices or their states changed |
| `ContinueAvailable` | `device` | Show "Continue from <name>" (board 12, item 1): once per session per device, never while this device plays; never transfer by itself |
| `HandoffIncoming` | `handoff`: `transfer_id`, `device_name`, `entry`, `position_ms`, `playing`, `volume`, `unknown_songs` | Playback is coming here: load `entry`, then `handoff_ready` |
| `HandoffConfirmed` | `handoff` | The other device started: fade out and pause |
| `HandoffFailed` | `handoff` with `reason` | It didn't happen; a sender keeps playing |
| `RemoteCommand` | `remote_command` | Another device controls this one: do it |
| `RemoteState` | `device` | The device you control changed |
| `DownloadsChanged` | – | What is downloaded or playable changed: read `download_marks` again |
| `DownloadProgress` | `download`: `item_title`, `item_saved`, `item_total`, `song_title`, `songs_done`, `songs_total`, `bytes_done`, `bytes_total?` | The transfer moved on (at most every `downloads.progressEveryMs`): the progress notification and the ring |
| `SleepTimerChanged` | `sleep_timer` (null: no timer now) | The sleep timer was set, extended, cancelled, put back or ended (also by a handoff, or found run out), or a song or album timer's stop point moved with the queue: update the card, the sheet and where preloading stops |
| `WidgetSnapshotChanged` | `widget_profile_id` | That profile's widget snapshot was rewritten, or deleted with the profile: redraw its widgets from the file (Phase 9) |
| `SoundAnalysisChanged` | `sound` | Sound analysis started, made progress, stopped, or its settings or model changed: update Settings > Sound analysis and Home's card (Phase 10) |
| `ListeningChanged` | `listening` | What is recorded changed: learning, Private listening (on, off, or run out after 2 hours of silence), Guest, a profile opening (API 15) |

## Types

All are plain records and enums. IDs and times are 64-bit signed integers (milliseconds, UTC) because Dart has no unsigned 64-bit integer; counts are 32-bit.

| Type | Fields |
| --- | --- |
| `CoreConfig` | `data_dir`, `device_id`, `device_name`, `platform` |
| `ServerCheck` | `kind` (`ServerKind`: `Jellyfin`, `Subsonic`, `Emby`, `Plex`), `base_url`, `name`, `version`, `server_id`, `plain_http_on_local_network` |
| `QuickConnectStart` | `code`, `expires_in_seconds` |
| `PlexLinkStart` | `code`, `link_url`, `auth_url`, `expires_in_seconds` |
| `PlexServerChoice` | `server_id`, `name`, `version`, `owned` |
| `SignedIn` | `profile_id`, `source_id`, `credential_key`, `token`, `user_name` |
| `SourceToken` | `source_id`, `token` |
| `PickReason` / `ReasonKind` | `kind`, `song?`, `count?`, `of?`, `days?`, `time_of_day?`, `artist?`, `genre?` / FinishedOften, PlayedTogether, TimeOfDay, YouLikedIt, Rediscover, SameArtist, SameGenre, PlayedElsewhere, NewToYou, RecentlyAdded |
| `WhyThisSong` | `reasons`, `sounds_like` |
| `NotInterestedItem` | `song_id?`, `artist?`, `label`, `reason`, `added_utc_ms` |
| `Home` / `MixShelf` / `MixSummary` | see Smart picks / `state`, `mixes`, `plays_so_far`, `plays_needed`, `made_utc_ms?`, `from_companion` / `mix_id`, `kind`, `title`, `subtitle`, `cover_song_ids` (the 2×2 mosaic), `song_count`, `pinned`, `made_utc_ms` |
| `MixPage` / `MixSong` | `summary`, `songs` / `song`, `reason?`, `new_to_you` |
| `SuggestionStats` / `ShelfStat` | `since_utc_ms`, `shelves` / `shelf`, `plays`, `early_skips_per_1000`, `finished_per_1000`, `artists_per_20_x10`, `repeats_per_1000` |
| `ProfileSummary` | `profile_id`, `display_name`, `credentials: [CredentialKey { source_id, key }]`, `initials`, `avatar_url?`, `locked`, `active`, `needs_sign_in` |
| `GuestSession` | `started_utc_ms`, `ends_if_idle_utc_ms` |
| `SyncStatus` / `SyncState` | `state`, `pending`, `last_synced_utc_ms?`, `server_url?`, `reason?` / NotConnected, Idle, Syncing, Offline, SignedOut |
| `RemoteChange` | `liked_song_ids`, `unliked_song_ids`, `playlist_ids`, `history`, `library_sync_suggested` |
| `CompanionDevice` | `device_id`, `name`, `platform`, `added_utc_ms`, `last_seen_utc_ms`, `signed_out`, `this_device` |
| `ServerRow` | `source_id`, `kind`, `name`, `base_url`, `version?`, `user_name`, `song_count`, `last_sync_utc_ms?`, `signed_in` |
| `SyncResult` | `source_id`, `artists`, `albums`, `songs`, `playlists`, `removed` |
| `Song` | `id`, `source_id`, `title`, `artist`, `album_artist`, `album_id?`, `album_title?`, `disc_number?`, `track_number?`, `duration_ms`, `year?`, `container?`, `has_lyrics`, `track_gain_db?`, `album_gain_db?` (ReplayGain dB) |
| `AlbumSummary` | `id`, `title`, `artist`, `year?`, `song_count`, `duration_ms`, `date_added_utc_ms?`, `has_artwork` |
| `AlbumDetail` | `album`, `songs` |
| `ArtistSummary` / `ArtistDetail` | `id`, `name`, `album_count` / `artist`, `albums` |
| `PlaylistSummary` / `PlaylistDetail` / `PlaylistEntry` | `id`, `name`, `song_count`, `duration_ms` / `playlist`, `entries` / `position`, `song?` |
| `GenreSummary` | `name`, `song_count` |
| `TopResult` / `SearchResults` | `kind`, `song?`, `album?`, `artist?`, `playlist?` / `top?`, `songs`, `albums`, `artists`, `playlists`, `lyrics` |
| `LyricMatch` | `song`, `line`, `line_index`, `start_ms?` |
| `ExportSummary` | `plays`, `likes`, `playlists`, `playlist_songs`, `bytes` |
| `QueueEntry` | `uid`, `song`, `chosen_by` (User, App) |
| `QueueState` | `history`, `current?`, `up_next`, `autoplay`, `shuffle`, `repeat`, `autoplay_enabled`, `can_undo` |
| `StreamInfo` | `song_id`, `url`, `url_with_api_key`, `headers: [HttpHeader { name, value }]`, `may_transcode`, `local` (a downloaded file), `cache_key` |
| `DownloadTarget` / `DownloadedItem` / `DownloadMarks` / `DownloadsOverview` / `DownloadSettings` / `DownloadRun` / `DownloadProgress` | see "Downloads and offline" |
| `SleepTimer` | `mode`, `set_utc_ms`, `ends_at_utc_ms` (exact for Minutes, estimated for EndOfSong and EndOfAlbum), `stop_after_uid?` (EndOfSong and EndOfAlbum), `fade_ms` |
| `SleepTimerSpec` / `SleepTimerMode` | `mode`, `minutes` (Minutes only) / Minutes, EndOfSong, EndOfAlbum |
| `SleepFadePlan` / `SleepFadeAction` | `action`, `fade_from_ms`, `fade_ms` / KeepPlaying, StopAtSongEnd, FadeNow |
| `WidgetSnapshot` | `schema` (1), `profile_id`, `privacy`, `song?`, `is_playing`, `position_ms`, `position_at_utc_ms`, `pinned_mixes`, `next_up?`, `recent_albums`, `recap?`, `reachable`, `written_at_utc_ms`; see "Widgets" (the file has the same fields in camelCase) |
| `WidgetSong` / `WidgetMix` / `WidgetAlbum` | `song_id?`, `title`, `artist`, `album_id?`, `album_title?`, `cover?`, `palette?`, `duration_ms`, `now_playing` / `mix_id`, `title`, `cover?`, `palette?`, `pinned` / `album_id`, `title`, `artist`, `cover?`, `palette?` (`cover` is a file name in the profile's `art/` folder; `palette` is the album's colors, null until made) |
| `WidgetPalette` | `scheme` (`PaletteScheme`), `base`, `stops` (four), `text`: `RRGGBB` hex, the album's `ArtworkPalette` without `lowest_contrast` and `sampled` |
| `WidgetPrivacy` | Normal, Locked (a PIN), Guest |
| `MixRef` / `MixRefKind` | `kind`, `mix_id?` (for Id) / Id, NextUp |
| `ArtworkRequest` | `url`, `headers` |
| `CoreEvent` | `kind`, `queue?`, `now_playing?`, `preload?`, `sync_source_id?`, `sync_done`, `sync_total`, `sync_status?`, `remote_change?`, `credential?`, `output_devices?`, `device?`, `handoff?`, `remote_command?`, `download?`, `widget_profile_id?`, `sleep_timer?` (the last two from Phase 9), `sound?` (Phase 10), `listening?` (API 15) |
| API 15 types | `ExplicitFilter`, `ExplicitSource`, `ListeningState`, `OnlineLyrics`, `OnlineLyricsState` (Off, NeedsCompanion, Ready), `PendingDelete`, `PendingDeleteState` (Waiting, SignInNeeded), `ProfileDeletion`, `RecapProgress`, `RecapSong`; `SongLyrics` gains `provider?` |
| `SkipTarget` | `song?`, `end_of_queue` |
| `SongLyrics` / `LyricLine` / `LyricWord` / `LyricBackground` / `LyricGap` / `Singer` | see "Lyrics" |
| `ArtworkPalette` / `PaletteSwatch` | `scheme`, `base`, `stops`, `text`, `lowest_contrast`, `sampled` / `colour`, `share` |
| `DropTarget` / `DropPreview` / `EditResult` / `SentEdits` | see "Playlists and likes" |
| Enums | `AlbumSort`, `SongSort`, `ResultKind`, `StartedFrom` (Album, Playlist, Artist, Songs, Genre, Search, Radio, Mix, Queue, History, Other), `ChosenBy`, `RepeatMode`, `ListeningMode` (Normal, Private, Guest, LearningOff), `EndReason` (Finished, PausedAbandoned, Interrupted, Error, EndedBySystem), `PreviousResult`, `Network` (Wifi, Cellular), `StreamQuality`, `TranscodeCodec`, `ArtworkOf`, `EventKind`, `ErrorKind`; from Phase 3: `SkipOrigin`, `InterruptionKind`, `LyricsSync`, `LyricsOrigin`, `LyricsFormat`, `LyricSide`, `SingerKind`, `PaletteScheme`, `DropTargetKind`, `DropRefusal` |

Names follow each language: `base_url` is `baseUrl` in Swift, Kotlin and Dart.

## Calling them

**Swift**

```swift
let core = try EncoreCore(config: CoreConfig(dataDir: dir, deviceId: id, deviceName: "Sam's iPhone", platform: "ios"))
core.setListener(listener: myListener)          // a class conforming to CoreListener
let server = try await core.checkAddress(address: "music.example.org")
let signed = try await core.signIn(baseUrl: server.baseUrl, username: user, password: pass)
keychain.save(signed.token, for: signed.credentialKey)
_ = try await core.syncLibrary()
let albums = try core.albums(sort: .recentlyAdded, offset: 0, limit: 50)
let detail = try core.album(albumId: albums[0].id)
let state = try core.play(songIds: detail.songs.map(\.id), startIndex: 0, startedFrom: .album, contextId: nil)
```

**Kotlin**

```kotlin
val core = EncoreCore(CoreConfig(dataDir, deviceId, "Pixel 9", "android"))
core.setListener(object : CoreListener { override fun onEvent(event: CoreEvent) { /* post to UI */ } })
val server = core.checkAddress("music.example.org")             // suspend
val signed = core.signIn(server.baseUrl, user, pass)            // suspend
keystore.save(signed.credentialKey, signed.token)
core.syncLibrary()
val albums = core.albums(AlbumSort.RECENTLY_ADDED, 0u, 50u)
```

**Dart**

```dart
await RustLib.init(externalLibrary: ExternalLibrary.open(libraryPath));
final core = Encore.create(config: CoreConfig(dataDir: dir, deviceId: id, deviceName: 'Desktop', platform: 'linux'));
core.events().listen((e) { /* ... */ });
final server = await core.checkAddress(address: 'music.example.org');
final signed = await core.signIn(baseUrl: server.baseUrl, username: user, password: pass);
await secretStore.write(signed.credentialKey, signed.token);
await core.syncLibrary();
final albums = core.albums(sort: AlbumSort.recentlyAdded, offset: 0, limit: 50);
```

The Phase 1 calls are unchanged: `hello(name)`, `core_version()` and `app_name()` are synchronous and never fail.

## Token constants

Generated from `design/tokens.json` by `tools/encore-tokens` (`make tokens` in `core/`). Never type a colour, size or duration; read it from here. Keys keep their tokens.json names. Groups become nested types, and `$source` and `$status` notes become doc comments. The core reads the same file, so the numbers it uses (preload, checkpoints, ports, search limits, stream bitrates) are the ones the platforms see.

| Token | Swift | Kotlin | Dart |
| --- | --- | --- | --- |
| `breakpoints.railWidth` | `EncoreTokens.Breakpoints.railWidth` | `EncoreTokens.Breakpoints.railWidth` | `EncoreTokens.breakpoints.railWidth` |
| `motion.timing.reduceMotionCrossfadeMs` | `EncoreTokens.Motion.Timing.reduceMotionCrossfadeMs` | `EncoreTokens.Motion.Timing.reduceMotionCrossfadeMs` | `EncoreTokens.motion.timing.reduceMotionCrossfadeMs` |
| `smartPicks.explorationPercent.default` | ``EncoreTokens.SmartPicks.ExplorationPercent.`default` `` | `EncoreTokens.SmartPicks.ExplorationPercent.default` | `EncoreTokens.smartPicks.explorationPercent.defaultValue` |

Types: whole numbers are `Int` (Swift and Kotlin; `Long` in Kotlin above 32 bits) or `int`; decimals are `Double` or `double`; text is `String`; lists are arrays or `List`. A list of objects (for example `albumGradient.exampleAlbums`) becomes a list of small records named `<Key>Item`. A Dart name that is a reserved word gets `Value` at the end. Swift and Kotlin escape reserved member names with backticks. In Swift, a group named `Type`, `Self`, `Protocol` or `Any` gets `Group` added, because `Foo.Type` always means the metatype, so `recap.type` is `EncoreTokens.Recap.TypeGroup` in Swift and `EncoreTokens.Recap.Type` in Kotlin. A group may not share a name with a built-in type the constants use (`String`, `Int`, `Double`, `Bool`, `Long`, `Boolean`, `List`, `Sendable`, `Equatable`); the generator refuses it.

**Colours** (`color`, approved 6 November 2026). `color.accents.<name>.light` and `.dark` hold the 33 Material 3 colour roles (`primary`, `onPrimary`, `primaryContainer` and the rest, through `scrim`) as `#RRGGBB` strings, for the eight profile accents. `color.defaultAccent` is `iris` on Android and desktop. Android and the Windows and Linux app use them when no album colour applies. Apple devices use Apple's system colours and do not read these. `tools/palette/palette.py` generates the schemes, and CI checks that `tokens.json` matches it.

| | Swift | Kotlin | Dart |
| --- | --- | --- | --- |
| Iris, light, primary | `EncoreTokens.Color.Accents.Iris.Light.primary` | `EncoreTokens.Color.Accents.Iris.Light.primary` | `EncoreTokens.color.accents.iris.light.primary` |

**Type** (`typography.scale`, approved 6 November 2026, measured from the renders). Pick the scale by window width, never by device: `compact` under 600 and `wide` from 600. Each role has `size`, `weight` and `lineHeight` (sp on Android, logical px in Flutter); `navLabel` and `buttonLabel` add `selectedWeight`. The family is Inter. Apple devices use Dynamic Type and do not read this scale.

| | Kotlin | Dart |
| --- | --- | --- |
| Compact page title (28, weight 500) | `EncoreTokens.Typography.Scale.Compact.PageTitle.size` | `EncoreTokens.typography.scale.compact.pageTitle.size` |

## Proven so far

- Rust tests for every layer (`cargo test` in `core/`). The Jellyfin adapter, the library sync and the whole `EncoreCore` API run end to end on a recording from a real Jellyfin 12.0.0 server, anonymized (`tools/fixtures/jellyfin/`). That covers Quick Connect, sync, browse, search, playing an album, the preload event, the play log and private listening; and from Phase 3 the recording also holds 40 songs' lyrics, 38 covers as PNG (replaced in the fixture by board 04's own art), favourites, and real playlist and favourite writes that were undone in the same session. Error paths a recording cannot hold use stand-in replies written from the server's OpenAPI document.
- CI (`.github/workflows/core.yml`) builds every target on every pull request and every push to `main`. These jobs prove the bindings and the builds, not the platforms. The Apple, Android, and Windows and Linux tracks prove them on their own devices.

| Job | Runner | What it proves |
| --- | --- | --- |
| `linux` | Ubuntu | `make check-core`: fmt, clippy and tests for `core/`, `tools/` and `server/`, plus proof that the committed bindings and token constants match what the generators produce. The licence scan of every dependency. The search and browse budgets on 50,000 songs, with the timings in the log. Then it runs the library flow over real HTTP against the Jellyfin replay: first in Rust through `EncoreCore::new` (production page size and poll interval, plus a delta sync), then from Swift (Swift 6 mode), from Kotlin on a JVM with JNA and coroutines, and from Dart. The flow is check the address, sign in with Quick Connect, sync, open an album, play it, finish a song, get the next one, and search; then fetch a song's lyrics, make an album's palette and check its base is exactly `3D0000` in every language (the same bytes everywhere), and add a song to a playlist and undo it. Each language also checks typed errors, and Dart checks the events stream. |
| `apple` | macOS | Builds `libencore_core.a` for iOS (arm64), the iOS Simulator (arm64, x86_64) and macOS (arm64, x86_64) with the plan's minimums (iOS 17, macOS 14). Links the Swift bindings for all five in Swift 6 mode and runs them, library flow included, on macOS and in an iOS Simulator. The iOS device build is linked but not run, because CI has no iPhone. Runs the palette tests natively on Apple silicon (arm64), so the golden palette is checked on ARM as well as x86_64. Packages an XCFramework of the three platforms. |
| `android` | Ubuntu | Builds `libencore_core.so` for arm64-v8a, armeabi-v7a, x86_64 and x86 at API 28 (Android 9). Checks that every one is 16 KB page aligned, as Google Play will require for app updates from 1 February 2027 ([Android docs](https://developer.android.com/guide/practices/page-sizes)), and that it exports every symbol the Kotlin bindings call. Nothing runs, because that needs an emulator or a phone. |
| `windows` | Windows | Core and server tests, the Rust library flow over HTTP, then the Dart tests (library flow included) through `encore_dart.dll`. |

A run started by hand (Actions, `core`, "Run workflow") also uploads the XCFramework (`encore-core-apple`) and the Android `jniLibs` folder (`encore-core-android`) for 7 days. A platform track can try them before its own build is set up. `apple` and `android` are skipped when a change touches only `server/`.

The Jellyfin replay is `tools/ci/replay_jellyfin.py`, standard library only. It serves the recording on 127.0.0.1, so a platform track can run its own app against it with no server: `source tools/ci/replay.sh && start_replay` prints the address to type in, then approve any Quick Connect code. Its two differences from a real server are in the file's header.

Not proven by the core track: signing in on a device, gapless playback, the lock screen and media keys. The platform tracks prove those with their players.

## What the platform tracks can build now (Phase 2)

Everything below is in API version 1 and runs on a real Jellyfin 12.0.0 recording in CI.

- **Connect and sign in (boards 18 and 21).**
  - The address field with its rules: `check_address` adds the scheme and ports, gives the plain-http warning on the local network, refuses plain http elsewhere, and returns an untrusted certificate with its fingerprint for "trust this certificate".
  - Password sign-in and Quick Connect with its code and expiry.
  - Error messages are ready to show: each error carries `reason`.
- **Keychain or keystore.** `SignedIn` hands the app the token and the `credential_key` to store it under. `open_profile` takes it back at launch. The core never writes it to disk.
- **Library sync screen.** `sync_library` with `SyncProgress` events ("Indexing 3,200 of 12,480"), and the server row (`servers`) with its song count and last sync.
- **Offline browse.** These all answer straight from the mirror, synchronously and paged, under 50 ms per page on 50,000 songs:
  - albums (four sorts), songs (four sorts), artists;
  - an artist's page (`artist`, with their albums) and `artist_songs`, an album's songs in disc and track order;
  - playlists with missing songs marked;
  - genres, and recently added.
- **Search (board 07).** Top result, songs, albums, artists, playlists; accent-insensitive and typo-tolerant; recent searches.
- **Queue (boards 11 and 42).**
  - play, play next, add to Up Next, move, remove, clear, undo;
  - shuffle and repeat;
  - previous: it restarts the song after 3 s.
  - The app redraws on `QueueChanged` and `NowPlaying`.
- **Playback.**
  - `stream_for` gives a URL and header for the quality set with `set_stream_quality` (with an `ApiKey` URL for players that can't send headers).
  - The `Preload` event comes 20 s before the end, for gapless playback.
  - The player reports with `playback_started`, `playback_progress` and `playback_ended`, and `lyric_line_tapped` for lyric jumps. The core writes the play log.
- **Private listening and Guest.** `set_listening_mode`: nothing is written while it is on.
- **Artwork and lyrics.** `artwork` URLs at an exact size (and, from Phase 3, `lyrics` and palettes below).

## What the platform tracks can build now (Phase 3)

Everything below is in API version 2, tested in Rust on the owner's real Jellyfin recording, and called from Swift, Kotlin and Dart in CI.

- **The lyrics view (board 10).** `lyrics(song_id)` gives everything the view needs:
  - lines in order with filled-in end times; words with their own times for the word-by-word fill;
  - the second singer's side, background vocals, translations;
  - the gaps for the breathing dots, the instrumental flag, and the three states (word, line, unsynced).

  Tap a line: `lyric_line_tapped`. The owner's lyrics are line-synced today; word-timed lyrics need no app change when they arrive.
- **Album gradients (board 04).** `album_palette` and `playlist_palette`: the base, four stops, the text colour, the scheme (light art flips) and the contrast, the same on every device. Draw the moving field, the album and playlist page tint, and the mini player tint from it; with no cover, use the profile accent.
- **Swipes (board 42).**
  - `skip_next(Swipe)` and `skip_previous(Swipe, position)`, and the same calls for headsets, cars, the lock screen and keys;
  - `next_target` / `previous_target` to draw the neighbour or the rubber band at the end of the queue;
  - `playback_interrupted` (unplug, output switch, call, assistant) and `playback_seeked`.

  The core decides what each skip teaches, and songs passed over in quick swipes leave no trace.
- **Row swipes.** Play Next and Add to Queue (`add_to` with PlayNext or UpNext), Remove on your own playlists (`remove_from_playlist`), each with Undo (`undo`).
- **Drag and drop, and every menu twin (board 43).**
  - `drop_preview` for the tip, the count badge, "already there", the confirm over 100, the new playlist's name and the refusal reason;
  - then `add_to` with the whole list in one call: a playlist at the line, a new playlist, Liked Songs, Up Next at the line, or Play Next;
  - `move_in_playlist` to reorder, `rename_playlist` for the name field, `undo` for the toast and Ctrl/Command+Z.
- **Likes.** The heart (`are_liked`, `like`, `unlike`) and Liked Songs (`liked_songs`); likes are Jellyfin favourites, so other Jellyfin apps agree.
- **Offline edits.** All of the above work offline; `pending_edits` can drive a "Waiting to sync" note, and `send_edits` sends at once when the network returns.
- **Backup and restore.** `backup_profile` / `restore_profile` for a settings page and `export_profile` for Export (board 19).
- **Lyrics in search.** `SearchResults.lyrics` and `fetch_lyrics_ahead` after a sync (board 07: "lyrics included when the server has them").

## What the platform tracks can build now (Phase 4)

Everything below is in API version 3. It is tested in Rust, including two real cores against a real companion server and against its Docker image (amd64 and arm64), and called from Swift, Kotlin and Dart in CI.

- **The profile switcher** (board 14): the sheet from `profiles()`, switching with `switch_profile` (Keep playing or Stop and switch), PIN and biometric locks, Manage profiles, Remove from this device, Add account (the existing sign-in), and the "Sign in again" row.
- **Guest**: `start_guest`, the "Guest, nothing is saved" banner from `guest_session()`, and `end_guest`.
- **The companion server** (boards 18 and 19): Connect a companion server, the sync status row, Devices with sign-out, and Delete profile and its data.
- **Keychain handling**: the companion token (`source_id` 0) arrives and rotates through `CredentialChanged`.
- **The server**: anyone can run it next to Jellyfin with server/compose.yaml.

## What the platform tracks can build now (Phase 5)

Everything below is in API version 4. It is tested in Rust on the owner's recording, against generated listeners (docs/core/REPLAY-RESULTS.md) and end to end with the companion server, and called from Swift, Kotlin and Dart in CI.

- **Home and the Mixes tab** (boards 05, 15, 23): Made for you with every card state, Rediscover, Recently played, Deep Cuts, Recently added, Most played; mix pages with a reason per row; Pin, Hide, Regenerate, Save as playlist, Not in this mix.
- **The queue's Autoplay section** (board 11) and its switch; radio from any song, album, artist or playlist; Smart shuffle with the spark mark.
- **Why this song, More/Fewer like this, Not interested** with Undo and its Settings list (board 38).
- **Settings, Mixes and suggestions:** How adventurous, Learn from my listening (`set_listening_mode`), Reset suggestions, Clear listening history, How suggestions are doing.

## What the platform tracks can build now (Phase 7)

Everything below is in API version 5. It is tested in Rust with two real cores, a real companion server and real WebSockets (the tap to the other device's confirmation in 15 to 19 ms on loopback). Swift, Kotlin and Dart call it in CI on every platform.

- **The output sheet** (board 12): This device, the system outputs (the platform's own), Your devices with their states, the Hold menu (Control only, Rename, Sign out this device), offline devices dimmed, and the three empty states.
- **Push and pull**: tap a device, the Continue banner, This device to pull back, with the success and error haptics and the toast.
- **Remote control**: the "Playing on…" capsule, transport, scrub, volume and queue edits on the playing device.
- **The player's part**: `HandoffIncoming` then `handoff_ready`; `RemoteCommand`; `playback_paused`, `playback_resumed`, `set_volume_level`.

## What the platform tracks can build now (Phase 8)

Everything below is in API version 6. It is tested in Rust on the Jellyfin recording with a stand-in that serves audio, fails, cuts a transfer short and resumes it (`api/core/tests/downloads.rs`); Swift, Kotlin and Dart download a song from the replay in CI and play it from its file.

- **Downloads everywhere**: the Download button on album, playlist and mix pages, Download / Remove download in every menu, the badge, the ring and the warning dot on tiles and rows, "7 of 12 saved".
- **The Downloads page** and its settings; Library's Downloaded chip; Search's Downloaded scope.
- **Offline**: the banner ("Offline. Showing downloaded music"), everything that can't play dims and refuses a tap with the reason, the queue passes over it, Autoplay keeps going from downloads.
- **The platform's part**: a background job that calls `run_downloads` (and `stop_downloads` when stopped), `set_connectivity` on every network change with the player's fully cached keys, and the progress notification from `DownloadProgress`.

Not available yet: shared household devices across profiles (later, the owner's choice), recaps (Phase 11), finding the companion on the network by itself (mDNS; the address is typed).
