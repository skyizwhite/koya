# A server does not start on a database a newer one migrated

*2026-12-04*

## Context

At startup the server applies the migrations above the database's version and
nothing else. A database whose version is above every migration the server
knows, because a newer koya opened it, was served as it was: going back to an
older image after an upgrade ran it on a schema it did not know, with nothing
said. It might work, or fail later on a column or a table it did not expect,
or write rows the newer koya then misreads.

The server could have warned and gone on, or refused to start.

## Decision

A server refuses to start on a database whose version is newer than it knows.
It logs the database's version and the newest it knows, writes nothing to the
database, and the executable exits with 1. `koya restore` likewise refuses a
backup whose database is newer than it knows, before it replaces anything, so
a mistaken restore does not leave an instance the server will not start.
Going back after an upgrade is done by restoring a backup taken before it.

## Consequences

An older image cannot be started on a newer database, even one whose newer
migrations would not have bothered it. Releases made before this one do not
check, so going back to one of them still needs the operator's care.
