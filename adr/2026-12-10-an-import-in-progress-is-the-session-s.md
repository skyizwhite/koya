# An import in progress is the session's

*2026-12-10*

## Context

An import is uploaded in pieces to an upload the server begins
(`adr/2026-09-27-an-import-is-sent-in-pieces.md`). The action that begins it
answered with the upload's id, and the import dialog put the id in the URL of
each piece and of the end. Nagi's helpers, which the dialog now sends with,
answer with what Nagi draws, not with an answer's text, so the dialog cannot
read an id.

The id could instead be drawn on the page by the answer, as a hidden field the
dialog reads, or made by the browser and sent with the first piece. Both keep
an id in the browser that the server has to check.

## Decision

- The action that begins an import keeps the upload's id in the session, in
  place of any import the session began before.
- A piece and the end go to the session's import, and the end takes it out of
  the session. The browser names no import.
- A piece or an end in a session that has no import is refused as not found.

## Consequences

- The import dialog sends the pieces and the end with Nagi's `$post`, with
  nothing but the offset and the piece.
- An import begun again in the same session, as from a second tab, takes the
  place of the first, whose next piece is refused; the upload left behind is
  cleared a day later, as any given up is.
- A session that ends while an import is uploaded loses it, and the import
  starts again after logging in.
