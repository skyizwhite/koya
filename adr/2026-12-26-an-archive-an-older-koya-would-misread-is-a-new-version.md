# An archive an older koya would misread is a new version

*2026-12-26*

## Context

A koya reads the parts of an archive it knows and passes over the rest. Version
3 was made for the inquiries and the inquiry keys, which a koya before them
would have left out without a word, so that the site's form could no longer
send.

A webhook can now name the fields it sends. A koya that does not know this would
import the webhook without it and send every field, an inquiry's included, to a
receiver the schema keeps them from.

## Decision

- An archive is given a new version when a koya that reads the last one would
  import it and then do something its schema or its data does not say. What an
  older koya can leave out harmlessly, such as the order of the models, needs
  none.
- An archive is written as version 4, whether any of its webhooks names fields
  or not.
- Versions 1, 2 and 3 still import: 1 and 2 as archives with no inquiries.

Writing version 4 only for a space whose webhooks name fields was weighed. More
archives would go into an older koya, which is not promised, and whether one
does would depend on what its schema holds.

## Consequences

Every archive this koya exports is refused by an older one, which says the
version is unsupported; one exported before is still imported by a newer one.
