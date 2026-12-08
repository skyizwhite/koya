# The server is layered, and generic parts are libs of the layers that use them

*2026-12-08*

## Context

The decision of the same day split `src/server/` into the domain, the use cases
and their ports, infra, the web and the cli, each depending only on the layers
inside it. It called the domain what koya is made of, yet listed in it parts
that would be the same in any program: TOTP, time zones, image sniffing, the
text of HTML, decimal parsing and address ranges. They are pure, and koya's
rules use them, but none of them is a koya concept, and kept in the domain
they hid which layers needed them.

## Decision

`src/server/` has layers, and each one depends only on the layers inside it:

- `domain/` is what koya is made of: the content, media, revision, deploy, key
  and webhook delivery structs, the delivery API's query language, references,
  ids and the errors. It depends on `koya-core` alone, besides its lib.
- `usecases/` is what koya does. It knows neither HTTP nor SQL nor a command
  line. Who makes a change is `*actor*`, which the entry point binds.
- `usecases/ports/` is what the use cases need from outside: the store and its
  transactions, media files, archives, backups, sending a webhook, sessions,
  configuration and the presenters.
- `infra/` implements the ports: `db/` with SQLite, `media-files`, `archives`,
  `backup`, `webhook-sender` and `env`.
- `web/` is the way in over HTTP: the pages, `ui/`, both APIs, the HTTP
  plumbing, the guards and the presenters.
- `cli/` is the way in for an operator: the commands the executable takes and
  their REPL functions. It reaches koya through use cases, as the web does.

A part that any program could have is a lib, in `lib/` under the outermost
layer that every layer using it may read: `domain/lib/` holds image sniffing,
the text of HTML, decimal parsing and address ranges, and `usecases/lib/` holds
TOTP and time zones. A lib is a layer of its own: it reads libraries and
nothing of the layer it sits under. A layer that uses a lib reads it directly,
where the layers spec allows it, and no layer passes a lib's functions on as
its own.

## Consequences

- A page, an API route, a command and a REPL call reach the same use cases, and
  no use case says how anything is stored or asked for.
- Adding a table means adding it to a port and implementing it in `infra/db/`.
  Adding a page or a command means calling use cases.
- A lib moves when the layers that use it change: one the domain comes to use
  goes to `domain/lib/`.
- A lib signals conditions of its own; a use case that has to tell its caller
  turns one into a koya error.
- `spec/server/layers.lisp` fails on a dependency that reaches outward, and on a
  lib that reads its own layer.
