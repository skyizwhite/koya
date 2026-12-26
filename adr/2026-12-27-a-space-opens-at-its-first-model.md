# A space opens at its first model

*2026-12-27*

## Context

A space had a page of its own, which listed its models and webhooks and held
Export and Sync. Since every other page of the space carries a navigation that
lists the same models and pages, that page was one more step on the way to a
content, and the only page of a space without the navigation.

Going straight to a model can be abrupt on a phone, where the navigation is
closed. Opening it on arrival was weighed: it would cover the page that was
asked for, and the server would have to tell an arrival from the spaces page
apart from a reload and from the browser's Back.

## Decision

- A space has no page of its own. Its address sends to its first model, in the
  order the owner sees them, whatever the model's kind.
- A space with no models sends to its keys, where the management key its first
  deploy needs is made and where the page says how to deploy.
- The navigation is not opened on arrival. The button that opens it carries the
  space's name.
- What is done to a space as a whole, which is Sync, Export, Duplicate and
  Delete, is in its menu on the spaces page.
- The webhooks a schema declares are on the page of their log.

## Consequences

- A link to a space, or to where an import ends, goes on working and leads to
  another page once the owner reorders the models.
- No page shows how many contents each model of a space holds; each model's own
  page counts its own.
- Which space a copy syncs from is shown on the spaces page only.
