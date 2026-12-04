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

koya does not terminate TLS; a proxy in front of it usually does, and may or
may not send HSTS.

## Decision

The admin UI's pages and actions forbid being framed, with
`Content-Security-Policy: frame-ancestors 'none'` and `X-Frame-Options: DENY`.
The policy restricts nothing else: no script, style or image source.

The admin UI sends `Referrer-Policy: same-origin`, not `no-referrer`: with
`no-referrer` a browser sends `Origin: null` on a POST, and actions are refused
unless their Origin is the server's.

koya sends HSTS itself when `KOYA_BASE_URL` is https, the condition under which
the session cookie is Secure, for the host alone and not its subdomains, which
koya does not own.

Every answer, the admin UI's and what a site loads (media, both APIs, assets),
carries `X-Content-Type-Options: nosniff`. What a site loads gets no framing or
cross-origin headers, so a site on another origin can still embed its media.

## Consequences

An injected script in the admin UI is not stopped by the browser; escaping
what the admin UI renders remains the only defence. A policy restricting
scripts can come once Nagi runs without `Function`.

An instance whose `KOYA_BASE_URL` is https is reached only over https by a
browser that has seen it, for as long as HSTS's max-age.
