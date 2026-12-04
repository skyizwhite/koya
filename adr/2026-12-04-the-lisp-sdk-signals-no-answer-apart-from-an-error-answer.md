# The Lisp SDK signals no answer apart from an error answer

*2026-12-04*

## Context

The Lisp SDK signals `koya-error` for an answer that is not a 2xx, with its
status and the code of koya's error object. A call that got no answer at all,
because the connection was refused or closed, the host was not found or TLS
failed, let out whatever the HTTP and socket libraries underneath signalled: a
usocket condition, a `simple-error`, an HTTP parser's error or a cl+ssl one. A
site could not catch it without naming those libraries.

Such a failure could have been a `koya-error` with no status, or left as it was
and documented, as koya-ts-sdk leaves `fetch`'s own error.

## Decision

A call that gets no answer signals `koya-unreachable`, a condition of its own
that is not a `koya-error`, and keeps the condition underneath as its cause. A
`koya-error` always has an HTTP status; whether there was an answer at all is a
different question, and a site may handle the two apart, such as retrying the
one and not the other.

A local failure, such as a file to upload that is not there, is not wrapped.

## Consequences

A site that wants to catch every failure of a call handles both conditions.
Which libraries the SDK sends requests with stays hidden from a site.
