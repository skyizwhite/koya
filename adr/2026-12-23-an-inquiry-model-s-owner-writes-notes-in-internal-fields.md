# An inquiry model's owner writes notes in internal fields

*2026-12-23*

## Context

An inquiry model keeps what a site's form sends, and its owner needs to note
what was done about each inquiry: who answers it, when, and how it ended. Each
inquiry was to have one memo, a plain multi-line text the admin UI edits, kept
beside what was sent.

One text holds every note in the same place and the same shape. An owner who
tracks an assignee or a date has to write it by hand each time, cannot choose
it from a list, and cannot put a note next to the part of the inquiry it is
about.

## Decision

- An inquiry model's field may be marked `internal`. Such a field is the
  owner's: the admin UI fills it in, a form does not send it, and it starts
  empty, so it cannot be `required`. It takes the types and options any field of
  an inquiry model takes, and stands among the others where the model declares
  it.
- An internal field is checked as a content's field is: a deploy that makes it
  stricter is refused while a stored value does not fit, since the owner can
  change the value to fit.
- A field turned internal, or no longer internal, is a field removed and another
  added under the same name: its values go, and the deploy is destructive.
- There is no other memo.
- Only an inquiry model has internal fields.

Keeping the one memo and adding internal fields beside it was weighed. Two ways
to write a note would have to be explained, searched and archived, for no note
the fields cannot hold.

Keeping the values of a field turned internal, or no longer internal, was
weighed. What a visitor sent would become the owner's to rewrite, or the owner's
notes would pass for what was sent.

Declaring the owner's fields in a list of their own on the model was weighed
too. It would keep them apart from what the form sends, but they could then
only follow it, not sit next to the field they are about.

## Consequences

An owner shapes the notes on an inquiry as the schema shapes its contents, and
renaming, removing or retyping one carries through the stored inquiries as for
any field. The submit endpoint refuses an internal field, and the `submit`
webhook never carries one, since nothing was written in it yet.
