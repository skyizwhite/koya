# A sync needs the same models but not the same environment

*2026-11-29*

## Context

A copy takes its origin's contents as they are, so each content must fit the
copy's models. The copy is deployed from another environment of the same site,
which gives it its own webhooks and its own preview and public URLs, and may
change other settings of a model that do not touch what a content holds.
Requiring the two schemas to be equal would refuse every sync between two
environments.

## Decision

- A sync is allowed only while the two spaces' schemas hold the same contents:
  the same models of the same kinds, the same fields of the same types and
  options, and the custom fields a model uses.
- What a site's environment sets, or what does not change whether a stored
  content fits, is not compared: webhooks, a model's preview and public URLs,
  its label and whether it keeps a history, a field's help text, a boolean's
  default, which only a new content takes, the order of a select's options, of
  a repeater's kinds of row and of models and fields, and a custom field no model uses.
- The comparison is the deploy's diff with those changes left out, so a
  difference reads as a deploy would name it.
- A model of the copy that keeps no history takes none from its origin.

## Consequences

- A copy can point at its own site and keep its own webhooks and still sync.
- To sync after the models change, the same models are deployed to both
  spaces first; the space page shows what differs until they are.
