# A form posts to its action, and another element asks in its own markup

*2026-12-10, restating a decision of 2026-12-09*

## Context

An element asked with Nagi's `$get` or `$post` in its own `n-on-*`, with the
action's URL in its `data-action`, and a form was handed to `$post` as the
event that submits it. A form said neither `method` nor `action`, so a browser
without JavaScript, or one whose scripts failed to load, sent it by its
default, a GET to the page itself: logging in put the owner secret in the URL,
and in the browser's history (koya#257).

Nagi 0.10.0 sends a form with `$submit`, to its `action` with its `method`, as
the browser would send it without Nagi. The address and the method are then
written once, in the form's own attributes.

This was decided on 2026-12-08, and restated on 2026-12-09 when Nagi 0.11.0
sent a request on every call; what keeps a write from being sent twice is
decided apart (`adr/2026-12-09-a-button-that-writes-waits-for-its-answer.md`).
It had the consequence that what must wait for one answer before it sends the
next, the import's pieces and the images of an upload, was sent by `koya.js`
with a fetch of its own. Nagi 0.12.0's helpers return a promise that resolves
once the request is over, so those are sent with them too. The rest of the
decision holds.

## Decision

- A form that sends its fields says `method="post"` and its `action`, and is
  sent by `$submit(e)` on submit. Every other form says its method too: a
  search form says `get`, so that one on a page is read without JavaScript as
  that page.
- Any other element asks with `$get` or `$post` in one of its `n-on-*`
  attributes, with the action's URL in its own `data-action`: a button on
  click, a placeholder as it comes into view. A search form asks as the typing
  stops through its scope, `koya.search()`, with the URL in the form's
  `data-action`.
- A link only moves the browser to its `href`.
- An answer that sends the browser to another page, or replaces the page's URL,
  says so in Nagi's `n-redirect` or `n-replace-url` header.
- The actions take only what Nagi sends, `n-request: true` among it.
- The admin UI needs JavaScript, and each page says so in a `<noscript>`.

## Consequences

- What an element asks and what comes of it are in the element's markup.
- Without JavaScript, a form posts to its action, which refuses a request Nagi
  did not send: nothing happens, and nothing typed goes into a URL.
- A read is cancelled by a newer request from the same scope, so a search that
  is overtaken is not drawn; a write is never cancelled.
- An editor with unsaved changes asks before a move the server sends, as it
  asks before any other, unless the move is one the page asked for on purpose:
  the editor says with `n-on-fetchredirect.window` that a move the server sends
  while it is open is its own, even when the element that asked has been drawn
  again since, and Log out says so with `n-on-fetchredirect`.
- A page the browser brings back from its history asks again.
- What must wait for one answer before it sends the next, the import's pieces
  and the images of an upload, is sent by `koya.js` with Nagi's `$post`, which
  it awaits (`adr/2026-12-10-the-admin-ui-sends-each-image-on-its-own.md`).
