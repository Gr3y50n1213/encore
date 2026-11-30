# ADR server-0001: The status page and its key

Date: 29 November 2026
Status: accepted

## Context
Plan sections 5 and 12: "a small web page for jobs, devices and storage", the admin page
bound to the home network, and a lost phone's token revoked from it. `/admin/status`
answers counts to anything on the home network. A page that names people and signs their
devices out is more than that: guests' phones and cheap gadgets are on the home network
too.

## Decision
`GET /admin` serves a static page (three files in the binary, nothing loaded from
elsewhere, a strict content security policy). Its data (`GET /admin/overview`) and its two
actions (`POST /admin/devices/{id}/sign-out` and `/forget`) need both the home network, as
before (private addresses, never through a proxy or tunnel), and an admin key: 32 random
hex digits written to `admin.key` in the data folder (owner-only on Unix), shown by
`encore-server admin-key`. The page keeps it for the tab and sends it as the
`X-Encore-Admin-Key` header, which another site's page can't make a browser send. Wrong
guesses are limited per client. `/admin/status` is unchanged.

## Alternatives considered
Home network only, as the brief suggested: anyone on the Wi-Fi could read names and sign
devices out. This machine only: the container image sees every request from Docker's
network, so the owner would be locked out. A password set by the owner: another setting to
get wrong, and a weak one invites guessing.

## Consequences
The owner reads the key once on the server (`docker exec ... encore-server admin-key`).
Deleting `admin.key` and restarting makes a new one. The page is plain HTTP on the home
network unless a proxy adds TLS, and a proxy is refused, so the key crosses the home
network unencrypted: acceptable for a home, noted in the install guide.
