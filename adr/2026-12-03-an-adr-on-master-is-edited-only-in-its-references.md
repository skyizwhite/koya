# An ADR on master is edited only in its references

*2026-12-03*

## Context

An ADR was not edited at all once it was on `master`. A branch often writes an
ADR early and learns more before it is merged, so until then it is a draft. But
an ADR on `master` also names files, packages and other ADRs, and when one of
those was renamed or removed, the whole ADR had to be replaced though its
decision had not changed.

## Decision

An ADR is not edited once it is on `master`, except where it names something
its decision does not rest on — a file, a path, a package, a document or
another ADR — which is changed to name what is there now, or taken out. Until
it is on `master`, it is a draft of the branch that adds it, and is edited,
renamed or deleted as the work goes.

## Consequences

- What `master` has decided is never rewritten; a change to it is a new ADR.
- A rename or a removal elsewhere is followed in the ADRs that name it, in the
  same change.
