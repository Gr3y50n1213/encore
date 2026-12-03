# Quality checks (plan section 24)

Where Encore stands against the production-readiness checklist (`docs/shared/PLAN-UX.md`,
section 24), from a read of the code and its tests on 3 December 2026 (version 1.1.2), brought
up to date for 1.2.0. Apple
items are left out (there are no Apple apps) and store items too (releases are GitHub only).

**How far to trust this.** Every fault below was checked in the code before it was fixed or
listed. The "proven" lines name tests that exist and run in CI; they were not each re-run or
re-read a second time. Nothing here was tried on a device, except where it says so.

## Found and fixed (in 1.1.3)

- Moving playback from a device listening privately kept recording where it arrived.
- Songs added to playlists under Private listening, or with learning off, fed suggestions.
- A watch play made before Clear listening history came back when delivered after it.
- Windows and Linux: a song cut off by quitting or switching profile was left out of the recap.
- Web, LG, Samsung: the sleep timer only paused (no fade) and the song was later logged as a
  skip; Roku logged the skip too. An error on a paused song skipped and played aloud.
- Android: a slid-off hold on Previous or Next swallowed the next tap; pausing right after a
  swipe didn't stick; About left out the sound-analysis libraries and 13 others (now checked
  in CI by `tools/ci/check_about_list.py`).

## Found and fixed (in 1.2.0)

- Swiping back while controlling another device restarted the song instead of going back.
- Android: the sleep timer running out just after a swipe left the new song playing; a swipe
  during its fade made the volume jump; Sleep mode's play button did not change shape.
- Android tablet: dropping a song already in a playlist offered no "Add anyway".
- Android: status-bar icons could be faint partway through a dark-to-light fade.
- Web: content could sit under a phone's notch or gesture bar (`viewport-fit=cover` removed).
- New, so listed here: the desktop equalizer and crossfade. Reviewed independently and put
  through a seeded random-control stress test (`core/encore-audio/tests/stress.rs`). Not yet
  heard on a real computer.

## Known faults, not fixed

| Fault | Why it waits |
| --- | --- |
| Foldables: Sleep mode and the recap ignore the fold; scroll position may be lost folding to book posture | No foldable to try them on |

## Things to know about the build

- `changes_wait_while_the_server_is_away_and_arrive_when_it_is_back` (server tests) has failed
  repeatedly on one Windows build and passed on others with the same server code. It restores a
  companion server from copied files and a phone's sign-in is sometimes refused afterwards
  ("sign-in has ended"). Likely the test (copying a just-stopped server's database), not
  proven. In real use a restored server may ask a device to sign in again.
- GitHub's dependency warnings (41 on 3 December, two critical) are all inside LG's packaging
  tool `@webos-tools/cli` 3.2.6, which locks its own libraries. It is used only to build the
  LG package. 3.2.6 was the newest version.

## The checklist

Proven = a test checks it and CI runs the test. Partly = some of it. Person = needs a real
device or senses. Open = could be tested automatically and isn't.

### Playback and state
| Item | State | Notes |
| --- | --- | --- |
| Gapless, crossfade, repeat, profile switch | Partly | Desktop sample-exact join and core repeat rules proven; Android sample-level gaplessness and behaviour across a profile switch are open. Crossfade on Android and desktop (desktop sample-exact) |
| Interruptions | Partly, Person | Transient audio focus (Android) and lost output (desktop, fake engine) proven. Open: unplugged headphones, lost network (by the code a network error retries, then skips, and does not resume by itself) |
| Play/pause under a failing server | Partly | Desktop proven; web fixed above; Android button state open |
| Fold, rotate, resize, split screen | Partly | Library scroll and playback across window sizes proven; split screen and posture changes open |
| Sleep timer | Proven on Android and desktop | Web fixed above; Roku not tested by a test |

### Buttons, haptics and motion
| Item | State | Notes |
| --- | --- | --- |
| Screenshot tests for every control state | Partly | Play and Previous/Next only |
| No pill-shaped pause button | Partly | Token numbers tested, not the drawn pixels |
| Radii against the pinned Material 3 Expressive | Open | `design/tokens.json` still says to confirm |
| Haptics | Person | Check long press for a double buzz, and with Haptics off |
| Reduce Motion, contrast, 200% font, right to left | Partly | Android 200% with right to left proven on main screens; Increase Contrast not handled; desktop and web partial |
| Labels and screen readers | Partly, Person | Android unlabelled-control check; TalkBack, Narrator, Orca need a person |

### Cut-outs and foldables
| Item | State | Notes |
| --- | --- | --- |
| Insets from the system, lint | Proven (Android, watch) | Desktop uses SafeArea without a lint |
| Test matrix | Open | No foldable or cutout run recorded |
| Nothing tappable on a fold | Partly | See faults |
| Status text readable during the artwork fade | Partly | Icon switch point tested; not measured on a device |

### Smart picks
| Item | State | Notes |
| --- | --- | --- |
| Beats shuffle in offline replay | Proven | `tools/recs-replay --check`; the "many skips" listener sits on the limit |
| Interruptions, errors, seeks, short plays write nothing negative | Proven in the core | Web and TV paths report no interruption signal |
| Private, Guest, learning off write nothing | Proven after the fixes above | |
| Reset and Clear, synced as tombstones | Proven after the fix above | |
| Cold start at 49 and 50 plays | Partly | 0, 40, 60 and 200 tested; 49/50 and on-screen labels open |
| Fallbacks with no model, server or network | Partly | Server off proven; offline radio and a corrupt model open |
| Budgets on a mid-range phone | Person | CI checks them on a Linux machine |
| Licences of the sound model | Proven (recorded) | No nearest-neighbour library is used |

### Year recap
| Item | State | Notes |
| --- | --- | --- |
| Byte-identical across builds | Partly | Desktop and server systems; no Android build or server-input path |
| Snapshot tests on extreme histories | Partly | Android; no 5,000-artist history; desktop and web differ |
| Never counted cases, time zones | Proven after the fix above | DST change not asserted directly |
| Late plays up to 8 January, then frozen | Partly | Late-play cases open |
| 100,000 plays on a phone | Person | The recap holds the store lock playback also uses: watch for stalls |
| New pack and hue each year, short versions | Partly | 9/10-play boundary and exact 60° not asserted |
| Screen reader text, Reduce Motion, flashing | Partly | Android Reduce Motion and TalkBack untested |

### Swipes and drag and drop
| Item | State | Notes |
| --- | --- | --- |
| Mini player and artwork swipes | Partly | Signals and arm points proven; the 600 ms settle now has a test |
| Next/Previous as accessibility actions, same code for headset, car, lock screen | Partly, Person | |
| Row swipes and 5 s Undo | Partly | Undo time open |
| Drag and drop | Partly | Core proven; over-100 dialog untested |
| Refusals, Escape, menu twins | Partly | |

### Data, sync and security
| Item | State | Notes |
| --- | --- | --- |
| Migrations, backup and restore | Proven | No backward migration promised |
| Offline two-device conflicts | Proven | |
| No telemetry; only the chosen hosts | Partly | Open: a test that a full session's connections are only the test server. Google Cast starts when Play on opens (disclosed in PRIVACY.md) |
| Tokens in the keystore, nothing secret in logs | Partly | Open: scan CI logs for the test token |
| Dependency and licence scans | Partly | Rust and Android proven; Dart packages not scanned; no vulnerability scan in CI |

### Release
| Item | State | Notes |
| --- | --- | --- |
| Signed and reproducible from a tag; notes from the changelog | Partly | Signing checked; reproducibility is a manual job; notes are written by hand; Windows installers unsigned |
| Android widgets and live surfaces (section 20) | Mostly proven | First-sync Live Update not built; lock-screen download redaction untested |

## What only a person can check

1. On a phone: play, then take a call, call the assistant, unplug headphones, switch Bluetooth,
   and lose the network. Music should pause, and come back only when it should.
2. With TalkBack on: play, like, open the queue, switch profile.
3. Haptics: one buzz per press, none when sliding off, none with Haptics off.
4. A large library (about 20,000 analysed songs): is Next instant, and does a mix rebuild
   without the music stuttering?
