# A handler is written where its element is drawn

*2026-12-05*

## Context

`web/lib/binds` wrote what a handler runs (`submit`, `post`, `follow`, `ask`),
and the markup named the event it ran on, so that a request was written one way
wherever it was sent. The functions wrote the server's strings into that code
as JavaScript strings.

A handler now reads the server's strings as constants of a scope
(`adr/2026-12-05-a-string-the-server-writes-is-a-constant-of-a-scope.md`), so
what it runs is a call short enough to read where it is written, as
`$post(postUrl, e)`. A function writing it would hide which names the scope
around the element must give, and where its read goes.

## Decision

What a handler runs is written in full in the markup that draws its element,
naming the constants it reads. A search form, which asks on three events, stays
one component, `~search-form`.

## Consequences

- The markup of an element shows what it sends, to which constant's URL, and
  through which scope.
- The same short call is written at each element that sends that kind of
  request, and a change to how such a request is sent is made at each.
