# A command turns two-factor login off with the server stopped

*2026-12-25*

## Context

The settings page asks for a code before it turns two-factor login off, and an
owner who has lost the authenticator has none. Since 2026-09-24 the way back in
was to stop the server and delete the secret from the database by hand. The
image has no tool for that, and `docs/` could not describe it, as it names what
is inside koya. Losing the authenticator weighs more since inquiry models: the
settings page does not turn two-factor login off while there is one.

## Decision

- `koya disable-two-factor`, beside `koya backup` and `koya restore` and like
  them callable from the REPL, turns two-factor login off and ends every
  session. The owner secret alone then logs in.
- It refuses while a server has the database open, as `koya restore` does.
  Whoever can stop the server and reach its data already holds everything
  two-factor login protects, so the command asks for neither a code nor the
  owner secret.
- It turns it off whether or not a space has an inquiry model, and removes
  neither the models nor their inquiries.
- Where two-factor login is off already, it succeeds and says so: what was asked
  for holds, and running it twice is safe.
- It does not migrate the database, which is left to the server's start, and
  refuses one a newer koya has migrated.

Recovery codes, shown when two-factor login is turned on, were not taken: they
are one more secret to keep, and an owner who loses those too still needs this
command.

## Consequences

An owner who cannot run a command on the server's data cannot recover from a
lost authenticator.

Between the command and turning two-factor login on again, the owner secret
alone protects what the server holds, visitors' inquiries included.
