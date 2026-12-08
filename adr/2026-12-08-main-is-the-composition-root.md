# koya-server/main is the composition root

*2026-12-08*

## Context

The use cases call ports, and infra implements them. Something has to load the
implementation, and it has to be outside the layers so that none of them
reaches infra. The decision of 2026-09-27 made `koya-server/main` that place,
and main also ran the operator's commands, so it depended on the domain and the
use cases as well. Those commands are now a layer of their own, `cli/`.

## Decision

`koya-server/main` is the only module that loads `infra/`. It starts and stops
the web app on top, and hands a command line with a command to `cli/`. It
depends on the log, infra, the web and the cli alone, and reaches no use case
or domain module itself.

## Consequences

- Nothing but `main` depends on `infra/`, and the layers spec holds it to that.
- Anything that loads `koya-server` gets the implementations through `main`. A
  file loaded on its own at the REPL does not.
- `koya-server` exports the cli's REPL functions beside its own, so an operator
  calls `koya-server:backup` as before.
