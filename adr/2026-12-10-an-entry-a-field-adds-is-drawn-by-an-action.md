# An entry a field adds is drawn by an action

*2026-12-10, restating a decision of 2026-11-21*

## Context

A Nagi scope shows, hides and changes the elements it is bound to, but makes
none. A list a field holds in the browser -- the cards of a reference, the
thumbnails of many media -- once had every element it could ever show drawn
ahead by the server, so the page carried every content of a target model for
each reference field. The reference cards, picked from a picker that pages
through the contents, cannot be drawn ahead at all.

It was decided on 2026-11-21 that the server drew an entry in a `<template>`,
which the field held for its own entries or each item of a picker carried
with it, and that `koya.js` cloned it, set it up with Nagi and filled in the
values of what was picked. Every part of the admin UI but these entries was
drawn by an answer of the server, which is the way Nagi expects an element to
be made; these needed code in `koya.js` that cloned, set up and filled an
entry, a scope on each media entry to hold its values, and a card in every
item of the reference picker. What the template saved was one request for
each pick, of a few ids.

## Decision

- A field that adds entries asks an action for the entries of what was picked:
  `media-entries` for many media, `reference-cards` for a reference. The picker
  hands back the ids picked, and the field's button asks with them, as
  `$get(action, { id })`.
- The action draws each entry with the component the page draws it with, and
  answers it under the list's id: appended to a list of many, in place of the
  one entry of a single reference. Each is drawn as the page would draw it,
  one that no longer exists or is not published included, and is taken in by
  the form when it arrives, as a repeater's new row is.
- The field's button is disabled while its request is in flight, so what it
  holds is counted before the picker opens again.

## Consequences

- The server draws what a field holds and what is added to it, not everything
  it could hold; `koya.js` neither clones nor fills an entry.
- An entry's markup lives in one Lisp component, used for the page and for the
  action.
- A list is reordered by moving its elements; the form sends them in the order
  they stand.
- Each pick costs one request, answered with a few elements.
