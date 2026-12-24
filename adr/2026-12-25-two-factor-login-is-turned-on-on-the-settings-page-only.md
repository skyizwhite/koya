# Two-factor login is turned on on the settings page only

*2026-12-25, restating a decision of 2026-09-24*

## Context

The second factor was once also set from outside, with an environment variable
whose value a function in the server's REPL made. Nobody set it that way, the
published image has no REPL, and with two ways to hold one secret the settings
page had to explain which was in force and refuse to change the other. On
2026-09-24 it was decided that two-factor is set on the settings page only.

That decision also left an owner who has lost the authenticator to delete the
secret from the database by hand. This no longer holds: `koya` has a command
for it, decided in
adr/2026-12-25-a-command-turns-two-factor-login-off-with-the-server-stopped.md.
The rest does, and is written again here.

## Decision

Two-factor login is TOTP, turned on from the settings page, which shows a QR
code and stores the secret only once a code from the authenticator has proved
it. There is no environment variable, command or REPL function that turns it on.

## Consequences

The secret is in the database, and a backup of `/data` carries it.
