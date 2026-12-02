# The admin UI is meant to be used without a manual

*2026-12-03*

## Context

`docs/ADMIN-UI.md` walked through the admin UI page by page, with screenshots.
It was removed for its quality. A manual could be written again, or the admin
UI could be made to need none.

## Decision

The admin UI has no manual. What a page does is made plain on the page.

## Consequences

- `docs/ADMIN-UI.md` is not written again, and no screenshots are kept.
- A step that cannot be understood from the page is a defect of the page, and
  is fixed there rather than explained elsewhere.
- What a user needs to read is in the admin UI itself: its labels, its
  messages, and a field's `help`.
