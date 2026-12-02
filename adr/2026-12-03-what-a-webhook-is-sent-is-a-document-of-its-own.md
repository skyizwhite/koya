# What a webhook is sent is a document of its own

*2026-12-03*

## Context

What a webhook is sent — the payload, when each event fires, the `deploy`
event and how a call is delivered — was in `docs/API.md`, which was removed.
It could go in `openapi.yaml`, under OpenAPI 3.1's `webhooks`, in the
`Webhook` section of `schema.md`, or in a document of its own.

## Decision

It is `docs/webhooks.md`. `schema.md` says how a webhook is declared and where
it is sent; `webhooks.md` says what it is sent.

## Consequences

- A webhook is a call koya makes and a site answers, not one of the calls the
  APIs take, so `openapi.yaml` keeps to those, and the TypeScript client
  generated from it is unchanged.
- The payload's shape is written in prose and examples, not as a schema a
  client can be generated from.
