# The admin UI forbids framing and leaves scripts unrestricted

*2026-12-04*

## Context

The admin UI sent no security headers. Its session cookie is `SameSite=Lax`,
so a page on another site cannot frame a logged-in admin UI, but a page on the
same site can, such as a site at `example.com` framing koya at
`cms.example.com` to trick the owner into clicking.

A Content Security Policy that restricts scripts would also limit what an
injected script could do. The admin UI loads its scripts from its own origin,
but Nagi evaluates its expressions with `Function`, which such a policy has to
allow with `'unsafe-eval'`, and Quill sets inline styles. A policy allowing
both protects little, and every page would have to be checked in a browser
against it.

## Decision

The admin UI's pages and actions forbid being framed, with
`Content-Security-Policy: frame-ancestors 'none'` and `X-Frame-Options: DENY`.
The policy restricts nothing else: no script, style or image source.

## Consequences

An injected script in the admin UI is not stopped by the browser; escaping
what the admin UI renders remains the only defence. A policy restricting
scripts can come once Nagi runs without `Function`.
