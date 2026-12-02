# A site declares its schema in its own repository

*2026-12-03, restating decisions of 2026-09-27*

## Context

The schema could live in the CMS, edited through its admin UI, as most of them
do. But the site that consumes it is already a project under git, and the shape
of its content is part of how it is built.

## Decision

- A site declares its models in its own repository: with `defmodel` from
  `koya-sdk`, or with `defineSchema` from `koya-ts-sdk`.
- The declaration builds plain data, and the SDK sends it to the server as JSON.
- `plan` shows what would change, `deploy` applies it, and `pull` reads back
  what the server holds. In Lisp they are REPL functions; `koya-ts-sdk` has
  them, with `types`, as a CLI run from npm scripts, since on that side there
  is no REPL to keep them in.
- The admin UI shows the schema but cannot edit it.

## Consequences

- The schema is reviewed and reverted like the rest of the site.
- A client in another language only has to send the same JSON, and a deploy
  from it is as safe as one from Lisp, since the server computes the diff and
  refuses destructive changes without `force`.
