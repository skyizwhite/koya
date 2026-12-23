# An inquiry model needs two-factor login

*2026-12-24*

## Context

An inquiry model keeps what visitors send through a site's form: their names,
their addresses and whatever they write. Whoever signs in to the admin UI sees
all of it, and koya has one owner, who signs in with the owner secret and, if
turned on, a one-time code. Two-factor login was optional, so a space could
hold visitors' personal data behind the secret alone.

## Decision

- A schema with an inquiry model is taken only while two-factor login is on:
  a deploy and its plan, an import and a duplicate are refused otherwise, with
  `two_factor_required`, before anything is stored.
- Two-factor login cannot be turned off while a space has an inquiry model. The
  settings page names the spaces; the owner deploys a schema without the inquiry
  model first, which removes it and its inquiries as a destructive change.

Turning two-factor login off was also weighed as a way to delete every inquiry
model at once, after a typed confirmation. It was not taken: koya's schema
would then differ from the one in the site's code, which the site could not
deploy again while two-factor login is off; and a click on the settings page
would delete what every space's visitors sent, beyond recovery. Nor does an
owner who has lost the authenticator need the settings page to turn it off: that
page asks for a code the owner can no longer give.

Warning on a deploy, rather than refusing it, was weighed too, and leaves the
data behind the secret alone for whoever ignores the warning.

## Consequences

An owner who has lost the authenticator still deletes the `totp_secret` row
with the server stopped, as
adr/2026-09-24-two-factor-is-set-on-the-settings-page-only.md says. The inquiry
models and their inquiries are kept, and every deploy, import or duplicate of a
schema that has one is refused until the owner turns two-factor login on again
with a new authenticator.
