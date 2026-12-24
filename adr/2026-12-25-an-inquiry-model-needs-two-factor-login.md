# An inquiry model needs two-factor login

*2026-12-25, restating a decision of 2026-12-24*

## Context

An inquiry model keeps what visitors send through a site's form: their names,
their addresses and whatever they write. Whoever signs in to the admin UI sees
all of it, and koya has one owner, who signs in with the owner secret and, if
turned on, a one-time code. Were two-factor login optional, a space could hold
visitors' personal data behind the secret alone.

On 2026-12-24 it was decided that two-factor login cannot be turned off while a
space has an inquiry model, and that an owner who has lost the authenticator
deletes the secret from the database by hand. That no longer holds as it was
written: `koya disable-two-factor` turns it off with an inquiry model there, as
adr/2026-12-25-a-command-turns-two-factor-login-off-with-the-server-stopped.md
decides. The rest does, and is written again here.

## Decision

- A schema with an inquiry model is taken only while two-factor login is on:
  a deploy and its plan, an import and a duplicate are refused otherwise, with
  `two_factor_required`, before anything is stored.
- The settings page does not turn two-factor login off while a space has an
  inquiry model. It names the spaces; the owner deploys a schema without the
  inquiry model first, which removes it and its inquiries as a destructive
  change. Only `koya disable-two-factor`, for an owner who has lost the
  authenticator, turns it off with the inquiry models kept.

Turning two-factor login off was also weighed as a way to delete every inquiry
model at once, after a typed confirmation. It was not taken: koya's schema
would then differ from the one in the site's code, which the site could not
deploy again while two-factor login is off; and a click on the settings page
would delete what every space's visitors sent, beyond recovery.

Warning on a deploy, rather than refusing it, was weighed too, and leaves the
data behind the secret alone for whoever ignores the warning.

## Consequences

After `koya disable-two-factor`, the inquiry models and their inquiries are kept
behind the owner secret alone, and every deploy, import or duplicate of a schema
that has one is refused until the owner turns two-factor login on again with a
new authenticator.
