# An import's id is drawn into its dialog

*2026-12-10*

## Context

An import is uploaded in pieces to an upload the server begins
(`adr/2026-09-27-an-import-is-sent-in-pieces.md`). The action that begins it
answered with the upload's id as text, and the import dialog put the id in the
URL of each piece and of the end. Nagi's helpers, which the dialog now sends
with, resolve with what Nagi reports, not with an answer's text, so the dialog
cannot read an id from the answer.

The session could hold the import instead, but every request writes the whole
session back when it ends, so a request of the same session that runs while an
import begins, as in another tab, puts back a session without it. The browser
could make the id and send it with the first piece, but then the server has to
take an id it did not make.

## Decision

- The action that begins an import answers with a hidden field that holds the
  upload's id, which takes the place of the dialog's own field of that id.
- The dialog reads the id from that field and sends it, as data, with each
  piece and with the end. A piece is sent as a file, with its offset.

## Consequences

- The import dialog sends with Nagi's `$post`, as the rest of the admin UI does.
- An import is the dialog's that began it, whatever else the session does.
