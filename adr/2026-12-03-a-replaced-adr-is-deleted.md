# A replaced ADR is deleted

*2026-12-03*

## Context

A replaced ADR was moved to `adr/archives/`, with `Superseded by` lines under
its title, and `.ignore` kept it out of searches. Ninety-one had gathered there.
No one read them unless asked, and git holds every one of them as it was.

## Decision

When an ADR is replaced, it is deleted. There is no `adr/archives/`.

## Consequences

- `adr/` holds only what is decided now, and the reasons for it.
- An ADR that replaces another says in its Context what the old decision was
  and why it no longer holds, so the reason reads without the old one.
- A replaced ADR is found in git: `git log --diff-filter=D -- adr/`.
