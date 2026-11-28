# A copy syncs by taking its origin's contents whole

Superseded by adr/2026-11-29-a-sync-replaces-the-copy-s-contents-by-its-origin-s.md

*2026-11-29*

## Context

A space duplicated for a second environment, such as a site's development,
falls behind the space it was copied from as editors keep writing there. Its
users want to bring it up to date without making a new copy, which would take
a new name and new keys. Bringing it up to date could merge the two spaces'
contents, or replace one side with the other.

## Decision

- A space duplicated with sync enabled keeps the space it was copied from as
  its origin. Sync is asked for on the copy's page, and only from origin to
  copy.
- A sync replaces the copy's contents, their history and its media by the
  origin's, copied as a duplicate copies them. Nothing is merged: what only
  the copy holds is gone.
- What belongs to the copy as a space stays: its schema, webhooks, webhook
  secret, keys and logs. Nothing is sent to its webhooks, as an import sends
  nothing.
- A copy whose origin is deleted has none, and syncs no more.

## Consequences

- A sync is one step that either takes everything or leaves the copy as it
  was, and needs no record of what changed on either side since the last one.
- Writing in the copy is for trying things out: a sync overwrites it.
- Each sync copies every media file again, under new ids, and gives each draft
  a new preview key.
