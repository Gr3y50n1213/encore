# ADR core-0029: One mix's name, its refresh, and what skips teach

Date: 29 November 2026
Status: accepted

## Context
PLAN-PRODUCT 7.1 gives each made-for-you mix a Regenerate action and a name the listener
can change, and says skips inside a mix are the strongest feedback: three early skips in a
row swap the rest quietly, a mix played through more than 70% becomes more likely, one
skipped through repeatedly is retired. The day's set is replaced whole, by the device or by
the companion server's copy, so anything done to one mix must survive that.

## Decision
- `rename_mix` and `refresh_mix` change the kept copies (today's set, pins, moods) and are
  remembered beside them, so a set fetched again gets them back. A name stays with the mix's
  ID; refreshed songs stay with the set they were made for. Regenerating the whole set
  forgets both (a pinned mix keeps its own). Like pins and hides, they do not sync.
- A refresh picks the songs nearest the mix's mood that it doesn't hold, under the daily
  mixes' caps (`remix` in `encore-recs`).
- Verdicts come from the play log (`startedFrom` mix and its ID), so the device and the
  companion reach the same ones. Over 14 days, per mix with at least 5 counted plays: more
  than 70% enjoyed makes the nearest mood weigh half as much again; 60% or more skipped
  leaves it out while another mood remains. A song skipped within 30 s inside a mix stays
  out of mixes for those 14 days. "Repeatedly", 60%, 5 plays and 14 days are starting
  values.
- The swap runs when the fourth song starts: the three plays before it were skips within
  30 s of this mix, within 30 minutes. It replaces the mix's songs left in Up Next,
  leaning away from what the three share. Nothing is swapped while plays aren't recorded.

## Alternatives considered
Storing a verdict per mood on the device: the companion would not see it, and the log
already holds everything. Changing the stored mix during a swap: the page would change
under the listener and a pin would lose its songs.

## Consequences
A swapped song is marked as the app's choice, so skipping it teaches as strongly as any
other suggestion. Syncing names and refreshes across devices would need new event kinds. (Pins and hides sync since ADR core-0036, a pinned mix with its name and songs.)
Removing the verdict step in `build_mixes` undoes the learning without data changes.
