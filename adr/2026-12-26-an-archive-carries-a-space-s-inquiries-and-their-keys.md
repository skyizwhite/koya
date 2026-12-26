# An archive carries a space's inquiries and their keys

*2026-12-26*

## Context

An archive moves a space to another koya whole: its contents with their history,
its media and its keys. This was decided on 2026-12-23 for its inquiries too,
together with the version an archive then had. The version has changed since;
this still holds.

## Decision

- An archive holds the space's inquiries in an `inquiries` array after
  `contents`, written and read one inquiry at a time, as contents are.
- It holds the inquiry keys, as `inquiryKeys`, beside the other keys.

## Consequences

- A site's form goes on sending to an imported space with the key it has.
- An archive holds what visitors sent, and is to be kept as the database is.
