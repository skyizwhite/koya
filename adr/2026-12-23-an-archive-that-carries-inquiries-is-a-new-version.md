# An archive that carries inquiries is a new version

*2026-12-23*

## Context

A space's archive carries its inquiries and its inquiry keys, as it carries its
contents and its other keys. An archive was written as version 2, and a koya
that reads version 2 reads only the parts it knows: given an archive with
inquiry keys, it would import the space and leave the keys out without a word,
and the site's form would stop being able to send.

## Decision

- An archive is written as version 3, with an `inquiries` array after
  `contents`, read one inquiry at a time as contents are, and `inquiryKeys`
  beside the other keys.
- Versions 1 and 2 still import, as archives with no inquiries.

Keeping version 2, since every part it adds is optional, was weighed. A koya
before inquiries could then take an archive that has them and lose its inquiry
keys, where a version it does not know is refused whole.

## Consequences

Every archive a koya with inquiries exports, whether the space has any or not,
is refused by an older koya, which says the version is unsupported; one
exported before is still imported by a newer one.
