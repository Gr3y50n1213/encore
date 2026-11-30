# ADR android-0013: The screens for the CORE-API 16 calls

Date: 30 November 2026
Status: accepted (no mock-ups; the existing look is followed)

## Context
CORE-API 16 adds calls that boards 06, 13, 14, 18, 19 and 35 ask for. The core's rules are
in ADRs core-0029 to core-0033. A few choices are Android's.

## Decision
- **Add server and Add account are two things.** Settings' Add server, and Sign in again on
  a server page, join the open profile (`add_server*`). Add account, on the profile sheet,
  still makes or opens a profile of its own.
- **A partly failed sync** shows which server failed and is tried again like a failed one,
  unless only a sign-in ended.
- **A profile picture** is the middle square of the chosen photo, at most 512 pixels, taken
  with the system photo picker (no permission). There is no crop screen yet. None on a TV.
- **Signing out** the open profile works as before; another profile is signed out with
  `sign_out_profile`.
- **Connections.** Streams are counted where the player opens a network request (not when
  the cache answers), covers where they are fetched, DLNA and Roku where the request is
  made. Google Cast's SDK makes its own connections, so a Cast device is counted once when
  it is chosen.
- **Companion search** holds a multicast lock only while searching, and connecting to what
  was found asks first, showing the address.

## Alternatives considered
A crop screen: more to build and test for a 40 dp circle; it can be added later without a
core change. Counting Cast's traffic: the SDK doesn't report it.

## Consequences
The connections list counts requests, not bytes, and Cast's number stays low.
