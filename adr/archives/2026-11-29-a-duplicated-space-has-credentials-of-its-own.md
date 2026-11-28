# A duplicated space has credentials of its own

Superseded by adr/2026-11-29-a-copy-takes-no-credential-of-its-source.md

*2026-11-29*

## Context

A site wants a second space to work against, such as one for its development,
holding what its production space holds. Export and import move a space as it
is, keys and webhook secret included, so that a site's `.env` keeps working;
an import cannot make a second copy beside the first, since the keys and the
media ids it brings are already taken. A copy made to sit beside its source
needs to differ from it where the two must not be confused.

## Decision

- **Duplicate** on the spaces page makes a new space from an existing one,
  directly, without an archive.
- The copy takes the source's schema with its webhooks, every content with its
  id, draft, dates and history, and every media file.
- It takes none of what opens the source: no delivery or management key, a
  new webhook secret, and a new preview key for each draft. A key made for the
  copy opens the copy alone, and a receiver checking the source's signature
  refuses the copy's webhooks.
- A content keeps its id, which is the space's own, so references and a site's
  code that names an id find the same content in either space. A media id is
  the whole instance's, so each copy gets a new one, and every media field and
  rich text image of the copy, in its history too, is changed to point at it.

## Consequences

- A site points at the copy by its space name and keys made for it, and the
  source is never reached through the copy.
- A copy's webhooks are the source's until the site deploys a schema of its
  own to it; they reach the same URLs, signed with a secret their receiver does
  not know.
- Duplicating holds every media file twice on disk.
