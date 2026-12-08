# The server has one log that every layer but the domain writes to

*2026-12-08*

## Context

The server's messages were `format` calls, some to standard output and some to
standard error, with no time and no level, and Lack's access log wrote to
standard output beside them. The decision of 2026-11-21 made one log that every
layer wrote to, the domain included: the domain read the time zone database the
first time a zone was looked up, and logged when it could not.

Reading files is infra's work, and it was the only thing that tied the domain to
another layer. Infra now loads the database when the server starts, so the
domain does nothing worth logging. The layers that only declare ports, the ports
and the presenter ports, do not log either.

## Decision

- The server logs through verbose to standard output, a line per event with its
  time, level and category (`:koya.auth`, `:koya.http`, `:koya.access` and so
  on).
- The layers that do something, the use cases, infra, the web and main, write
  through `koya-server/log` (`log-info`, `log-warn`, `log-error`), a layer under
  them. The domain does not: it depends on no other layer, and what it needs
  from outside, such as the time zone database, is loaded for it. `log` is the
  only layer that uses verbose. Only `main` sets verbose up: no colours, and the
  thread verbose writes from is stopped before the image is saved and started
  again when the executable runs. A package cannot nickname verbose, which
  package-inferred systems do not allow, nor import its `warn` and `error`,
  which are named as `cl:warn` and `cl:error` are.
- The access log is written through the log too, so one thread writes every
  line and no two lines run into each other.

## Consequences

- An access line carries the log's time and level in front of Lack's own line.
- What clack, Woo and ningle print by themselves is outside the log.
- The layers spec fails on a domain module that uses the log.
- A time zone other than UTC is found only once the database is loaded: by
  `start` and `serve`, or by `load-timezones` at the REPL.
