# A copy takes no credential of its source

*2026-11-29, restating a decision of the same day*

## Context

A site wants a second space to work against, such as one for its development,
holding what its production space holds. Export and import move a space as it
is, keys and webhook secret included, so that a site's `.env` keeps working;
an import cannot make a second copy beside the first, since the keys it brings
are already taken. A copy made to sit beside its source needs to differ from it
where the two must not be confused.

## Decision

- **Duplicate** on the spaces page makes a new space from an existing one,
  directly, without an archive.
- The copy takes the source's schema with its webhooks, every content with its
  id, draft, dates and history, and every media file with its id.
- It takes none of what opens the source: no delivery or management key, a
  new webhook secret, and a new preview key for each draft. A key made for the
  copy opens the copy alone, and a receiver checking the source's signature
  refuses the copy's webhooks.

## Consequences

- A site points at the copy by its space name and keys made for it, and the
  source is never reached through the copy.
- A copy's webhooks are the source's until the site deploys a schema of its
  own to it; they reach the same URLs, signed with a secret their receiver does
  not know.
- Duplicating holds every media file twice on disk.
