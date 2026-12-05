# Both APIs take their key as a Bearer token

*2026-12-05*

## Context

The admin API took its management key as `Authorization: Bearer`, while the
delivery API took its delivery key in a header of its own,
`X-KOYA-DELIVERY-KEY`. Nothing decided that the two should differ; the delivery
header was kept for the clients already sending it. So a client sent its keys
two ways, the delivery API's `401` had no standard scheme to name in
`WWW-Authenticate`, and tools that know Bearer tokens, such as OpenAPI
generators, needed telling about the header. From 1.0.0 changing how a key is
sent breaks every client, so it could be changed only before.

## Decision

The delivery API takes its key as `Authorization: Bearer`, as the admin API
does, and no longer reads `X-KOYA-DELIVERY-KEY`. Its preflight allows the
`Authorization` header, and its `401` names `Bearer`.

## Consequences

- A client sends either key the same way, and the two APIs answer a missing or
  wrong key the same way.
- Which key it is still decides what it reaches: each API looks the token up
  only among its own keys, so a management key sent to the delivery API is
  `401`, as is a delivery key sent to the admin API.
- Every site that reads the delivery API changes its header once, before 1.0.0.
