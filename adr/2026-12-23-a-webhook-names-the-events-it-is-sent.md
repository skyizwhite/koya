# A webhook names the events it is sent

*2026-12-23*

## Context

Every webhook was sent every event of the models it covers, and a site's
receiver told them apart by the payload's `event`: a hook that rebuilds a site
on publish was also called on every draft save, and had to ignore it.

An inquiry model adds the event `submit`, an inquiry received, which carries
what a visitor wrote: personal data. A space's webhooks are mostly set to
rebuild or revalidate a site, and one that covers every model would receive
every inquiry. Sending `submit` only to a webhook whose `only` names the
inquiry model keeps it from them, but a webhook set up for inquiries and left
without `only` would then be sent every event of every other model, and never
an inquiry.

## Decision

- A webhook may name the events it is sent with `on`, as `only` names the
  models it covers. It is sent an event of a model only when it covers the
  model and takes the event.
- Without `on`, a webhook is sent every event but `submit`. `submit` reaches
  only a webhook whose `on` names it, so receiving visitors' personal data is
  always chosen by name.

Sending `submit` to every webhook that covers the model, as every other event
is, was weighed. It would be the same rule throughout, but a webhook added to
revalidate a site would start receiving visitors' personal data without anyone
choosing that.

Letting an inquiry model name where its inquiries are sent was weighed too. It
reads plainly, but webhooks would be declared in two places, each needing its
own label, log and secret.

## Consequences

A receiver that wants only some events no longer has to sort them out, and a
webhook for inquiries is declared with `on: ["submit"]`, covering every inquiry
model unless `only` narrows it. A schema without `on` is sent what it was
before, and a webhook without `on` is never sent an inquiry.
