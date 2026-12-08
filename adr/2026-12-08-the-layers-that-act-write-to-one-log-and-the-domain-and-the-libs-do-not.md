# The layers that act write to one log, and the domain and the libs do not

*2026-12-08*

## Context

The server's messages were `format` calls, some to standard output and some to
standard error, with no time and no level, and Lack's access log wrote to
standard output beside them. A decision of the same day made one log that the
use cases, infra, the web, the cli and main wrote to, and the domain did not,
as what it needed from outside, such as the time zone database, was loaded for
it. The parts any program could have, time zones among them, have since left
the domain for libs under the layers that use them, so the domain needs nothing
from outside, and the libs are layers that the decision did not name.

## Decision

- The server logs through verbose to standard output, a line per event with its
  time, level and category (`:koya.auth`, `:koya.http`, `:koya.access` and so
  on).
- The layers that do something, the use cases, infra, the web, the cli and
  main, write through `koya-server/log` (`log-info`, `log-warn`, `log-error`),
  a layer under them. The domain and the libs do not: they depend on no other
  layer, and tell what went wrong by what they return or signal. The layers
  that only declare ports, the ports and the presenter ports, do not log
  either. `log` is the only layer that uses verbose. Only `main` sets verbose
  up: no colours, and the thread verbose writes from is stopped before the
  image is saved and started again when the executable runs. A package cannot
  nickname verbose, which package-inferred systems do not allow, nor import its
  `warn` and `error`, which are named as `cl:warn` and `cl:error` are.
- The access log is written through the log too, so one thread writes every
  line and no two lines run into each other.

## Consequences

- An access line carries the log's time and level in front of Lack's own line.
- What clack, Woo and ningle print by themselves is outside the log.
- The layers spec fails on a domain module or a lib that uses the log.
- A time zone other than UTC is found only once infra has loaded the time zone
  database: by `start` and `serve`, or by `load-timezones` at the REPL.
