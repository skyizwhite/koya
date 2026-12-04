# koya backs up and restores an instance with its own commands

*2026-12-04*

## Context

koya had no backup mechanism: a backup was the whole `/data` directory, taken
however the operator chose. The database runs in WAL mode, so recent commits
sit in `koya.db-wal` until a checkpoint, and a copy that takes `koya.db` and
the log at different moments loses or tears them. A hot copy with the `sqlite3`
tool's `.backup` needs that tool, which the image does not have, and nothing
told an operator to back up before an upgrade, though migrations only go
forward.

Backups belong to the operator, kept outside koya with the rest of their
backups, not handled in the admin UI.

## Decision

The `koya` executable takes two commands besides starting the server, also
callable from the REPL:

- `koya backup <directory>` makes a new directory holding `koya.db`, a copy of
  the database made with `VACUUM INTO` and so consistent at one moment while a
  server keeps running, and `media/`, a copy of the uploaded media. It has the
  shape of `/data`. It refuses a directory that exists, and has no default
  place, so backups do not pile up in the volume they protect.
- `koya restore <directory>` puts such a backup in place of the database and
  the media, and refuses while a server has the database open. It copies the
  backup beside them first and swaps it in only once all of it is there, so a
  restore that fails leaves the instance as it was, and one cut short while
  swapping is finished by restoring again; a backup is likewise made
  under another name and renamed when it is whole. Every server
  holds a shared `flock` on `koya.db.lock` beside the database while it runs;
  restoring takes it exclusively or refuses. SQLite's own locks cannot tell,
  as an idle connection holds none.

There is no backup in the admin UI or the API.

## Consequences

The database and the media are copied one after the other, not at one
moment: a media file deleted while a backup runs can be missing from it, and
one uploaded meanwhile can be in it with no row for it. Restoring replaces the
whole instance, every space, and needs the server stopped.

A file `koya.db.lock` lives beside the database.
