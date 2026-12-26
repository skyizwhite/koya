# Every page of a space carries its navigation

*2026-12-27, restating a decision of 2026-12-26*

## Context

The navigation was on every page of a space but the space's own, which listed
the same places itself and held what the navigation left out, such as Export and
Sync. A space no longer has a page of its own, so the exception and the place
for what it held are gone; the rest of the decision holds.

On a wide screen there is room for a list beside the page. On a phone or a
tablet there is not, and these were weighed:

- a bar of tabs at the bottom, which cannot hold models whose number is not
  known, and takes the place of the bar that acts on the selected contents;
- a row of tabs that scrolls sideways, which hides most of many models, and
  takes height above the editor's own sticky header;
- a menu on the model's name in breadcrumbs, which does not look like something
  to press, and leaves out the pages that are of no model.

## Decision

- Every page of a space has the same navigation: its models, then its other
  pages, under the space's name.
- From 64rem wide it is a column beside the page. Below that it is a popover,
  opened by a button in the header.
- It holds places to go. It does nothing to the space but reorder its models,
  and it counts nothing.
- There are no breadcrumbs. The button that opens the navigation carries the
  space's name, so that the space being edited can always be told, a copy of it
  from the original included. A page below another, such as a content or an
  inquiry, has no link back: the navigation holds the page it is below, and marks
  it.

## Consequences

- Any page the navigation holds is one click from every page of the space, or two
  on a small screen.
- The navigation is in the page once and drawn in one of two ways, so the two
  cannot come to differ.
- Every page of a space reads the space's schema to draw it.
- A page added to a space is added to the navigation, and says which of its
  items it belongs to.
