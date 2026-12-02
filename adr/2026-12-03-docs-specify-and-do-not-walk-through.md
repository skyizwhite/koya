# The docs specify, and do not walk through

*2026-12-03*

## Context

What the APIs do was said twice: `docs/openapi.yaml` specified every endpoint,
parameter, response and error, and `docs/API.md` walked through the same ground
in prose, often in the same sentences. Each change to the API was written in
both, and nothing checked that they agreed. What only `API.md` said about
webhooks had no spec behind much of it.

## Decision

What koya does is decided by the spec. What it promises to a site and a
client is specified, from the spec, in `docs/openapi.yaml`, `docs/schema.md`
and `docs/webhooks.md`; where one of them and the spec disagree, the document
is changed. A document that only walks through these is not kept, so
`docs/API.md` is gone. `docs/lisp-sdk.md`
stays, as the Lisp SDK's guide, and `README.md` as the TypeScript site's.

## Consequences

- A change to the HTTP APIs is written once, in `openapi.yaml`.
- What the walk-through held that nothing else specified is moved to one of
  them before it goes, and given a spec.
- A reader learning the APIs reads `openapi.yaml`, which is harder to read
  than prose.
