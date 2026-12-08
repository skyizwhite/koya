# The server is layered, and each layer depends only on the ones inside it

*2026-12-08*

## Context

The decision of 2026-09-27 split `src/server/` into the domain, the use cases
and their ports, infra and the web, each depending only on the layers inside
it. The commands an operator runs, `koya backup`, `koya restore` and
`totp-code` at the REPL, were left in `koya-server/main`: backing up and
restoring called infra with no use case between, and the TOTP code was made
from the domain and the settings use case. main, which only has to put koya
together and start it, depended on every layer, and a command did not reach
koya the way a request does.

## Decision

`src/server/` has layers, and each one depends only on the layers inside it:

- `domain/` is what koya is made of: the content, media, revision, deploy, key
  and webhook delivery structs, the delivery API's query language, references,
  TOTP, time zones, image sniffing and the errors. It depends on `koya-core`
  alone.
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
  their REPL functions, `backup`, `restore` and `totp-code`. It reaches koya
  through use cases, as the web does.

## Consequences

- A page, an API route, a command and a REPL call reach the same use cases, and
  no use case says how anything is stored or asked for.
- Adding a table means adding it to a port and implementing it in `infra/db/`.
  Adding a page or a command means calling use cases.
- `spec/server/layers.lisp` fails on a dependency that reaches outward.
