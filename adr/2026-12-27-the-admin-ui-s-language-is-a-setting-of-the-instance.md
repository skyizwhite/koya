# The admin UI's language is a setting of the instance

*2026-12-27*

## Context

The admin UI was in English only. It is to be shown in other languages, Japanese
first, so something has to say which one a page is drawn in. It could follow what
the browser asks for, be chosen by each browser, or be one choice kept with the
server's data.

koya has one owner, who signs in alone. The time zone the admin UI shows is
already one setting kept with the data.

## Decision

- The owner picks the language on the Settings page, and it is kept with the
  time zone. Every page of the admin UI is drawn in it, the login page included.
- It is English until the owner picks another. What the browser asks for is not
  read.
- What the owner and a site wrote, such as the names of models and fields and
  their help, is shown as it was written.

## Consequences

- An instance that is upgraded stays in English until its owner changes it.
- The owner sees one language in every browser, and a backup carries it.
- The login page is in the owner's language for whoever opens it.
