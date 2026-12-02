# An ADR is written for a choice costly to undo

*2026-12-03*

## Context

An ADR was written for anything a reader might ask "why is it like this?"
about. Many recorded a limit or a rule of behaviour, such as how many deploys
the log keeps, which a spec already states and checks. Nearly two hundred
gathered, and the decisions that shape koya were hard to find among them.

## Decision

An ADR is written for a choice among alternatives whose reason someone would
later ask for, and which would be costly to undo. What the code must keep
doing is a spec, and what koya promises a site is in `docs/`; neither is an
ADR as well.

## Consequences

- A limit or a rule of behaviour is recorded as a spec, with its reason in the
  spec's description when the reason is short.
- The ADRs already written are reviewed against this, and those that only
  state what a spec or `docs/` states are deleted.
