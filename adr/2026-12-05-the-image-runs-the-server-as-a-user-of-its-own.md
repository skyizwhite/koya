# The image runs the server as a user of its own

*2026-12-05*

## Context

The image ran the server as root, so whatever reached the process, such as a
flaw in a library that parses an upload, ran as root inside the container, and
everything it wrote under `/data` was root's. Moving off root changes who owns
an existing volume, so every install made before has to be fixed by hand once.
The fewer installs there are, the cheaper that is, and from 1.0.0 it would be a
breaking change.

The alternative to a one-time step was an entrypoint that starts as root, gives
`/data` to the server's user and then drops to it: no step to take, but a
process that still starts as root, a tool to drop privileges in the image, and
a `chown` of the whole volume on every start.

## Decision

The runtime image has a user `koya` with uid and gid 10001 and runs the server
as it. `/data` is made in the image owned by that user, so a new named volume
starts with that owner. A volume an older image made is given to uid 10001 once,
by a `chown` run from the new image as root, as operations.md says.

The uid is fixed so that it stays the same across releases and can be named in
the steps and in a host's permissions.

## Consequences

- The server writes only to `/data` and to the directories any user may write,
  such as `/tmp`, and cannot change what the image holds.
- A directory of the host's mounted on `/data` or for backups has to be writable
  by uid 10001.
- Upgrading from a release before 0.26.0 takes the one `chown`; without it the
  server exits at start with `Permission denied` on the database.
