# A button that writes waits for its answer

*2026-12-09*

## Context

Nagi 0.10.0 held back a write while the same one was in flight, so a second
press of a button sent nothing. Nagi 0.11.0 sends a request on every call and
leaves it to the page to keep a button from sending twice: on it, a second
press of Create key would make a second key, and a second Enter in a new
content's form a second content.

Nagi's `$fetching` is true while a scope has a request in flight. An element
with no scope around it is a scope of its own, so a button inside a form that
has none would read its own `$fetching`, not the form's.

## Decision

- A button that sends a write is disabled while the scope that sends it has a
  request in flight, by `$fetching` in its `n-bind-disabled`, joined with any
  other condition it has.
- A form that sends a write is a scope, or the first thing in one, so that its
  button waits for the form's request.
- A form with no button to press, the editor's, sends nothing on submit while
  its scope has a request in flight.

## Consequences

- A second press sends nothing until the first is answered. A press after the
  answer, before the page it moves to has loaded, sends again.
- A form that sends a write and sits deeper in a scope is given one of its own,
  which hides from the outer scope what the form names with `n-ref`.
