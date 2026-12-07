# A handler is written where its element is drawn

*2026-12-05*

## Context

`web/lib/binds` wrote what a handler runs (`submit`, `post`, `follow`, `ask`),
and the markup named the event it ran on, so that a request was written one way
wherever it was sent. The functions wrote the server's strings into that code
as JavaScript strings.

A handler now reads the server's strings by name
(`adr/2026-12-08-a-string-the-server-writes-for-code-is-a-data-attribute-read-by-name.md`),
so what it runs is a call short enough to read where it is written, as
`$post(action, e)`. A function writing it would hide which names the element
must hold.

## Decision

What a handler runs is written in full in the markup that draws its element,
naming the attributes it reads. A search form, which asks on three events,
stays one component, `~search-form`.

## Consequences

- The markup of an element shows what it sends, and to which attribute's URL.
- The same short call is written at each element that sends that kind of
  request, and a change to how such a request is sent is made at each.
