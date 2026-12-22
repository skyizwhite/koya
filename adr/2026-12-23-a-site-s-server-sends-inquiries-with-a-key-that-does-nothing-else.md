# A site's server sends inquiries with a key that does nothing else

*2026-12-23*

## Context

An inquiry model keeps what a site's form sends (see
`2026-12-23-what-a-site-s-form-sends-is-kept-by-a-model-of-its-own-kind.md`).
Something has to carry it from the visitor to koya. A form is filled in a
browser, but koya's keys are secrets: a delivery key reads every published
content of a space, and a management key changes the space. Neither can be put
in a page, and an endpoint anyone may post to would take spam with no one to
stop it but koya.

What a visitor writes is personal data. A space's webhooks are mostly set to
rebuild or revalidate a site, and one that covers every model would receive
every inquiry.

## Decision

- An inquiry is sent by the site's server, which holds an **inquiry key**, a
  third kind of key, made per space on the Keys page. It sends inquiries to
  that space and reaches nothing else, and no other key sends one. The route
  sits in the delivery API, `POST /api/v1/{space}/inquiries/{model}`, and its
  preflight allows only `GET`, so a page on another origin cannot send one.
- What it sends is checked as a content's data is, kept as it was sent at the
  model's first status, with nothing filled in or rounded, and answered with the
  inquiry's id.
- A received inquiry is sent to webhooks as `submit`, and only to those whose
  `only` names its model.

An endpoint open to browsers was weighed: a site would need no server of its
own to take a form. But koya would then have to stand against spam, with rate
limits, captchas or origin checks, none of which it has, while the site's
server already sits between the visitor and koya and can do that its own way.

Sending inquiries with a delivery key was weighed too. A site's server already
holds one, but then every place that holds a delivery key could write, and a
key that leaks from a build could fill the inbox.

Sending `submit` to every webhook that covers the model, as every other event
is, was weighed. It would be the same rule throughout, but a webhook added to
revalidate a site would start receiving visitors' personal data without anyone
choosing that.

## Consequences

A site with a form needs code on its server to send it, which koya-ts-sdk is to
provide. A leaked inquiry key can only add inquiries, and deleting it on the
Keys page stops it. The delivery API now takes a write on one route, with a key
of its own. A webhook only receives inquiries once its `only` names their model.
