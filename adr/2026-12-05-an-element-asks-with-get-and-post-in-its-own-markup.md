# An element asks with Nagi's $get and $post, in its own markup

*2026-12-05, restating a decision of 2026-12-05*

## Context

A request could be sent by a wrapper of koya's own, written away from the
element that asks, or by Nagi's `$get` and `$post`, written on it. Nagi sends a
form, with its files, when it is handed the form or the event that submits it,
and moves the browser or replaces its URL when an answer's headers say so.

This was decided with a link among the elements that ask, as it is followed.
The controls of a list are now buttons
(`adr/2026-12-05-a-list-is-read-in-place-by-buttons-and-the-url-follows.md`),
and no link asks.

## Decision

- An element asks with `$get` or `$post` in one of its `n-on-*` attributes,
  with the action's URL in its own `data-get-url` or `data-post-url`
  (`adr/2026-12-05-a-string-the-server-writes-is-a-data-attribute-read-by-name.md`):
  a form on submit, a button on click, a placeholder as it comes into view. A
  search form asks as the typing stops through its scope, `koya.search()`,
  with the URL in the form's `data-search-url`.
- A link only moves the browser to its `href`.
- A form sends what the browser would: it is handed to `$post` as the event
  that submits it, or as the form itself.
- An answer that sends the browser to another page, or replaces the page's URL,
  says so in Nagi's `n-redirect` or `n-replace-url` header.
- The actions take only what Nagi sends, `n-request: true` among it.

## Consequences

- What an element asks and what comes of it are in the element's markup.
- A read is cancelled by a newer request from the same scope, so a search that
  is overtaken is not drawn; a write is never cancelled, and the same write is
  not sent again while it is in flight.
- An editor with unsaved changes asks before a move the server sends, as it
  asks before any other, unless the move is one the page asked for on purpose:
  the editor says with `n-on-fetchredirect.window` that a move the server sends
  while it is open is its own, even when the element that asked has been drawn
  again since, and Log out says so with `n-on-fetchredirect`.
- A page the browser brings back from its history asks again.
- What must wait for one answer before it sends the next, the import's pieces
  and the images of an upload, is sent by `koya.js` with a fetch of its own
  (`adr/2026-11-27-the-admin-ui-sends-each-image-on-its-own.md`).
