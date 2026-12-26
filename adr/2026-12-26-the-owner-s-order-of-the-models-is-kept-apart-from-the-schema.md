# The owner's order of the models is kept apart from the schema

*2026-12-26*

## Context

The admin UI listed a space's models in the order the site's schema declares
them, so the owner could only change it by editing the schema and deploying it.
The owner can now reorder them in the admin UI, where they are used.

The schema is the site's and each deploy brings the whole of it, its order
included. An order made in the admin UI could be written into the stored schema,
which the next deploy would undo, or be kept beside it.

## Decision

- An order the owner makes is kept with the space and is no part of its schema.
  A deploy neither changes it nor is told of it, and a schema read back from the
  server is in the site's order.
- Until the owner makes one, the models are in the schema's order.
- Once there is one, a model a deploy adds goes last. A renamed model stays where
  it was, and one that is removed and comes back is a new one.
- A duplicate and an archive take the order along. A sync leaves the copy's own,
  as it leaves the rest of what belongs to the copy as a space.

## Consequences

- A site that changes the order of its schema sees no change in the admin UI of a
  space whose owner has made an order.
- There is no way back to following the schema's order, other than making the
  same one by hand.
- The space's page and the navigation list the models alike.
