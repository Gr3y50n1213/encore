# ADR core-0036: Pinned and hidden mixes sync

Date: 30 November 2026
Status: accepted (finish run)

## Context
Plan section 5 lists pinned items among the mutable state a profile syncs, last writer wins. ADRs core-0013 and core-0029 kept pins and hides on the device, so another device did not show a pin, and a TV on its own (ADR android-0014) showed a mix hidden on a phone and none of its pins.

## Decision
- **Two events.** `mixPin` (`mixId`, `pinned`, and `mix`: the pinned copy with its songs) and `mixHide` (`mixId`, `hidden`). For each mix the latest (clock, device) wins, pins and hides apart. They sync like every other event, and are held back while "Sync listening to my server" is off, as other things that say something about taste are.
- **Changes to a pinned mix** (a new name, other songs, Not in this mix) send its pin again. Names and refreshes of unpinned mixes stay on the device.
- **Pins made before this** are announced once, at the next send. Hides made before it are not.
- **Receiving.** A newer copy takes the old one's place in the list; a new pin goes first. A mix downloaded on a device keeps its pin there when another device unpins it, since the download needs its songs. A downloaded pin's songs follow the new copy. A set fetched from the server is shown without the hidden mixes.
- **The limit of 10** holds where a mix is pinned. Two devices pinning while apart can make more; none is dropped.
- **Guest** pins and hides are never sent.
- **The server** leaves hidden mixes out of the sets it builds, and answers a TV with the pinned mixes first and then the day's others that nobody hid. With Made for you off a TV gets the pinned mixes, as the devices do (this replaces the empty list of ADR core-0034).

No call or type changed. `hide_mix`'s comment names an `unhide_mix` that was never made; no platform offers Undo for a hide, so none was added, and `mixHide` with `hidden` false is understood for when one does.

## Unverified
- Not tried between real devices, or on a Roku.
