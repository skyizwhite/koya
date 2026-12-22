# An inquiry model keeps what a site's form sends

*2026-12-23*

## Context

A site's contact form needs somewhere to send what a visitor writes, and its
owner needs somewhere to read it and keep track of what has been answered. A
site could keep it in its own database or a form service, or ask for a mailto
link, but its owner already has koya's admin UI open, and koya already knows how
to declare fields, check values against them and tell webhooks.

What a form sends is not a content. Nobody publishes it, drafts it or reads it
through the delivery API, and it holds personal data, so it must not be served.
It moves through statuses its owner chooses, such as "New" and "Replied", and
once handled it should leave the list without being deleted.

koya is on 1.x, so this has to be added without breaking what a site already
has (`docs/compatibility.md`).

## Decision

- An inquiry model is a third `kind` of model, `inquiry`, declared in `models`
  like the others, with fields, a `label`, `was` and webhooks' `only` as they
  are. It adds `statuses`, the statuses its inquiries move through: a new
  inquiry starts at the first, a status may be archived to leave the list, and
  `was` renames one and moves its inquiries.
- Its inquiries are kept apart from contents. They have no published version,
  draft, draft key, slug or revision, and nothing reaches them through the
  delivery API or the content routes of the admin API.
- An inquiry is a record of what was sent. The admin UI changes only its status
  and its internal fields, never what was sent, and a deploy that makes a field
  stricter is not checked against stored inquiries. A status taken away while an inquiry is at it stops the
  deploy, as a misfit, since an inquiry must always be at a status the model
  has.

Declaring inquiries under a key of their own in the schema document, beside
`models`, was weighed: no client would ever see a `kind` it did not know. But a
second list would need its own rename, removal, `only` and Lisp macro, all of
which a model already has, and a kind appears only in a space whose schema uses
it, as a new field type does. `docs/compatibility.md` now lists a model kind
among what a 1.x release may add.

Keeping inquiries with contents, in the same store and through the same use
cases, was weighed too. It would reuse their listing, renames and archive, but
every rule about publishing would have to step around them, and one forgotten
check would serve personal data.

Checking a stricter field against what stored inquiries were sent, as against
contents, was weighed. Since what was sent cannot be edited, the only way past a
misfit would be to delete the inquiry.

## Consequences

A site sends its form to koya and its owner handles it beside the contents. A
schema without an inquiry model reads, deploys and answers as before. Every part
of koya that walks contents, such as archives, duplicating and syncing a space,
needs its own step for inquiries. An inquiry may hold a value its field would
refuse now, and the admin UI shows it as it was sent.
