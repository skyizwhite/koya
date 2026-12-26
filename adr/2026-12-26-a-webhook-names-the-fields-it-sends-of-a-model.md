# A webhook names the fields it sends of a model

*2026-12-26*

## Context

A webhook's payload carried every field of the record it is about. A receiver
often needs a few of them, such as a subject to post a notice to a chat, and
sending the whole of an inquiry gives what a visitor wrote to a service that has
no need of it.

## Decision

- A webhook may name, per model, the fields its payload carries, with `fields`,
  beside the `only` and `on` that say what it is sent. A model it does not name
  is sent with every field, so a schema without `fields` is sent what it was.
- The id, an inquiry's status and the times are sent always: they are what a
  receiver tells the record by, and hold nothing a visitor wrote. A model named
  with no field is sent with these alone, never with every field.
- A schema whose `fields` names a model or a field it does not have, or an
  internal field, is refused.

Naming the webhooks on the model was weighed. The model would show what leaves
it, but a webhook would be declared in two places.

Letting `fields` choose the id and the times too was weighed. It would need
names that tell them from the schema's own fields, for nothing a receiver is
better off without.

Following a rename, and passing over a field that is gone, was weighed for a
deploy that leaves `fields` behind. It would let a misspelt name through, and
the site's code and what the server does would no longer say the same.

## Consequences

- Renaming or removing a field takes changing the webhooks that name it in the
  same deploy.
- A reference or a custom field is sent whole or not at all.
- A webhook is still called for a write that changes none of its fields.
