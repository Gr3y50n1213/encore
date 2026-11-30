# ADR core-0030: Household learning, the monthly recap and the Recap widget

Date: 29 November 2026
Status: accepted

## Context
PLAN-PRODUCT sections 7, 10 and 25 ask for opt-in household learning (profiles on one
server share anonymous co-listen counts, and the recap may name a deep cut almost nobody
else plays), a monthly recap from the same engine, "Since 14 Jun" in the year a profile
began, and PLAN-UX section 20 a Recap widget.

## Decision
- The companion holds each profile's switch. Only profiles of the same media server that
  both turned it on are counted. It hands out two things: for ranking, pairs of song keys
  with the number of sessions that held both (at most 5,000 pairs); for the recap, the
  number of other opted-in profiles that played each of the requester's songs. No names,
  IDs or times. Counted at request time from the synced log, so turning it off takes
  effect at once and nothing derived is stored on the server.
- With two opted-in people the counts are necessarily the other's. The switch's text says
  so.
- Smart picks add the pairs at 0.2 of an own session, at most 10 sessions a pair. A device
  keeps a copy and asks again after a day.
- The deep cut: the most played song after the number one, 5 plays or more, that at most
  one in five of the others played. A device building its own recap has no household input
  and leaves the beat out; the server's recap wins when it answers.
- The monthly recap is the engine's short form over one month, built on the device.
- "Since": the first of the first play and the day the device added the profile's first
  source, only when nothing was heard before the year and no earlier recap exists.
- The widget's numbers are two sums over this year's plays, not a recap build; the pack
  and colors are those of the last recap the app opened.

## Alternatives considered
Storing aggregates on the server: faster, but opting out would leave traces. A minimum of
three people before sharing: most households would never get anything, and the plan names
two.

## Consequences
A library of many opted-in profiles costs the server a read of their logs per mix build;
20 profiles are counted at most. Removing the three routes removes the feature; recaps
already locked keep their beat, which holds counts only.
