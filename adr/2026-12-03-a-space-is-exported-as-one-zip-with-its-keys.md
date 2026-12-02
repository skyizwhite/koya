# A space is exported as one zip, with its keys and webhook secret

*2026-12-03, restating decisions of 2026-09-27*

## Context

There was no way to take a space out of koya as a whole: no off-host copy short
of the raw SQLite file, no way to move a space to another server, and no way to
seed a development instance from production. A backup of the volume is the
operator's copy of the whole instance; this is the portable copy of one space.

A site's `.env` holds its delivery and management keys, and its webhook
receiver checks the webhook secret. A moved space whose keys changed would
break the site.

## Decision

- An export is one zip. It holds `space.json` and every media file under
  `media/`.
- `space.json` holds the schema with its webhooks, every content with its
  published data, draft, draft key, system timestamps and history, the media
  rows, the keys and the webhook secret.
- Keys travel as they are stored, as SHA-256, so the archive holds no key that
  can be used. The webhook secret is stored in plain text, because it is sent
  with every call, and travels in plain text.
- An import makes the space again from that zip, under the same name.

## Consequences

- Moving a space to another server is exporting it, importing it there, and
  pointing the site at the new instance; nothing about its keys or secret
  changes.
- With the secret and every draft in it, an archive is to be kept as privately
  as the database.
- A development instance seeded from production sends to production's
  webhooks. Point them elsewhere with a deploy if that matters.
