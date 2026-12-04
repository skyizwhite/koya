# A space is moved with Export and Import

*2026-12-04*

## Context

The design planned a `POST /admin/api/backup` that would `VACUUM INTO` a copy
of the database (#7), meant both for keeping a copy of the instance and for
getting data out. A space can be exported as a zip and imported again
(adr/2026-12-03-a-space-is-exported-as-one-zip-with-its-keys.md). This was
decided together with leaving backups to the operator, which
adr/2026-12-04-koya-backs-up-and-restores-an-instance-with-its-own-commands.md
replaces; the part on moving data still holds.

## Decision

A space is moved to another server with its Export and Import, into a server
that may already hold other spaces. A backup is not cut down to one space: it
restores a whole instance in place of another. #7 stays closed as not planned.

## Consequences

Moving one space never touches the other spaces of either server. Moving a
whole instance to a new server can be a backup restored there.
