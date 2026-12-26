# A content's history is read over its editor

*2026-12-26, replacing a decision of 2026-09-27*

## Context

The revisions of a content are there to answer an editor's questions: what
changed, when, and who changed it.

On 2026-09-27 it was decided that the history is read in the admin UI only, on a
page of its own at `/s/{space}/m/{model}/{id}/history`. The first part holds and
is written again here. The page no longer does: no navigation leads back from it
to its content, so it needed a link of its own to do so, and going to it left
the editor, with whatever was typed there and not saved.

## Decision

The history is read in a dialog over the content's editor, in two views:

- every revision, each compared with the one before it;
- the published versions only, each compared with the one published before it.

It is read as the dialog opens, not with the editor. It has no URL of its own.

The delivery API and the admin API do not read it.

## Consequences

- Closing the history is all it takes to be back where one was, with what was
  typed still there. Restoring a version opens the editor anew, and asks first
  when something is not saved.
- A history, or a view of it, cannot be linked to or bookmarked.
- A site sees only what is published or drafted now. What an old version held is
  a question for the admin UI, and neither API has to promise a shape for it.
