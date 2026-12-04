# koya sends HSTS when its public URL is https

*2026-12-04*

## Context

koya does not terminate TLS; a proxy in front of it usually does, and may or
may not send `Strict-Transport-Security`. Without it, a browser that is sent
to `http://` for an instance served over https makes that first request in
the clear.

## Decision

The admin UI sends `Strict-Transport-Security: max-age=15552000` when
`KOYA_BASE_URL` is https, the condition under which the session cookie is
Secure, and nothing when it is http, so an instance in development is not
pinned to https. It leaves out `includeSubDomains`: koya is told its own host,
not that it owns the hosts under it.

## Consequences

A browser that has seen an instance whose `KOYA_BASE_URL` is https reaches it
only over https for as long as the max-age, even if the instance later moves
back to http.
